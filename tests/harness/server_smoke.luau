--!nonstrict
-- Серверный смоук-тест: настоящие Router + все сервисы на моке DataStore/Players.
-- Проверяет всю экономику end-to-end: кейсы, апгрейд, колесо, контракты, баттлы,
-- минёр, карточки, продажу, квесты, дейли, лидерборд, сиды, админку и сохранение.

return function(harness)
	local Instance = harness.env.Instance

	local function eq(actual, expected, message)
		if actual ~= expected then
			harness.fail(string.format("%s: ожидалось %s, получено %s", message, tostring(expected), tostring(actual)))
			return false
		end
		return true
	end

	local function ok(condition, message)
		if not condition then
			harness.fail(message)
			return false
		end
		return true
	end

	----------------------------------------------------------------
	-- Ремоуты
	----------------------------------------------------------------
	local replicated = harness.nodes["ReplicatedStorage"]
	assert(replicated, "нет узла ReplicatedStorage")

	local remotes = Instance.new("Folder")
	remotes.Name = "FortBattleRemotes"

	local request = Instance.new("RemoteFunction")
	request.Name = "Request"
	request.Parent = remotes

	local state = Instance.new("RemoteEvent")
	state.Name = "State"
	state.Parent = remotes

	local feed = Instance.new("RemoteEvent")
	feed.Name = "Feed"
	feed.Parent = remotes

	replicated._children["FortBattleRemotes"] = remotes

	----------------------------------------------------------------
	-- Сервисы и Router (как в init.server.luau, без Lobby)
	----------------------------------------------------------------
	local Services = harness.require(harness.nodes["ServerScriptService.FortBattle.Services"])
	local Router = harness.require(harness.nodes["ServerScriptService.FortBattle.Router"])

	-- rate limit в Router считает os.clock, а он в стенде реальный: отключаем для теста
	local Config = harness.require(harness.nodes["ReplicatedStorage.FortBattle.Config"])
	Config.Limits.RequestCooldownMs = 0

	local ctx = Router.new({ Request = request, State = state, Feed = feed }, Services)
	Router.bind(ctx)

	-- Награды за уровни в этом тесте выключаем: иначе баланс «прыгает» от XP
	Services.Meta.addXp = function(profile_, xp)
		profile_.xp = (profile_.xp or 0) + (xp or 0)
		return { levels = 0, reward = 0 }
	end

	----------------------------------------------------------------
	-- Игрок
	----------------------------------------------------------------
	local player = Instance.new("Player")
	player.Name = "ServerTester"
	player.DisplayName = "Тестер"
	player.UserId = 1001

	local PlayersService = harness.env.game:GetService("Players")
	PlayersService.GetPlayers = function()
		return { player }
	end

	local okLoad, profileOrErr = pcall(Services.Profile.load, player)
	local profile = Services.Profile.load(player)
	if not ok(profile ~= nil, "Profile.load вернул nil") then
		return
	end
	if not eq(profile.coins, 500, "стартовый баланс") then
		return
	end
	if not ok(type(profile.seeds.serverSeedHash) == "string" and #profile.seeds.serverSeedHash == 64, "seeds: нет sha256 хеша") then
		return
	end
	if not ok(profile.seeds.serverSeedHash ~= profile.seeds.serverSeed, "seeds: хеш не должен совпадать с сидом") then
		return
	end

	ctx.Profile = Services.Profile

	----------------------------------------------------------------
	-- Вызовы действий
	----------------------------------------------------------------
	local function call(action, data)
		-- обходим серверный rate limit: виртуальное время двигаем через task.wait
		task.wait(0.2)
		local response = request.OnServerInvoke(player, action, data or {})
		if type(response) ~= "table" then
			harness.fail(string.format("%s: ответ не таблица (%s)", action, tostring(response)))
			return { ok = false }
		end
		return response
	end

	local function expectOk(action, data)
		local response = call(action, data)
		if not response.ok then
			harness.fail(string.format("%s: ошибка %s (%s)", action, tostring(response.err), tostring(response.errText)))
		end
		return response
	end

	local function expectFail(action, data, expectedCode)
		local response = call(action, data)
		if response.ok then
			harness.fail(string.format("%s: ожидалась ошибка %s, а пришёл успех", action, tostring(expectedCode)))
			return response
		end
		if expectedCode and response.err ~= expectedCode then
			harness.fail(string.format("%s: код ошибки %s, ожидался %s", action, tostring(response.err), tostring(expectedCode)))
		end
		return response
	end

	----------------------------------------------------------------
	-- Снапшот
	----------------------------------------------------------------
	local snap = expectOk("snapshot")
	if snap.ok then
		local data = snap.data
		eq(data.coins, 500, "snapshot.coins")
		eq(data.level, 1, "snapshot.level")
		eq(data.admin, false, "snapshot.admin")
		eq(type(data.inventory), "table", "snapshot.inventory")
		eq(type(data.quests), "table", "snapshot.quests")
		eq(type(data.daily), "table", "snapshot.daily")
		eq(type(data.seeds.serverSeedHash), "string", "snapshot.seeds")
		eq(data.seeds.serverSeed, nil, "snapshot не должен содержать serverSeed")
	end

	----------------------------------------------------------------
	-- Кейсы
	----------------------------------------------------------------
	local open = expectOk("openCase", { caseId = "start", count = 1 })
	if open.ok then
		eq(open.data.cost, 50, "openCase.cost")
		eq(#open.data.items, 1, "openCase.items")
		eq(#open.data.uids, 1, "openCase.uids")
		eq(open.data.balance, 450, "баланс после кейса")
	end
	expectFail("openCase", { caseId = "no_such_case", count = 1 }, "invalidCase")
	expectFail("openCase", { caseId = "start", count = 999 }, "noBalance") -- count клампится до 10, денег не хватает

	-- Бесплатный кейс и его кулдаун
	local free = expectOk("openCase", { caseId = "free", count = 1 })
	if free.ok then
		eq(free.data.cost, 0, "free-кейс бесплатный")
	end
	expectFail("openCase", { caseId = "free", count = 1 }, "cooldown")

	----------------------------------------------------------------
	-- Колесо
	----------------------------------------------------------------
	local wheel = expectOk("wheel", { bet = 50 })
	if wheel.ok then
		eq(wheel.data.bet, 50, "wheel.bet")
		ok(type(wheel.data.mult) == "number", "wheel.mult число")
		eq(wheel.data.payout, math.floor(50 * wheel.data.mult), "wheel.payout")
	end
	expectFail("wheel", { bet = 0 }, "badRequest")

	----------------------------------------------------------------
	-- Апгрейд
	----------------------------------------------------------------
	local inventory = Services.Profile.get(player).inventory
	local sourceUid = inventory[1] and inventory[1].u
	if sourceUid then
		local sourcePrice = Services.Economy.sumValue(profile, { sourceUid })
		-- цель: самый дешёвый предмет, который проходит проверку eligible
		local targetId = nil
		local Items = harness.require(harness.nodes["ReplicatedStorage.FortBattle.Items"])
		local Formulas = harness.require(harness.nodes["ReplicatedStorage.FortBattle.Formulas"])
		for _, item in ipairs(Items.list) do
			if Formulas.upgradeEligible(sourcePrice, item.p) then
				targetId = item.id
				break
			end
		end
		if targetId then
			local up = expectOk("upgrade", { uids = { sourceUid }, targetId = targetId })
			if up.ok then
				ok(type(up.data.win) == "boolean", "upgrade.win bool")
				ok(type(up.data.chance) == "number", "upgrade.chance")
				eq(#up.data.burned, 1, "upgrade.burned")
			end
		else
			harness.fail("не нашлось цели для апгрейда — проверь тестовые данные")
		end
	end
	expectFail("upgrade", { uids = { 999999 }, targetId = 4 }, "noItem")

	----------------------------------------------------------------
	-- Контракты: набираем 3+ предмета кейсами
	----------------------------------------------------------------
	local currentProfile = Services.Profile.get(player)
	while #currentProfile.inventory < 3 do
		expectOk("openCase", { caseId = "start", count = 1 })
		currentProfile = Services.Profile.get(player)
	end
	local contractUids = {}
	for index = 1, 3 do
		table.insert(contractUids, currentProfile.inventory[index].u)
	end
	local contract = expectOk("contract", { uids = contractUids })
	if contract.ok then
		ok(type(contract.data.factor) == "number" and contract.data.factor >= 0.45 and contract.data.factor <= 1.45, "contract.factor")
		ok(type(contract.data.rewardId) == "number", "contract.rewardId")
	end
	expectFail("contract", { uids = { currentProfile.inventory[1] and currentProfile.inventory[1].u or 0 } }, "badRequest")

	----------------------------------------------------------------
	-- Баттлы
	----------------------------------------------------------------
	local battle = expectOk("battle", { caseId = "start", rounds = 2 })
	if battle.ok then
		eq(battle.data.cost, 100, "battle.cost")
		eq(#battle.data.mine, 2, "battle.mine")
		eq(#battle.data.theirs, 2, "battle.theirs")
		ok(battle.data.win == 1 or battle.data.win == 0 or battle.data.win == -1, "battle.win")
	end

	----------------------------------------------------------------
	-- Минёр
	----------------------------------------------------------------
	local miner = expectOk("minerStart", { bet = 50, mines = 3 })
	if miner.ok then
		local pick = expectOk("minerPick", { cell = 13 })
		if pick.ok then
			ok(type(pick.data.hit) == "boolean", "miner.hit")
			eq(pick.data.opened[1], 13, "miner.opened")
			if not pick.data.hit then
				local cash = expectOk("minerCashout")
				if cash.ok then
					ok(type(cash.data.payout) == "number", "miner.payout")
				end
			end
		end
	end
	expectFail("minerCashout", {}, "minerInactive")

	----------------------------------------------------------------
	-- Карточки
	----------------------------------------------------------------
	local cards = expectOk("cardDeal", { pick = 3 })
	if cards.ok then
		eq(#cards.data.items, 5, "cards.items")
		eq(cards.data.picked, 3, "cards.picked")
	end
	local clamped = expectOk("cardDeal", { pick = 9 })
	if clamped.ok then
		eq(clamped.data.picked, 5, "cardDeal.pick клампится к 5")
	end

	----------------------------------------------------------------
	-- Продажа
	----------------------------------------------------------------
	local beforeSell = Services.Profile.get(player).coins
	local sellUid = Services.Profile.get(player).inventory[1] and Services.Profile.get(player).inventory[1].u
	if sellUid then
		local sell = expectOk("sell", { uids = { sellUid } })
		if sell.ok then
			ok(sell.data.sold > 0, "sell.sold > 0")
			eq(sell.data.balance, beforeSell + sell.data.sold, "баланс после продажи")
		end
	end
	expectFail("sell", { uids = { 999999 } }, "noItem")

	----------------------------------------------------------------
	-- Квесты и дейли
	----------------------------------------------------------------
	local quest = expectOk("quest", { key = "open" })
	if quest.ok then
		ok(quest.data.reward > 0, "quest.reward")
	end
	expectFail("quest", { key = "open" }, nil) -- уже получено

	local daily = expectOk("daily")
	if daily.ok then
		ok(daily.data.reward > 0, "daily.reward")
		eq(daily.data.streak, 1, "daily.streak")
	end
	expectFail("daily", {}, nil)

	----------------------------------------------------------------
	-- Лидерборд и сиды
	----------------------------------------------------------------
	expectOk("leaderboard", { kind = "drops" })
	expectOk("leaderboard", { kind = "unknown" })
	local seedsBefore = Services.Profile.get(player).seeds.serverSeedHash
	local reset = expectOk("resetSeeds")
	if reset.ok then
		ok(Services.Profile.get(player).seeds.serverSeedHash ~= seedsBefore, "resetSeeds: хеш изменился")
	end

	----------------------------------------------------------------
	-- Админка (не админ)
	----------------------------------------------------------------
	local adminState = expectOk("adminState")
	if adminState.ok then
		eq(adminState.data.admin, false, "adminState.admin")
	end
	expectFail("adminSave", { overrides = { cases = {} } }, "notAdmin")

	----------------------------------------------------------------
	-- Сохранение: release + повторная загрузка
	----------------------------------------------------------------
	local coinsBefore = Services.Profile.get(player).coins
	local inventoryBefore = #Services.Profile.get(player).inventory
	Services.Profile.release(player)
	local reloaded = Services.Profile.load(player)
	if not ok(reloaded ~= nil, "профиль не перезагрузился") then
		return
	end
	eq(reloaded.coins, coinsBefore, "сохранённый баланс")
	eq(#reloaded.inventory, inventoryBefore, "сохранённый инвентарь")

	-- И ещё один снапшот уже для перезагруженного профиля
	local snap2 = expectOk("snapshot")
	if snap2.ok then
		eq(snap2.data.coins, coinsBefore, "снапшот после перезагрузки")
	end

	-- Посторонние значения не должны ломать сервер
	expectFail("openCase", { caseId = 123, count = "abc" }, "invalidCase")
	expectFail("upgrade", { uids = "evil", targetId = -5 }, "badRequest")
	expectFail("unknownAction", {}, "notFound")

	harness.print(string.format(
		"сервер: баланс %d FC, предметов %d, история %d",
		coinsBefore,
		inventoryBefore,
		#Services.Profile.get(player).history
	))
end
