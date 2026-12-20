--!nonstrict
-- Лента дропов и онлайн. Живёт только в памяти сервера (не в DataStore).
-- Контракт: docs/ARCHITECTURE.md A4 (§15 GAME_DESIGN: ник, предмет, время).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("FortBattle")
local Config = require(Shared:WaitForChild("Config"))
local Items = require(Shared:WaitForChild("Items"))

local Drops = {}

local FEED_SIZE = math.max(1, Config.Limits.FeedSize or 40)
local FEED_KEEP_MS = math.max(1000, Config.Limits.FeedKeepMs or (6 * 3600 * 1000))
-- С этой цены дроп считается «громким» и лента пушится сразу (§6)
local LOUD_PRICE = 1000

local ctx = nil
-- Новые записи в начале: {{name, itemId, ts}, ...}
local feed = {}

local function nowMs()
	if ctx and ctx.nowMs then
		local ok, value = pcall(ctx.nowMs)
		if ok and type(value) == "number" and value == value then
			return value
		end
	end
	return os.time() * 1000
end

local function intOr(value, default)
	local number = tonumber(value)
	if not number or number ~= number or number == math.huge or number == -math.huge then
		return default
	end
	return math.floor(number)
end

function Drops.init(context)
	ctx = context
end

-- Добавить дроп в ленту. Обновляет profile.stats.drops, если профиль уже загружен.
function Drops.push(player, itemId)
	if not player then
		return
	end
	local id = intOr(itemId, -1)
	local item = Items.byId[id]
	if not item then
		return
	end

	local name = tostring(player.DisplayName or player.Name or "Игрок")
	-- новые первыми
	table.insert(feed, 1, { name = name, itemId = id, ts = nowMs() })
	while #feed > FEED_SIZE do
		table.remove(feed)
	end

	-- счётчик дропов (A4: Drops.push обновляет stats.drops; профиль берём из ctx.Profile)
	local profile = nil
	if ctx and ctx.Profile and ctx.Profile.get then
		local ok, result = pcall(ctx.Profile.get, player)
		if ok then
			profile = result
		end
	end
	if type(profile) == "table" and type(profile.stats) == "table" then
		profile.stats.drops = math.max(0, intOr(profile.stats.drops, 0)) + 1
	end

	-- крупный дроп — сразу обновляем ленту у всех
	local price = math.max(0, intOr(item.p, 0))
	if price >= LOUD_PRICE and ctx and ctx.pushFeed then
		pcall(ctx.pushFeed, true)
	end
end

-- Копия ленты (новые первые)
function Drops.feed()
	local out = table.create(#feed)
	for index, entry in ipairs(feed) do
		out[index] = { name = entry.name, itemId = entry.itemId, ts = entry.ts }
	end
	return out
end

-- Сколько игроков сейчас с загруженным профилем
function Drops.onlineCount()
	local count = 0
	local profileService = ctx and ctx.Profile
	if not profileService or not profileService.get then
		return 0
	end
	for _, player in ipairs(Players:GetPlayers()) do
		local ok, profile = pcall(profileService.get, player)
		if ok and profile ~= nil then
			count = count + 1
		end
	end
	return count
end

-- Чистка старых записей (зовётся из init.server.luau раз в 5 секунд)
function Drops.periodic()
	local oldest = nowMs() - FEED_KEEP_MS
	local kept = {}
	for _, entry in ipairs(feed) do
		if entry.ts > oldest then
			table.insert(kept, entry)
		end
	end
	feed = kept
end

return Drops
