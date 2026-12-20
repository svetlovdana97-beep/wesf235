--!nonstrict
-- Проверка настоящего bootstrap: require(init.server) — ремоуты, сервисы, лобби,
-- PlayerAdded, первый снапшот и одно игровое действие через Router.

return function(harness)
	local Instance = harness.env.Instance

	local function fail(message)
		harness.fail(message)
	end

	-- 1. Запускаем серверный скрипт ровно так, как это сделает Roblox
	local okServer, serverErr = pcall(function()
		return harness.require(harness.nodes["ServerScriptService.FortBattle"])
	end)
	if not okServer then
		fail("init.server упал при загрузке: " .. tostring(serverErr))
		return
	end

	-- 2. Ремоуты должны появиться в ReplicatedStorage
	local replicated = harness.nodes["ReplicatedStorage"]
	local folder = replicated._children["FortBattleRemotes"]
	if not folder then
		fail("init.server не создал папку FortBattleRemotes")
		return
	end
	local request = folder:FindFirstChild("Request")
	local stateEvent = folder:FindFirstChild("State")
	local feedEvent = folder:FindFirstChild("Feed")
	if not (request and stateEvent and feedEvent) then
		fail("init.server создал не все ремоуты")
		return
	end

	-- 3. Лобби построено (Part/Model/Spawn) без ассетов
	local workspaceInstance = harness.env.workspace
	local lobby = workspaceInstance:FindFirstChild("FortBattleLobby")
	if not lobby then
		fail("Lobby.build не создал модель FortBattleLobby")
	else
		local parts = 0
		for _, child in ipairs(lobby:GetDescendants()) do
			if child.ClassName == "Part" then
				parts = parts + 1
			end
		end
		if parts < 10 then
			fail("лобби подозрительно пустое: частей " .. tostring(parts))
		end
		harness.print("лобби: частей " .. tostring(parts))
	end

	-- 4. Игрок заходит: PlayerAdded -> Profile.load -> onPlayerReady -> снапшот
	local player = Instance.new("Player")
	player.Name = "BootTester"
	player.DisplayName = "Бут"
	player.UserId = 2002

	local PlayersService = harness.env.game:GetService("Players")
	PlayersService.GetPlayers = function()
		return { player }
	end
	PlayersService.PlayerAdded:Fire(player)
	harness.pump(50)

	local Services = harness.require(harness.nodes["ServerScriptService.FortBattle.Services"])
	local profile = Services.Profile.get(player)
	if not profile then
		fail("профиль не загрузился через PlayerAdded")
		return
	end
	if profile.coins ~= 500 then
		fail("стартовый баланс " .. tostring(profile.coins) .. ", ожидалось 500")
	end

	-- 5. Первый снапшот и одно действие через настоящий RemoteFunction
	local snap = request.OnServerInvoke(player, "snapshot", {})
	if type(snap) ~= "table" or not snap.ok then
		fail("snapshot через ремоут не сработал")
		return
	end
	if snap.data.coins ~= 500 or snap.data.admin ~= false then
		fail("снапшот содержит неверные данные")
	end

	local open = request.OnServerInvoke(player, "openCase", { caseId = "start", count = 1 })
	if type(open) ~= "table" or not open.ok then
		fail("openCase через ремоут не сработал: " .. tostring(open and open.errText))
		return
	end
	if #Services.Profile.get(player).inventory ~= 1 then
		fail("после кейса в инвентаре не 1 предмет")
	end

	-- 6. Игрок выходит: PlayerRemoving -> Profiles.release
	PlayersService.PlayerRemoving:Fire(player)
	harness.pump(30)
	if Services.Profile.get(player) ~= nil then
		fail("после PlayerRemoving профиль остался в кэше")
	end
	if not Services.Profile.load(player) then
		fail("профиль не загрузился повторно после выхода")
	end

	-- 7. Лента и онлайн не падают
	Services.Drops.periodic()
	local feed = Services.Drops.feed()
	if type(feed) ~= "table" then
		fail("Drops.feed вернул не таблицу")
	end

	harness.print("bootstrap: ремоуты, лобби, профиль, кейс, выход — ок")
end
