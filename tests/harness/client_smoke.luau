--!nonstrict
-- Смоук-тест клиента: поднимает настоящие Store/Notice/Navigation/экраны на моке Roblox
-- и прогоняет все вкладки, ленты и кнопки. Ошибки падают в harness.errors.
-- Запускается из tests/_harness.luau (сборка tools/make_harness.py).

return function(harness)
	local Instance = harness.env.Instance
	local requireModule = harness.require
	local nodes = harness.nodes

	local function mod(path)
		local node = nodes[path]
		assert(node, "нет узла модуля: " .. path)
		return requireModule(node)
	end

	----------------------------------------------------------------
	-- Фейковые данные сервера
	----------------------------------------------------------------
	local function snapshot(overrides)
		local base = {
			coins = 5000,
			xp = 100,
			level = 2,
			levelStart = 40,
			levelNext = 160,
			levelProgress = 0.5,
			toNext = 60,
			inventory = { { u = 1, id = 4 }, { u = 2, id = 10 }, { u = 3, id = 14 }, { u = 4, id = 39 } },
			stats = {
				opened = 12,
				spent = 900,
				best = 2400,
				upT = 5,
				upW = 2,
				spins = 3,
				cards = 1,
				battles = 2,
				battlesW = 1,
				contracts = 1,
				mines = 4,
				drops = 12,
			},
			history = {
				{ t = "Кейс «Сумерки» ×1: Кибер-Волк", d = 20, ts = 0 },
				{ t = "Апгрейд не удался: «Маска Тумана»", d = -320, ts = 0 },
			},
			quests = { date = "2026-11-22", progress = { open = 2, up = 1, wheel = 3 }, claimed = {} },
			daily = { streak = 2, claimable = true, nextReward = 40, dayIndex = 3 },
			freeCaseReadyMs = 0,
			seeds = { serverSeedHash = string.rep("a", 64), clientSeed = "deadbeef", nonce = 7 },
			miner = nil,
			admin = true,
			name = "Тест",
			userName = "@harness",
			serverTime = 1763748000,
		}
		for key, value in pairs(overrides or {}) do
			base[key] = value
		end
		return base
	end

	local ADMIN_OVERRIDES = {
		cases = {
			start = { w = { c = 50, r = 50 }, items = { [0] = 2 }, pool = {} },
		},
	}

	-- Ответы сервера на действия (по контракту A5/§5)
	local function respond(action, data)
		data = data or {}
		if action == "snapshot" then
			return { ok = true, data = snapshot() }
		elseif action == "openCase" then
			return {
				ok = true,
				data = {
					caseId = data.caseId,
					count = data.count or 1,
					items = { 4, 10 },
					uids = { 1, 2 },
					cost = 50,
					balance = 4950,
					free = false,
				},
			}
		elseif action == "upgrade" then
			return {
				ok = true,
				data = {
					win = true,
					roll = 0.12,
					chance = 0.4,
					targetId = 14,
					got = 5,
					burned = { 4 },
					srcValue = 70,
					tgtValue = 2400,
					balance = 4950,
				},
			}
		elseif action == "wheel" then
			return { ok = true, data = { index = 18, mult = 8, bet = 50, payout = 400, balance = 5350 } }
		elseif action == "contract" then
			return {
				ok = true,
				data = {
					factor = 1.2,
					targetValue = 600,
					rewardId = 11,
					count = 3,
					value = 600,
					burned = { 4, 10, 14 },
					balance = 5350,
				},
			}
		elseif action == "battle" then
			return {
				ok = true,
				data = {
					caseId = data.caseId,
					rounds = data.rounds or 1,
					cost = 100,
					mine = { 4, 10 },
					theirs = { 0, 2 },
					mineSum = 175,
					theirsSum = 40,
					win = 1,
					balance = 5250,
				},
			}
		elseif action == "minerStart" then
			return {
				ok = true,
				data = { bet = data.bet or 50, mines = data.mines or 3, opened = {}, safeTotal = 22, mult = 0.96, balance = 4950 },
			}
		elseif action == "minerPick" then
			return {
				ok = true,
				data = { cell = data.cell, hit = false, opened = { data.cell }, mult = 1.09, payout = 0, balance = 4950 },
			}
		elseif action == "minerCashout" then
			return { ok = true, data = { opened = { 1, 2, 3 }, mult = 1.25, payout = 62, balance = 5012 } }
		elseif action == "cardDeal" then
			return {
				ok = true,
				data = { items = { 4, 10, 14, 0, 2 }, picked = data.pick or 1, prize = 2400, balance = 7350 },
			}
		elseif action == "sell" then
			return { ok = true, data = { sold = 70, balance = 5070 } }
		elseif action == "sellAll" then
			return { ok = true, data = { sold = 300, balance = 5300 } }
		elseif action == "quest" then
			return { ok = true, data = { reward = 40, balance = 5340 } }
		elseif action == "daily" then
			return { ok = true, data = { reward = 40, streak = 3, balance = 5380 } }
		elseif action == "leaderboard" then
			return {
				ok = true,
				data = { kind = data.kind, rows = { { name = "A", value = 100 }, { name = "B", value = 50 } } },
			}
		elseif action == "resetSeeds" then
			return { ok = true, data = { seeds = { serverSeedHash = string.rep("b", 64), clientSeed = "cafe" } } }
		elseif action == "adminState" then
			return { ok = true, data = { admin = true, overrides = ADMIN_OVERRIDES } }
		elseif action == "adminSave" then
			return { ok = true, data = { ok = true, overrides = ADMIN_OVERRIDES } }
		end
		return { ok = false, err = "harness", errText = "Тест: действие не поддержано" }
	end

	----------------------------------------------------------------
	-- Ремоуты в ReplicatedStorage
	----------------------------------------------------------------
	local replicatedStorageNode = harness.nodes["ReplicatedStorage"]
	assert(replicatedStorageNode, "нет узла ReplicatedStorage")

	local remotes = Instance.new("Folder")
	remotes.Name = "FortBattleRemotes"

	local request = Instance.new("RemoteFunction")
	request.Name = "Request"
	request.Parent = remotes
	request.InvokeServer = function(_, action, data)
		return respond(action, data)
	end

	local stateEvent = Instance.new("RemoteEvent")
	stateEvent.Name = "State"
	stateEvent.Parent = remotes

	local feedEvent = Instance.new("RemoteEvent")
	feedEvent.Name = "Feed"
	feedEvent.Parent = remotes

	replicatedStorageNode._children["FortBattleRemotes"] = remotes

	local current = snapshot()
	local function pushState(overrides)
		current = snapshot(overrides)
		stateEvent.OnClientEvent:Fire(current)
	end

	local function feedPayload()
		return {
			drops = {
				{ name = "Игрок1", itemId = 14, ts = 1763748000 },
				{ name = "Игрок2", itemId = 4, ts = 1763748001 },
				{ name = "Игрок3", itemId = 39, ts = 1763748002 },
			},
			online = 3,
			tops = {
				drops = { { name = "A", value = 2400 }, { name = "B", value = 1600 } },
				cases = { { name = "A", value = 12 } },
				up = { { name = "A", value = 2 } },
				lvl = { { name = "A", value = 5 } },
			},
		}
	end

	----------------------------------------------------------------
	-- Модули
	----------------------------------------------------------------
	local Store = mod("StarterPlayerScripts.FortBattle.Store")
	local Notice = mod("StarterPlayerScripts.FortBattle.Ui.Notice")
	local Navigation = mod("StarterPlayerScripts.FortBattle.Navigation")
	local Config = mod("ReplicatedStorage.FortBattle.Config")

	-- Повторяем последовательность src/client/init.client.luau
	local gui = Instance.new("ScreenGui")
	gui.Name = "FortBattle"
	gui.ResetOnSpawn = false

	Notice.init(gui)
	Store.init()
	harness.pump(20)

	if not Store.state() then
		harness.fail("Store.state() пустой после init — снапшот не пришёл")
		return
	end
	if Store.coins() ~= 5000 then
		harness.fail("Store.coins() = " .. tostring(Store.coins()) .. ", ожидалось 5000")
	end
	if Store.inventoryCount() ~= 4 then
		harness.fail("Store.inventoryCount() = " .. tostring(Store.inventoryCount()) .. ", ожидалось 4")
	end
	if not Store.isAdmin() then
		harness.fail("Store.isAdmin() ложен, а снапшот admin=true")
	end

	local okInit, errInit = pcall(Navigation.init, gui)
	if not okInit then
		harness.fail("Navigation.init упал: " .. tostring(errInit))
		return
	end
	harness.pump(20)

	----------------------------------------------------------------
	-- Все вкладки
	----------------------------------------------------------------
	local screenIds = { "home", "cases", "upgrade", "wheel", "battles", "contracts", "miner", "cards", "profile", "admin" }
	for _, id in ipairs(screenIds) do
		local okGo, errGo = pcall(Navigation.go, id)
		if not okGo then
			harness.fail(string.format("Navigation.go(%s) упал: %s", id, tostring(errGo)))
		elseif Navigation.current() ~= id then
			harness.fail(string.format("Navigation.go(%s): текущий экран %s", id, tostring(Navigation.current())))
		end
		local okRefresh, errRefresh = pcall(Navigation.refresh)
		if not okRefresh then
			harness.fail(string.format("Navigation.refresh на экране %s упал: %s", id, tostring(errRefresh)))
		end
		harness.pump(10)
	end

	-- Лента дропов и смена состояния (как приходит от сервера)
	feedEvent.OnClientEvent:Fire(feedPayload())
	harness.pump(10)
	pushState({ coins = 5123, history = { { t = "Колесо ×2, ставка 50", d = 50, ts = 0 } } })
	harness.pump(10)
	Navigation.refresh()

	----------------------------------------------------------------
	-- Прямые запросы через Store (обёртка, тосты, состояние)
	----------------------------------------------------------------
	local requests = {
		{ "openCase", { caseId = "start", count = 1 } },
		{ "upgrade", { uids = { 1 }, targetId = 14 } },
		{ "wheel", { bet = 50 } },
		{ "contract", { uids = { 1, 2, 3 } } },
		{ "battle", { caseId = "start", rounds = 2 } },
		{ "minerStart", { bet = 50, mines = 3 } },
		{ "minerPick", { cell = 7 } },
		{ "minerCashout", {} },
		{ "cardDeal", { pick = 2 } },
		{ "sell", { uids = { 1 } } },
		{ "sellAll", {} },
		{ "quest", { key = "open" } },
		{ "daily", {} },
		{ "leaderboard", { kind = "drops" } },
		{ "resetSeeds", {} },
		{ "adminState", {} },
		{ "adminSave", { overrides = ADMIN_OVERRIDES } },
	}
	for _, entry in ipairs(requests) do
		local action, payload = entry[1], entry[2]
		local okRequest, success, result = pcall(Store.request, action, payload, { silent = true })
		if not okRequest then
			harness.fail(string.format("Store.request(%s) упал: %s", action, tostring(success)))
		elseif not success then
			harness.fail(string.format("Store.request(%s) вернул ошибку: %s", action, tostring(result)))
		end
		harness.pump(10)
	end

	-- Ошибка сервера: клиент не должен падать, должен показать тост
	local okErr = pcall(Store.request, "openCase", { caseId = "no_such_case", count = 1 }, { silent = true })
	if not okErr then
		harness.fail("Store.request на неизвестном действии уронил клиент")
	end
	harness.pump(10)

	----------------------------------------------------------------
	-- Кликаем по всем кнопкам во всех открытых экранах
	----------------------------------------------------------------
	local clicked = 0
	local clickErrors = 0
	for pass = 1, 3 do
		local buttons = harness.allInstances("TextButton")
		for _, button in ipairs(buttons) do
			if clicked >= 220 then
				break
			end
			if not button._destroyed and button.Visible ~= false then
				clicked = clicked + 1
				local okShot, errShot = pcall(function()
					local signal = button.MouseButton1Click
					if signal then
						signal:Fire()
					end
				end)
				if not okShot then
					clickErrors = clickErrors + 1
					harness.fail(string.format("клик по кнопке «%s» упал: %s", tostring(button.Name), tostring(errShot)))
				end
				harness.pump(5)
			end
		end
		harness.pump(40)
	end

	-- После кликов экраны должны быть живы
	local okFinal = pcall(Navigation.refresh)
	if not okFinal then
		harness.fail("Navigation.refresh после кликов упал")
	end

	harness.print(string.format(
		"кликов: %d, инстансов: %d, ошибок в логах: %d",
		clicked,
		#harness.registry,
		#harness.errors
	))
	harness.print("Config.Currency = " .. tostring(Config.Currency))
end
