--!nonstrict
-- Точка входа сервера: ремоуты, сервисы, лобби, игроки.
-- Порядок: сервисы инициализируются Router.bind, потом грузим профиль игрока.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("FortBattle")
local Config = require(Shared:WaitForChild("Config"))
local Net = require(Shared:WaitForChild("Net"))

local Router = require(script:WaitForChild("Router"))
local Lobby = require(script:WaitForChild("Lobby"))
local Services = require(script:WaitForChild("Services"))

local function ensureRemote(folder, className, name)
	local existing = folder:FindFirstChild(name)
	if existing then
		return existing
	end
	local instance = Instance.new(className)
	instance.Name = name
	instance.Parent = folder
	return instance
end

-- Ремоуты: клиент ждёт папку FortBattleRemotes в ReplicatedStorage
local folder = ReplicatedStorage:FindFirstChild(Net.FolderName)
if not folder then
	folder = Instance.new("Folder")
	folder.Name = Net.FolderName
	folder.Parent = ReplicatedStorage
end

local remotes = {
	Request = ensureRemote(folder, "RemoteFunction", Net.RequestName),
	State = ensureRemote(folder, "RemoteEvent", Net.StateName),
	Feed = ensureRemote(folder, "RemoteEvent", Net.FeedName),
}

local ctx = Router.new(remotes, Services)
Router.bind(ctx)

-- Лобби (парты): делаем после сервисов, чтобы ошибка декораций не ломала экономику.
local okLobby, lobbyError = pcall(Lobby.build, ctx)
if not okLobby then
	warn("FortBattle: лобби не собралось: " .. tostring(lobbyError))
end

--------------------------------------------------------------------------------
-- Игроки
--------------------------------------------------------------------------------

local function playerReady(player)
	local profile = ctx.Profile.load(player)
	if not profile then
		warn("FortBattle: профиль не загрузился для " .. player.Name)
		return
	end

	for name, service in pairs(Services) do
		if service.onPlayerReady then
			local ok, err = pcall(service.onPlayerReady, ctx, player, profile)
			if not ok then
				warn(string.format("FortBattle: %s.onPlayerReady упал: %s", tostring(name), tostring(err)))
			end
		end
	end

	Router.pushState(ctx, player)
	Router.pushFeed(ctx, true)
end

local function playerRemoving(player)
	local profile = ctx.Profile.get(player)
	for name, service in pairs(Services) do
		if service.onPlayerRemoving then
			local ok, err = pcall(service.onPlayerRemoving, ctx, player, profile)
			if not ok then
				warn(string.format("FortBattle: %s.onPlayerRemoving упал: %s", tostring(name), tostring(err)))
			end
		end
	end
	ctx.Profile.release(player)
	ctx.rate[player] = nil
end

Players.PlayerAdded:Connect(function(player)
	task.spawn(playerReady, player)
end)

Players.PlayerRemoving:Connect(function(player)
	task.spawn(playerRemoving, player)
end)

-- Если скрипт перезапустили в Studio, игрок мог уже быть в игре
for _, player in ipairs(Players:GetPlayers()) do
	task.spawn(playerReady, player)
end

--------------------------------------------------------------------------------
-- Периодические задачи: лента дропов, топы, онлайн
--------------------------------------------------------------------------------

task.spawn(function()
	while true do
		task.wait(5)
		local ok, err = pcall(function()
			ctx.Drops.periodic()
			Router.pushFeed(ctx)
		end)
		if not ok then
			warn("FortBattle: периодика упала: " .. tostring(err))
		end
	end
end)

print(string.format("[FortBattle] сервер запущен, версия %s, магазин: %d предметов, %d кейсов", Config.Version, ctx.Items.count(), #ctx.Cases.list))
