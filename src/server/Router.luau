--!nonstrict
-- Роутер: единственная точка входа для клиентских запросов.
-- Проверяет типы и лимиты, вызывает сервис, пушит новое состояние.
-- Сервисы ничего не знают про RemoteFunction — только про ctx.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("FortBattle")

local Config = require(Shared:WaitForChild("Config"))
local Net = require(Shared:WaitForChild("Net"))
local Formulas = require(Shared:WaitForChild("Formulas"))
local FairRng = require(Shared:WaitForChild("FairRng"))
local Items = require(Shared:WaitForChild("Items"))
local Cases = require(Shared:WaitForChild("Cases"))

local Router = {}

local ACTIONS = {}

local function logFormat(...)
	if Config.Debug.Verbose then
		print("[FortBattle]", ...)
	end
end

--------------------------------------------------------------------------------
-- Контекст
--------------------------------------------------------------------------------

function Router.new(remotes, Services)
	local ctx = {}

	ctx.Config = Config
	ctx.Net = Net
	ctx.Formulas = Formulas
	ctx.Items = Items
	ctx.Cases = Cases
	ctx.Remotes = remotes
	ctx.Services = Services
	ctx.rate = {}

	-- сервисы доступны как ctx.Profile, ctx.Economy, ctx.Meta, ...
	for name, service in pairs(Services) do
		ctx[name] = service
	end

	-- ВАЖНО: у сервиса Cases и у shared-модуля Cases одинаковое имя.
	-- ctx.Cases должен остаться shared-таблицей (её ждут Cases/Battle/Admin и init.server),
	-- а сам сервис вызывается как ctx.Services.Cases (см. ACTIONS ниже).
	ctx.Cases = Cases

	ctx.log = logFormat

	-- Удобные ссылки на пуши (сервисы могут дернуть ленту сразу после крупного дропа)
	ctx.pushState = function(player)
		Router.pushState(ctx, player)
	end
	ctx.pushFeed = function(force)
		Router.pushFeed(ctx, force)
	end

	-- Ошибка с кодом: Router поймает и вернёт клиенту {ok=false, err=..., errText=...}
	function ctx.fail(code, errText)
		error({ err = code or "internal", errText = errText or "" }, 0)
	end

	ctx.nowMs = function()
		return DateTime.now().UnixTimestampMillis
	end

	ctx.nowSec = function()
		return os.time()
	end

	ctx.getProfile = function(player)
		return Services.Profile.get(player)
	end

	-- Случайные числа из цепочки сидов игрока (nonce растёт).
	function ctx.rolls(profile, count)
		local result = FairRng.rolls(profile.seeds.serverSeed, profile.seeds.clientSeed, profile.seeds.nonce, count)
		profile.seeds.nonce = result.nextNonce
		return result.values
	end

	function ctx.roll(profile)
		return ctx.rolls(profile, 1)[1]
	end

	-- История действий (до Config.Limits.HistoryMax)
	function ctx.addHistory(profile, text, delta)
		table.insert(profile.history, 1, { t = text, d = math.floor(delta or 0), ts = ctx.nowMs() })
		while #profile.history > Config.Limits.HistoryMax do
			table.remove(profile.history)
		end
	end

	-- Опыт: начисляем через Meta (там же уровни и награда)
	function ctx.addXp(profile, amount)
		if Services.Meta and amount and amount > 0 then
			return Services.Meta.addXp(profile, amount)
		end
		return { levels = 0, reward = 0 }
	end

	ctx.touch = function(profile)
		profile.updatedAt = os.time()
	end

	-- Оверрайды шансов кейса (админка)
	ctx.getOverride = function(caseId)
		if Services.Admin and Services.Admin.getOverride then
			return Services.Admin.getOverride(caseId)
		end
		return nil
	end

	-- Валидация
	function ctx.uint(value, default, maxValue)
		local number = tonumber(value)
		if not number or number ~= number or number < 0 or number == math.huge then
			return default
		end
		number = math.floor(number)
		if maxValue and number > maxValue then
			number = maxValue
		end
		return number
	end

	function ctx.uids(value)
		if type(value) ~= "table" then
			return {}
		end
		local seen = {}
		local out = {}
		for _, raw in ipairs(value) do
			local uid = nil
			if type(raw) == "number" then
				uid = math.floor(raw)
			elseif type(raw) == "string" and raw:match("^%d+$") then
				uid = tonumber(raw)
			end
			if uid and uid > 0 and uid < 1e9 and not seen[uid] then
				seen[uid] = true
				table.insert(out, uid)
				if #out >= Config.Limits.InventoryMax then
					break
				end
			end
		end
		return out
	end

	return ctx
end

--------------------------------------------------------------------------------
-- Снапшот и пуши
--------------------------------------------------------------------------------

local function sanitizeMiner(miner)
	if not miner then
		return nil
	end
	local opened = {}
	for index = 1, Config.Limits.MinerCells do
		if miner.opened and miner.opened[index] then
			table.insert(opened, index)
		end
	end
	return {
		bet = miner.bet,
		mines = miner.mines,
		opened = opened,
		mult = Formulas.mineMultiplier(miner.mines, #opened, Config.Limits.MinerCells),
	}
end

function Router.snapshot(ctx, player, profile)
	profile = profile or ctx.getProfile(player)
	if not profile then
		return nil
	end

	ctx.Meta.ensureQuests(profile)
	local bounds = Formulas.levelBounds(profile.xp)
	local daily = ctx.Meta.dailyState(profile)
	local ready, readyMs = ctx.Meta.freeCaseReady(profile)

	return {
		coins = profile.coins,
		xp = profile.xp,
		level = bounds.level,
		levelStart = bounds.startXp,
		levelNext = bounds.nextXp,
		levelProgress = bounds.progress,
		toNext = bounds.toNext,

		inventory = profile.inventory,
		stats = profile.stats,
		history = profile.history,

		quests = profile.quests,
		daily = daily,
		freeCaseReadyMs = ready and 0 or readyMs,

		seeds = {
			serverSeedHash = profile.seeds.serverSeedHash,
			clientSeed = profile.seeds.clientSeed,
			nonce = profile.seeds.nonce,
		},

		miner = sanitizeMiner(profile.miner),
		admin = Config.isAdmin(player.UserId),
		name = player.DisplayName,
		userName = "@" .. player.Name,
		serverTime = os.time(),
	}
end

function Router.pushState(ctx, player)
	local profile = ctx.getProfile(player)
	if not profile then
		return
	end
	local snapshot = Router.snapshot(ctx, player, profile)
	if snapshot then
		ctx.Remotes.State:FireClient(player, snapshot)
	end
	if ctx.Leaderboard and ctx.Leaderboard.update then
		pcall(ctx.Leaderboard.update, profile, player.DisplayName)
	end
end

function Router.pushFeed(ctx, force)
	local now = os.clock()
	if not force and ctx.feedLastAt and now - ctx.feedLastAt < 2 then
		return
	end
	ctx.feedLastAt = now

	local payload = {
		drops = ctx.Drops.feed(),
		online = ctx.Drops.onlineCount(),
		tops = {
			drops = ctx.Leaderboard.top("drops", Config.Limits.LeaderboardSize),
			cases = ctx.Leaderboard.top("cases", Config.Limits.LeaderboardSize),
			up = ctx.Leaderboard.top("up", Config.Limits.LeaderboardSize),
			lvl = ctx.Leaderboard.top("lvl", Config.Limits.LeaderboardSize),
		},
	}
	for _, player in ipairs(Players:GetPlayers()) do
		ctx.Remotes.Feed:FireClient(player, payload)
	end
end

--------------------------------------------------------------------------------
-- Сиды (provably fair)
--------------------------------------------------------------------------------

local random = Random.new()

local function hex(bytes)
	local parts = table.create(bytes)
	for index = 1, bytes do
		parts[index] = string.format("%02x", random:NextInteger(0, 255))
	end
	return table.concat(parts)
end

function Router.newSeedSet(previous)
	local serverSeed = hex(16)
	return {
		serverSeed = serverSeed,
		serverSeedHash = FairRng.sha256(serverSeed),
		clientSeed = hex(4),
		nonce = 0,
		prevSeed = previous and previous.serverSeed or nil,
		prevHash = previous and previous.serverSeedHash or nil,
	}
end

--------------------------------------------------------------------------------
-- Действия
--------------------------------------------------------------------------------

function Router.bind(ctx)
	ACTIONS = {
		[Net.Actions.Snapshot] = function(player)
			return Router.snapshot(ctx, player)
		end,

		[Net.Actions.OpenCase] = function(player, data, profile)
			return ctx.Services.Cases.open(ctx, player, {
				caseId = tostring(data.caseId or ""),
				count = ctx.uint(data.count, 1, Config.Limits.CaseMaxCount),
			}, profile)
		end,

		[Net.Actions.Upgrade] = function(player, data, profile)
			return ctx.Services.Upgrade.upgrade(ctx, player, {
				uids = ctx.uids(data.uids),
				targetId = ctx.uint(data.targetId, -1, 1e6),
			}, profile)
		end,

		[Net.Actions.Wheel] = function(player, data, profile)
			return ctx.Services.Wheel.spin(ctx, player, {
				bet = ctx.uint(data.bet, 0, Config.Limits.BetMax),
			}, profile)
		end,

		[Net.Actions.Contract] = function(player, data, profile)
			return ctx.Services.Contract.sign(ctx, player, {
				uids = ctx.uids(data.uids),
			}, profile)
		end,

		[Net.Actions.Battle] = function(player, data, profile)
			return ctx.Services.Battle.start(ctx, player, {
				caseId = tostring(data.caseId or ""),
				rounds = ctx.uint(data.rounds, 1, Config.Limits.BattleRoundsMax),
			}, profile)
		end,

		[Net.Actions.MinerStart] = function(player, data, profile)
			return ctx.Services.Miner.start(ctx, player, {
				bet = ctx.uint(data.bet, 0, Config.Limits.BetMax),
				mines = ctx.uint(data.mines, 3, Config.Limits.MinerMaxMines),
			}, profile)
		end,

		[Net.Actions.MinerPick] = function(player, data, profile)
			return ctx.Services.Miner.pick(ctx, player, {
				cell = ctx.uint(data.cell, 0, Config.Limits.MinerCells),
			}, profile)
		end,

		[Net.Actions.MinerCashout] = function(player, data, profile)
			return ctx.Services.Miner.cashout(ctx, player, {}, profile)
		end,

		[Net.Actions.CardDeal] = function(player, data, profile)
			return ctx.Services.Cards.deal(ctx, player, {
				pick = ctx.uint(data.pick, 1, 5),
			}, profile)
		end,

		[Net.Actions.Sell] = function(player, data, profile)
			local uids = ctx.uids(data.uids)
			if #uids == 0 then
				ctx.fail("badRequest", "Не выбраны предметы")
			end
			local sold = ctx.Economy.sellItems(profile, uids)
			if sold <= 0 then
				ctx.fail("noItem", "Этих предметов нет в инвентаре")
			end
			ctx.addHistory(profile, "Продажа предметов", sold)
			return { sold = sold, balance = profile.coins }
		end,

		[Net.Actions.SellAll] = function(player, data, profile)
			local uids = {}
			for _, entry in ipairs(profile.inventory) do
				table.insert(uids, entry.u)
			end
			if #uids == 0 then
				ctx.fail("noItem", "Инвентарь пуст")
			end
			local sold = ctx.Economy.sellItems(profile, uids)
			ctx.addHistory(profile, "Продажа всего инвентаря", sold)
			return { sold = sold, balance = profile.coins }
		end,

		[Net.Actions.Quest] = function(player, data, profile)
			local result = ctx.Meta.claimQuest(profile, tostring(data.key or ""))
			if not result.ok then
				ctx.fail(result.err or "badRequest", result.errText or "Не получилось забрать награду")
			end
			return { reward = result.reward, balance = profile.coins }
		end,

		[Net.Actions.Daily] = function(player, data, profile)
			local result = ctx.Meta.claimDaily(profile)
			if not result.ok then
				ctx.fail(result.err or "cooldown", result.errText or "Сегодня уже получено")
			end
			return { reward = result.reward, streak = result.streak, balance = profile.coins }
		end,

		[Net.Actions.Leaderboard] = function(player, data, profile)
			local kind = tostring(data.kind or "drops")
			if kind ~= "drops" and kind ~= "cases" and kind ~= "up" and kind ~= "lvl" then
				kind = "drops"
			end
			return { kind = kind, rows = ctx.Leaderboard.top(kind, Config.Limits.LeaderboardSize) }
		end,

		[Net.Actions.ResetSeeds] = function(player, data, profile)
			profile.seeds = Router.newSeedSet(profile.seeds)
			ctx.addHistory(profile, "Ротация сидов честности", 0)
			return { seeds = { serverSeedHash = profile.seeds.serverSeedHash, clientSeed = profile.seeds.clientSeed } }
		end,

		[Net.Actions.AdminState] = function(player, data, profile)
			return ctx.Services.Admin.state(ctx, player)
		end,

		[Net.Actions.AdminSave] = function(player, data, profile)
			return ctx.Services.Admin.save(ctx, player, data.overrides)
		end,
	}

	for name, service in pairs(ctx.Services) do
		if service.init then
			local ok, err = pcall(service.init, ctx)
			if not ok then
				warn(string.format("FortBattle: сервис %s.init упал: %s", tostring(name), tostring(err)))
			end
		end
		if Config.Debug.Verbose then
			logFormat("сервис", name, "подключён")
		end
	end

	ctx.Remotes.Request.OnServerInvoke = function(player, action, data)
		if type(action) ~= "string" or (data ~= nil and type(data) ~= "table") then
			return { ok = false, err = "badRequest", errText = "Некорректный запрос" }
		end

		local now = os.clock()
		if action ~= Net.Actions.Snapshot then
			local last = ctx.rate[player]
			if last and (now - last) < (Config.Limits.RequestCooldownMs / 1000) then
				return { ok = false, err = "rateLimited", errText = "Слишком часто, подожди немного" }
			end
			ctx.rate[player] = now
		end

		local handler = ACTIONS[action]
		if not handler then
			return { ok = false, err = "notFound", errText = "Неизвестное действие" }
		end

		-- Профиль может ещё грузиться (DataStore): ждём до 5 секунд
		local profile = ctx.getProfile(player)
		if not profile then
			for _ = 1, 20 do
				task.wait(0.25)
				profile = ctx.getProfile(player)
				if profile then
					break
				end
			end
		end
		if not profile then
			return { ok = false, err = "internal", errText = "Профиль ещё загружается, попробуй через пару секунд" }
		end

		local ok, result = pcall(handler, player, data or {}, profile)
		if not ok then
			if type(result) == "table" and result.err then
				return { ok = false, err = result.err, errText = result.errText }
			end
			warn(string.format("FortBattle: действие %s упало: %s", action, tostring(result)))
			return { ok = false, err = "internal", errText = "Внутренняя ошибка сервера" }
		end

		ctx.touch(profile)
		if action ~= Net.Actions.Snapshot and action ~= Net.Actions.Leaderboard and action ~= Net.Actions.AdminState then
			Router.pushState(ctx, player)
		end
		return { ok = true, data = result }
	end
end

return Router
