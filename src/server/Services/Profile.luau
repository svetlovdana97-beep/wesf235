--!nonstrict
-- Профили игроков: DataStore, сессионная блокировка, миграции, автосейв.
-- Контракт: docs/ARCHITECTURE.md §4 и A4. Наружу: load/get/save/release (+ getAll).
-- DataStore может быть недоступен (Studio без API access) — тогда один warn и память,
-- прогресс живёт до конца сессии, игра не падает.

local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("FortBattle")
local Config = require(Shared:WaitForChild("Config"))
local Items = require(Shared:WaitForChild("Items"))
local FairRng = require(Shared:WaitForChild("FairRng"))

local Profile = {}

local HISTORY_MAX = Config.Limits.HistoryMax
local INVENTORY_MAX = Config.Limits.InventoryMax
local MAX_MONEY = 1e12
local MAX_XP = 1e12
local AUTOSAVE_SECONDS = math.max(10, Config.Save.AutosaveSeconds or 60)
local LOCK_SECONDS = math.max(10, Config.Save.LockSeconds or 90)
local MAX_RETRIES = math.max(1, Config.Save.MaxRetries or 3)

-- [Player] = profile (загруженные профили)
local cache = {}
-- [Player] = true, пока идёт загрузка (защита от двойного load)
local loading = {}
-- [userId] = profile — запасной режим без DataStore (живёт до конца сессии)
local memory = {}

local dataStore = nil
local dataStoreDisabled = false
local dataStoreWarned = false
local autosaveStarted = false
local sessionCounter = 0
local warnedLock = {}
local rng = Random.new()

--------------------------------------------------------------------------------
-- Мелкие утилиты
--------------------------------------------------------------------------------

-- Число -> целое в диапазоне (защита от NaN, inf, строк и мусора)
local function intOr(value, default, minValue, maxValue)
	local number = tonumber(value)
	if not number or number ~= number or number == math.huge or number == -math.huge then
		return default
	end
	number = math.floor(number)
	if minValue and number < minValue then
		number = minValue
	end
	if maxValue and number > maxValue then
		number = maxValue
	end
	return number
end

local function isHex(value, length)
	if type(value) ~= "string" or #value ~= length then
		return false
	end
	return string.match(value, "^[0-9a-f]+$") ~= nil
end

local function randomHex(bytes)
	local parts = table.create(bytes)
	for index = 1, bytes do
		parts[index] = string.format("%02x", rng:NextInteger(0, 255))
	end
	return table.concat(parts)
end

local function newSessionId()
	sessionCounter = sessionCounter + 1
	return string.format("s%d-%d-%d", os.time(), sessionCounter, rng:NextInteger(100000, 999999))
end

local function profileKey(player)
	return "p_" .. tostring(player.UserId)
end

-- Похоже ли сообщение об ошибке на «в Studio выключен доступ к API»
local function isNoApiAccess(message)
	if message == nil then
		return false
	end
	local text = string.lower(tostring(message))
	if string.find(text, "studio access to apis", 1, true) then
		return true
	end
	if string.find(text, "api access", 1, true) then
		return true
	end
	if string.find(text, "not allowed", 1, true) then
		return true
	end
	if string.find(text, "not enabled", 1, true) then
		return true
	end
	return false
end

--------------------------------------------------------------------------------
-- Сиды provably fair
--------------------------------------------------------------------------------

local function newSeeds(previous)
	local serverSeed = randomHex(16)
	local seeds = {
		serverSeed = serverSeed,
		serverSeedHash = FairRng.sha256(serverSeed),
		clientSeed = randomHex(4),
		nonce = 0,
	}
	if previous and isHex(previous.serverSeed, 32) then
		seeds.prevSeed = previous.serverSeed
		seeds.prevHash = isHex(previous.serverSeedHash, 64) and previous.serverSeedHash or FairRng.sha256(previous.serverSeed)
	end
	return seeds
end

--------------------------------------------------------------------------------
-- Дефолтный профиль и миграция
--------------------------------------------------------------------------------

local function defaultStats()
	return {
		opened = 0,
		spent = 0,
		best = 0,
		upT = 0,
		upW = 0,
		spins = 0,
		cards = 0,
		battles = 0,
		battlesW = 0,
		contracts = 0,
		mines = 0,
		drops = 0,
	}
end

local function defaultQuests()
	return { date = "", progress = { open = 0, up = 0, wheel = 0 }, claimed = {} }
end

local function defaultDaily()
	return { lastDay = "", streak = 0 }
end

local function makeDefault()
	local now = os.time()
	return {
		v = 1,
		createdAt = now,
		updatedAt = now,
		coins = Config.StartBalance or 500,
		xp = 0,
		inventory = {},
		nextUid = 1,
		stats = defaultStats(),
		quests = defaultQuests(),
		daily = defaultDaily(),
		freeCaseMs = 0,
		seeds = newSeeds(nil),
		history = {},
	}
end

-- Дополняет сохранённый профиль отсутствующими полями, чистит мусор.
local function migrate(saved)
	local profile = makeDefault()
	if type(saved) ~= "table" then
		return profile
	end

	profile.v = 1
	profile.createdAt = intOr(saved.createdAt, profile.createdAt, 0)
	profile.updatedAt = intOr(saved.updatedAt, profile.updatedAt, 0)
	profile.coins = intOr(saved.coins, Config.StartBalance or 500, 0, MAX_MONEY)
	profile.xp = intOr(saved.xp, 0, 0, MAX_XP)
	profile.freeCaseMs = intOr(saved.freeCaseMs, 0, 0)

	-- stats: только известные ключи, неотрицательные
	local savedStats = type(saved.stats) == "table" and saved.stats or {}
	for key in pairs(profile.stats) do
		profile.stats[key] = intOr(savedStats[key], 0, 0)
	end

	-- quests: дата, прогресс по целям, флаги наград
	local savedQuests = type(saved.quests) == "table" and saved.quests or {}
	profile.quests.date = type(savedQuests.date) == "string" and savedQuests.date or ""
	local savedProgress = type(savedQuests.progress) == "table" and savedQuests.progress or {}
	for _, quest in ipairs(Config.Quests) do
		profile.quests.progress[quest.key] = intOr(savedProgress[quest.key], 0, 0, quest.goal)
	end
	local savedClaimed = type(savedQuests.claimed) == "table" and savedQuests.claimed or {}
	for _, quest in ipairs(Config.Quests) do
		if savedClaimed[quest.key] then
			profile.quests.claimed[quest.key] = true
		end
	end

	-- daily: день последнего бонуса и серия
	local savedDaily = type(saved.daily) == "table" and saved.daily or {}
	profile.daily.lastDay = type(savedDaily.lastDay) == "string" and savedDaily.lastDay or ""
	profile.daily.streak = intOr(savedDaily.streak, 0, 0, 100000)

	-- seeds: битые/отсутствующие заменяем; хеш всегда соответствует seed
	local savedSeeds = type(saved.seeds) == "table" and saved.seeds or nil
	if savedSeeds and isHex(savedSeeds.serverSeed, 32) then
		profile.seeds.serverSeed = savedSeeds.serverSeed
		profile.seeds.serverSeedHash = FairRng.sha256(savedSeeds.serverSeed)
		if isHex(savedSeeds.clientSeed, 8) then
			profile.seeds.clientSeed = savedSeeds.clientSeed
		end
		profile.seeds.nonce = intOr(savedSeeds.nonce, 0, 0)
		if isHex(savedSeeds.prevSeed, 32) then
			profile.seeds.prevSeed = savedSeeds.prevSeed
			profile.seeds.prevHash = isHex(savedSeeds.prevHash, 64) and savedSeeds.prevHash or FairRng.sha256(savedSeeds.prevSeed)
		end
	end

	-- inventory: только существующие предметы, уникальные uid, не больше лимита
	local inventory = {}
	local usedUid = {}
	local maxUid = 0
	if type(saved.inventory) == "table" then
		for _, entry in ipairs(saved.inventory) do
			if type(entry) == "table" then
				local uid = intOr(entry.u, 0, 0)
				local itemId = intOr(entry.id, -1, 0)
				if uid > 0 and itemId >= 0 and Items.byId[itemId] and not usedUid[uid] then
					usedUid[uid] = true
					table.insert(inventory, { u = uid, id = itemId })
					if uid > maxUid then
						maxUid = uid
					end
					if #inventory >= INVENTORY_MAX then
						break
					end
				end
			end
		end
	end
	profile.inventory = inventory
	profile.nextUid = math.max(intOr(saved.nextUid, 1, 1), maxUid + 1)

	-- history: новые в начале, обрезаем до HistoryMax
	local history = {}
	if type(saved.history) == "table" then
		for _, entry in ipairs(saved.history) do
			if type(entry) == "table" then
				table.insert(history, {
					t = type(entry.t) == "string" and entry.t or "",
					d = intOr(entry.d, 0),
					ts = intOr(entry.ts, 0, 0),
				})
				if #history >= HISTORY_MAX then
					break
				end
			end
		end
	end
	profile.history = history

	-- активная игра минёра: серверное поле, схему проверяет Miner.luau
	if type(saved.miner) == "table" then
		profile.miner = saved.miner
	end

	return profile
end

--------------------------------------------------------------------------------
-- Сериализация для DataStore
--------------------------------------------------------------------------------

-- Глубокая копия только из сериализуемых типов (числа/строки/логические/таблицы).
-- NaN и бесконечности заменяем нулём, чужие типы (Instance/function/userdata) выкидываем.
local function copySerializable(value, depth)
	depth = depth or 0
	local kind = type(value)
	if kind == "number" then
		if value ~= value or value == math.huge or value == -math.huge then
			return 0
		end
		return value
	elseif kind == "string" or kind == "boolean" then
		return value
	elseif kind == "table" then
		if depth >= 8 then
			return nil
		end
		local out = {}
		for key, item in pairs(value) do
			local keyKind = type(key)
			if keyKind == "string" or keyKind == "number" then
				local copied = copySerializable(item, depth + 1)
				if copied ~= nil then
					out[key] = copied
				end
			end
		end
		return out
	end
	return nil
end

--------------------------------------------------------------------------------
-- DataStore
--------------------------------------------------------------------------------

local function disableDataStore(reason)
	if dataStoreDisabled then
		return
	end
	dataStoreDisabled = true
	dataStore = nil
	if not dataStoreWarned then
		dataStoreWarned = true
		warn(string.format(
			"[FortBattle] DataStore недоступен (%s). Прогресс сохраняется только в памяти сервера до конца сессии.",
			tostring(reason)
		))
	end
end

local function getDataStore()
	if dataStoreDisabled then
		return nil
	end
	if dataStore then
		return dataStore
	end
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(Config.Save.DataStoreName)
	end)
	if not ok or not result then
		disableDataStore(result)
		return nil
	end
	dataStore = result
	return dataStore
end

-- Один заход: взять блокировку и прочитать профиль.
-- Возвращает: profile | nil, errCode | nil, busy:boolean
local function readWithLock(player, sid, force)
	local store = getDataStore()
	if not store then
		return nil, "noStore", false
	end

	local busy = false
	local loaded = nil
	local ok, err = pcall(function()
		loaded = store:UpdateAsync(profileKey(player), function(old)
			if type(old) ~= "table" then
				old = nil
			end
			local now = os.time()
			local owner = old and old.lock
			local lockAt = old and intOr(old.lockAt, 0, 0) or 0
			-- чужой живой сеанс: не трогаем (если не перехватываем силой)
			if not force and owner and owner ~= sid and (now - lockAt) < LOCK_SECONDS then
				busy = true
				return nil
			end
			local profile = migrate(old)
			profile.lock = sid
			profile.lockAt = now
			profile.updatedAt = now
			return profile
		end)
	end)

	if not ok then
		return nil, tostring(err), false
	end
	if busy or type(loaded) ~= "table" then
		return nil, "busy", true
	end
	return loaded, nil, false
end

-- Запись профиля. releaseLock = true — сохранить и снять блокировку (выход/закрытие).
local function writeProfile(player, profile, releaseLock)
	if type(profile) ~= "table" then
		return false
	end
	local base = copySerializable(profile)
	if type(base) ~= "table" then
		return false
	end

	if dataStoreDisabled then
		memory[player.UserId] = profile
		return true
	end

	local store = getDataStore()
	if not store then
		memory[player.UserId] = profile
		return true
	end

	local sid = type(profile.lock) == "string" and profile.lock or nil
	local written = nil
	local ok, err = pcall(function()
		written = store:UpdateAsync(profileKey(player), function(old)
			if type(old) ~= "table" then
				old = nil
			end
			local now = os.time()

			-- чужой живой сеанс: не перетираем его данные
			if old and old.lock and old.lock ~= sid then
				local lockAt = intOr(old.lockAt, 0, 0)
				if now - lockAt < LOCK_SECONDS then
					return nil
				end
			end

			-- в хранилище лежат более свежие данные, чем у нас (другой сервер успел раньше)
			if old and intOr(old.updatedAt, 0) > intOr(base.updatedAt, 0) then
				return nil
			end

			base.updatedAt = now
			if releaseLock then
				base.lock = nil
				base.lockAt = 0
			else
				base.lock = sid
				base.lockAt = now
			end
			-- дата создания профиля не должна теряться
			local oldCreatedAt = old and intOr(old.createdAt, 0, 0) or 0
			if oldCreatedAt > 0 and intOr(base.createdAt, 0, 0) <= 0 then
				base.createdAt = oldCreatedAt
			end
			return base
		end)
	end)

	if not ok then
		warn(string.format("[FortBattle] не удалось сохранить профиль %s: %s", tostring(player and player.Name), tostring(err)))
		return false
	end

	if type(written) ~= "table" then
		-- запись отклонена: чужая блокировка или более свежие данные в хранилище
		local userId = player and player.UserId or nil
		if userId and not warnedLock[userId] then
			warnedLock[userId] = true
			warn(string.format(
				"[FortBattle] сохранение профиля %s отклонено: в DataStore более свежие данные или профиль занят другим сервером",
				tostring(player and player.Name)
			))
		end
		return false
	end

	profile.updatedAt = base.updatedAt
	if releaseLock then
		profile.lock = nil
		profile.lockAt = 0
	else
		profile.lock = base.lock
		profile.lockAt = base.lockAt
	end
	return true
end

--------------------------------------------------------------------------------
-- Публичное API
--------------------------------------------------------------------------------

local function startAutosave()
	if autosaveStarted then
		return
	end
	autosaveStarted = true
	task.spawn(function()
		while true do
			task.wait(AUTOSAVE_SECONDS)
			-- снимок списка, чтобы не менять таблицу во время yield'ов
			local entries = {}
			for player, profile in pairs(cache) do
				table.insert(entries, { player = player, profile = profile })
			end
			for _, entry in ipairs(entries) do
				local ok, err = pcall(Profile.save, entry.player, entry.profile)
				if not ok then
					warn("[FortBattle] автосейв упал: " .. tostring(err))
				end
			end
		end
	end)
end

local function doLoad(player)
	local sid = newSessionId()
	local profile = nil

	if not dataStoreDisabled and getDataStore() then
		for attempt = 1, MAX_RETRIES do
			local loaded, err = readWithLock(player, sid, false)
			if loaded then
				profile = loaded
				break
			end
			if dataStoreDisabled then
				break
			end
			-- блокировку держит другая сессия — просто ждём и пробуем ещё раз
			local isBusy = err == "busy"
			if not isBusy and (isNoApiAccess(err) or attempt >= MAX_RETRIES) then
				disableDataStore(err)
				break
			end
			task.wait(0.4 * attempt)
		end

		-- блокировка не освободилась: перехватываем, чтобы игрок не ждал вечно
		if not profile and not dataStoreDisabled then
			local loaded, err = readWithLock(player, sid, true)
			if loaded then
				profile = loaded
				warn(string.format("[FortBattle] блокировка профиля %s перехвачена принудительно", player.Name))
			elseif err ~= "busy" then
				disableDataStore(err or "не удалось прочитать профиль")
			end
		end
	end

	if not profile then
		-- запасной режим: память сервера
		local inMemory = memory[player.UserId]
		if type(inMemory) == "table" then
			profile = migrate(inMemory)
		else
			profile = makeDefault()
		end
		memory[player.UserId] = profile
	end

	profile.lock = sid
	profile.lockAt = os.time()
	return profile
end

-- Загрузить профиль (yield'ит на DataStore). Всегда возвращает таблицу профиля.
function Profile.load(player)
	if not player or typeof(player) ~= "Instance" then
		return nil
	end
	local cached = cache[player]
	if cached then
		return cached
	end
	if loading[player] then
		-- параллельная загрузка уже идёт: дождёмся её
		local deadline = os.clock() + 20
		while loading[player] and os.clock() < deadline do
			task.wait(0.05)
		end
		return cache[player]
	end

	loading[player] = true
	local ok, result = pcall(doLoad, player)
	loading[player] = nil

	if not ok or type(result) ~= "table" then
		warn(string.format("[FortBattle] профиль %s не загрузился (%s), играю на временном профиле в памяти",
			tostring(player.Name), tostring(result)))
		disableDataStore(result)
		result = migrate(memory[player.UserId])
		memory[player.UserId] = result
	end

	cache[player] = result
	startAutosave()
	return result
end

-- Профиль из кэша, без yield'ов.
function Profile.get(player)
	if not player then
		return nil
	end
	local profile = cache[player]
	if profile then
		return profile
	end
	-- после release в запасном режиме профиль продолжает жить в памяти
	return memory[player.UserId]
end

-- Сохранить профиль (yield'ит). Возвращает true, если запись прошла.
function Profile.save(player, profile)
	if not player then
		return false
	end
	profile = profile or cache[player]
	if type(profile) ~= "table" then
		return false
	end
	if dataStoreDisabled then
		memory[player.UserId] = profile
		return true
	end
	if not getDataStore() then
		memory[player.UserId] = profile
		return true
	end
	local ok, result = pcall(writeProfile, player, profile, false)
	return ok and result == true
end

-- Сохранить и отпустить профиль (выход игрока). В запасном режиме профиль остаётся в памяти.
function Profile.release(player)
	if not player then
		return
	end
	local profile = cache[player]
	if not profile then
		return
	end

	if dataStoreDisabled then
		memory[player.UserId] = profile
		profile.lock = nil
		profile.lockAt = 0
		cache[player] = nil
		return
	end

	if getDataStore() then
		local ok, err = pcall(writeProfile, player, profile, true)
		if not ok then
			warn("[FortBattle] release сохранил профиль с ошибкой: " .. tostring(err))
		end
	else
		memory[player.UserId] = profile
	end
	cache[player] = nil
end

-- Все загруженные профили: {{player = Player, profile = table}, ...}. Для автосейва/диагностики.
function Profile.getAll()
	local entries = {}
	for player, profile in pairs(cache) do
		table.insert(entries, { player = player, profile = profile })
	end
	return entries
end

-- При закрытии сервера сохраняем всех и снимаем блокировки (важно и в Studio).
game:BindToClose(function()
	if dataStoreDisabled then
		return
	end
	local entries = {}
	for player, profile in pairs(cache) do
		table.insert(entries, { player = player, profile = profile })
	end
	for _, entry in ipairs(entries) do
		pcall(writeProfile, entry.player, entry.profile, true)
	end
end)

return Profile
