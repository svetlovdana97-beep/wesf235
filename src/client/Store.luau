--!nonstrict
-- Клиентское состояние: копия снапшота с сервера + запросы действий.
-- Экраны НЕ меняют состояние сами — они зовут Store.request(...), а сервер
-- присылает новый снапшот, после чего все подписчики перерисовываются.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("FortBattle")
local Net = require(Shared:WaitForChild("Net"))
local Items = require(Shared:WaitForChild("Items"))
local Notice = require(script.Parent.Ui.Notice)

local Store = {}

local player = nil
local remotes = {}
local state = nil
local feed = nil
local listeners = {}
local pending = 0

--------------------------------------------------------------------------------
-- Инициализация
--------------------------------------------------------------------------------

function Store.init()
	player = Players.LocalPlayer
	local folder = ReplicatedStorage:WaitForChild(Net.FolderName, 40)
	if not folder then
		warn("FortBattle: не найден папка ремоутов. Серверный скрипт не запущен?")
		return
	end
	remotes.Request = folder:WaitForChild(Net.RequestName, 20)
	remotes.State = folder:WaitForChild(Net.StateName, 20)
	remotes.Feed = folder:WaitForChild(Net.FeedName, 20)
	if not (remotes.Request and remotes.State) then
		warn("FortBattle: ремоуты не найдены")
		return
	end

	remotes.State.OnClientEvent:Connect(function(snapshot)
		Store.applyState(snapshot)
	end)
	if remotes.Feed then
		remotes.Feed.OnClientEvent:Connect(function(payload)
			feed = payload
			Store.notify("feed")
		end)
	end

	table.insert(listeners, function() end) -- заглушка, чтобы список не был пустым
	local ok, snapshot = Store.request(Net.Actions.Snapshot, {}, { silent = true })
	if ok and type(snapshot) == "table" then
		Store.applyState(snapshot)
	end
end

function Store.applyState(snapshot)
	if type(snapshot) ~= "table" then
		return
	end
	state = snapshot
	Store.notify("state")
end

function Store.player()
	return player or Players.LocalPlayer
end

function Store.state()
	return state
end

function Store.feed()
	return feed
end

--------------------------------------------------------------------------------
-- Запросы
--------------------------------------------------------------------------------

-- Store.request("openCase", {caseId = "start", count = 1})
-- -> true, data | false, errCode
function Store.request(action, data, opts)
	opts = opts or {}
	if not remotes.Request then
		if not opts.silent then
			Notice.error("Нет соединения с сервером")
		end
		return false, "noRemote"
	end
	pending = pending + 1
	local ok, response = pcall(function()
		return remotes.Request:InvokeServer(action, data or {})
	end)
	pending = math.max(0, pending - 1)

	if not ok then
		warn(string.format("FortBattle: запрос %s упал: %s", tostring(action), tostring(response)))
		if not opts.silent then
			Notice.error("Сервер не ответил, попробуй ещё раз")
		end
		return false, "network"
	end
	if type(response) ~= "table" then
		if not opts.silent then
			Notice.error("Некорректный ответ сервера")
		end
		return false, "badResponse"
	end
	if response.ok then
		return true, response.data
	end
	local errText = response.errText or "Не получилось"
	if not opts.silent then
		Notice.error(errText)
	end
	return false, response.err or "error"
end

function Store.isPending()
	return pending > 0
end

--------------------------------------------------------------------------------
-- Подписки
--------------------------------------------------------------------------------

function Store.subscribe(callback)
	local token = { callback = callback, alive = true }
	table.insert(listeners, token)
	return token
end

function Store.unsubscribe(token)
	for index, entry in ipairs(listeners) do
		if entry == token then
			table.remove(listeners, index)
			return
		end
	end
end

function Store.notify(kind)
	for _, token in ipairs(listeners) do
		if type(token) == "table" and token.callback then
			local ok, err = pcall(token.callback, state, feed, kind)
			if not ok then
				warn("FortBattle: ошибка подписчика: " .. tostring(err))
			end
		end
	end
end

--------------------------------------------------------------------------------
-- Удобные геттеры
--------------------------------------------------------------------------------

function Store.coins()
	return state and state.coins or 0
end

function Store.level()
	return state and state.level or 1
end

function Store.isAdmin()
	return state and state.admin == true
end

function Store.name()
	return (state and (state.name or state.userName)) or (player and player.DisplayName) or "Игрок"
end

function Store.userName()
	if state and state.userName then
		return state.userName
	end
	return player and ("@" .. player.Name) or "@"
end

function Store.itemDef(itemId)
	return Items.get(itemId)
end

function Store.itemPrice(itemId)
	return Items.price(itemId)
end

-- Инвентарь, отсортированный по цене (дорогие сверху)
function Store.inventory()
	if not state or not state.inventory then
		return {}
	end
	local copy = {}
	for _, entry in ipairs(state.inventory) do
		table.insert(copy, entry)
	end
	table.sort(copy, function(a, b)
		return Items.price(a.id) > Items.price(b.id)
	end)
	return copy
end

function Store.invValue()
	local sum = 0
	if not state or not state.inventory then
		return 0
	end
	for _, entry in ipairs(state.inventory) do
		sum = sum + Items.price(entry.id)
	end
	return sum
end

function Store.inventoryCount()
	return state and state.inventory and #state.inventory or 0
end

function Store.hasItem(uid)
	if not state or not state.inventory then
		return false
	end
	for _, entry in ipairs(state.inventory) do
		if entry.u == uid then
			return true
		end
	end
	return false
end

function Store.quests()
	return state and state.quests or { date = "", progress = {}, claimed = {} }
end

function Store.daily()
	return state and state.daily or { streak = 0, claimable = false, nextReward = 0 }
end

function Store.miner()
	return state and state.miner or nil
end

function Store.stats()
	return state and state.stats or {}
end

function Store.freeCaseReady()
	return state == nil or (state.freeCaseReadyMs or 0) <= 0
end

return Store
