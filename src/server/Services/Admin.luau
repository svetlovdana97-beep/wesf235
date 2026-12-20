--!nonstrict
-- Админка: оверрайды шансов кейсов (веса редкостей, веса предметов, пул предметов).
-- Доступ только для Config.AdminUserIds — проверка на сервере, клиенту верить нельзя.
-- Хранение: DataStore "FortBattle_Config_v1", ключ "case_overrides".
-- Кэш: { cases = { [caseId] = { w = {r=.., e=..}, items = {[itemId]=weight}, pool = {ids} } } }
-- Router зовёт getOverride(caseId) на каждый ролл кейса, поэтому чтение из памяти.

local DataStoreService = game:GetService("DataStoreService")

local Admin = {}

local STORE_NAME = "FortBattle_Config_v1"
local STORE_KEY = "case_overrides"

local RARITY_KEYS = { "c", "r", "e", "l", "m" }
local MAX_RARITY_WEIGHT = 1000 -- максимальный вес редкости
local MAX_ITEM_WEIGHT = 10000 -- максимальный вес предмета внутри редкости
local MAX_POOL = 40 -- не больше 40 предметов в пуле (у нас их всего 40)

-- Кэш оверрайдов. Живёт в памяти сервера, читается на каждом ролле.
local cache = { cases = {} }
local store = nil

-- Безопасное число с клампом (nil для NaN/бесконечности/не-чисел)
local function clampNumber(value, minValue, maxValue)
	local number = tonumber(value)
	if not number or number ~= number then
		return nil
	end
	if number == math.huge or number == -math.huge then
		return nil
	end
	if number < minValue then
		number = minValue
	elseif number > maxValue then
		number = maxValue
	end
	return number
end

-- Безопасное целое (nil для NaN/бесконечности/не-чисел)
local function toInt(value)
	local number = tonumber(value)
	if not number or number ~= number then
		return nil
	end
	if number == math.huge or number == -math.huge then
		return nil
	end
	return math.floor(number)
end

local function loadStore(ctx)
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(STORE_NAME)
	end)
	if ok and result then
		return result
	end
	if ctx and ctx.log then
		ctx.log("Admin: DataStore недоступен:", tostring(result))
	end
	return nil
end

-- Проверка и очистка входа: только cases -> w/items/pool, только существующие кейсы и предметы.
local function sanitizeOverrides(ctx, raw)
	local cases = {}
	if type(raw) ~= "table" then
		return { cases = cases }
	end

	local rawCases = raw.cases
	if type(rawCases) ~= "table" then
		return { cases = cases }
	end

	for rawCaseId, rawEntry in pairs(rawCases) do
		local caseId = tostring(rawCaseId)
		local caseDef = ctx.Cases.get(caseId)
		if caseDef and type(rawEntry) == "table" then
			local entry = { w = {}, items = {}, pool = {} }

			-- Веса редкостей: только c/r/e/l/m, числа 0..1000
			if type(rawEntry.w) == "table" then
				for _, key in ipairs(RARITY_KEYS) do
					local weight = clampNumber(rawEntry.w[key], 0, MAX_RARITY_WEIGHT)
					if weight then
						entry.w[key] = weight
					end
				end
			end

			-- Веса предметов: ключ — id существующего предмета, число 0..10000
			if type(rawEntry.items) == "table" then
				for rawItemId, rawWeight in pairs(rawEntry.items) do
					local itemId = toInt(rawItemId)
					if itemId and ctx.Items.get(itemId) then
						local weight = clampNumber(rawWeight, 0, MAX_ITEM_WEIGHT)
						if weight then
							entry.items[itemId] = weight
						end
					end
				end
			end

			-- Пул: массив существующих id, без повторов, не больше 40
			if type(rawEntry.pool) == "table" then
				local seen = {}
				for _, rawItemId in ipairs(rawEntry.pool) do
					local itemId = toInt(rawItemId)
					if itemId and not seen[itemId] and ctx.Items.get(itemId) then
						seen[itemId] = true
						table.insert(entry.pool, itemId)
						if #entry.pool >= MAX_POOL then
							break
						end
					end
				end
			end

			-- Полностью пустой оверрайд кейса не держим в кэше
			if next(entry.w) ~= nil or next(entry.items) ~= nil or #entry.pool > 0 then
				cases[caseId] = entry
			end
		end
	end

	return { cases = cases }
end

-- Разбор сохранённого значения из DataStore (та же очистка — данные могут быть старыми/битыми)
local function readOverrideTable(ctx, value)
	if type(value) ~= "table" then
		return { cases = {} }
	end
	local ok, sanitized = pcall(sanitizeOverrides, ctx, value)
	if not ok then
		warn("FortBattle Admin: битые оверрайды в DataStore: " .. tostring(sanitized))
		return { cases = {} }
	end
	return sanitized
end

-- DataStore сериализует таблицу в JSON, поэтому ключи предметов пишем строками.
-- Кэш при этом остаётся с числовыми id, как ждут Formulas.
local function serializeOverrides(sanitized)
	local cases = {}
	for caseId, entry in pairs(sanitized.cases) do
		local weights = {}
		for itemId, weight in pairs(entry.items) do
			weights[tostring(itemId)] = weight
		end
		local rarityWeights = {}
		for key, weight in pairs(entry.w) do
			rarityWeights[key] = weight
		end
		local pool = {}
		for _, itemId in ipairs(entry.pool) do
			table.insert(pool, itemId)
		end
		cases[caseId] = {
			w = rarityWeights,
			items = weights,
			pool = pool,
		}
	end
	return { cases = cases }
end

-- Один раз при старте сервера: подтянуть оверрайды из DataStore в кэш.
function Admin.init(ctx)
	cache = { cases = {} }

	store = loadStore(ctx)
	if not store then
		warn("FortBattle Admin: DataStore недоступен, используются пустые оверрайды")
		return
	end

	local ok, saved = pcall(function()
		return store:GetAsync(STORE_KEY)
	end)
	if not ok then
		warn("FortBattle Admin: не удалось загрузить оверрайды: " .. tostring(saved))
		return
	end
	if saved ~= nil then
		cache = readOverrideTable(ctx, saved)
	end

	if ctx.log then
		local count = 0
		for _ in pairs(cache.cases) do
			count = count + 1
		end
		ctx.log("Admin: загружено оверрайдов кейсов:", count)
	end
end

-- Оверрайд кейса для Router/Formulas. nil — играем по базовым весам.
function Admin.getOverride(caseId)
	if type(caseId) ~= "string" then
		return nil
	end
	return cache.cases[caseId]
end

function Admin.state(ctx, player)
	local isAdmin = false
	if player and ctx.Config and ctx.Config.isAdmin then
		isAdmin = ctx.Config.isAdmin(player.UserId)
	end
	return {
		admin = isAdmin,
		overrides = cache,
	}
end

function Admin.save(ctx, player, overrides)
	-- Проверка прав строго на сервере: клиент мог прислать что угодно
	if not player or not ctx.Config.isAdmin(player.UserId) then
		ctx.fail("notAdmin", "Нет доступа")
	end
	if type(overrides) ~= "table" then
		ctx.fail("badRequest", "Некорректные оверрайды")
	end

	local sanitized = sanitizeOverrides(ctx, overrides)
	cache = sanitized

	-- Запись в DataStore асинхронная: клиент не должен ждать сетевой вызов.
	-- Если DataStore так и недоступен — кэш уже обновлён, отдаём ok и предупреждаем в консоль.
	if not store then
		store = loadStore(ctx)
	end
	if not store then
		warn("FortBattle Admin: DataStore недоступен, оверрайды сохранены только в памяти")
		return { ok = true, overrides = cache }
	end

	local payload = serializeOverrides(sanitized)
	local targetStore = store
	task.spawn(function()
		local ok, err = pcall(function()
			targetStore:SetAsync(STORE_KEY, payload)
		end)
		if not ok then
			warn("FortBattle Admin: не удалось сохранить оверрайды: " .. tostring(err))
		end
	end)

	return { ok = true, overrides = cache }
end

return Admin
