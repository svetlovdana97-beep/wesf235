--!nonstrict
-- Топы игроков по 4 метрикам. In-memory: Router зовёт update после каждого действия.
-- Контракт: docs/ARCHITECTURE.md A4 (§15 GAME_DESIGN).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("FortBattle")
local Config = require(Shared:WaitForChild("Config"))
local Formulas = require(Shared:WaitForChild("Formulas"))

local Leaderboard = {}

local LEADERBOARD_SIZE = math.max(1, Config.Limits.LeaderboardSize or 10)
local KINDS = { drops = true, cases = true, up = true, lvl = true }

local ctx = nil
-- [имя игрока] = {name, drops, cases, up, lvl}
local entries = {}

local function intOr(value, default)
	local number = tonumber(value)
	if not number or number ~= number or number == math.huge or number == -math.huge then
		return default
	end
	return math.floor(number)
end

function Leaderboard.init(context)
	ctx = context
end

-- Обновить запись игрока: drops = stats.best, cases = stats.opened, up = stats.upW, lvl = уровень
function Leaderboard.update(profile, playerName)
	if type(profile) ~= "table" then
		return
	end
	local name = type(playerName) == "string" and playerName or nil
	if not name or name == "" then
		return
	end

	local stats = type(profile.stats) == "table" and profile.stats or {}
	local xp = math.max(0, intOr(profile.xp, 0))

	entries[name] = {
		name = name,
		drops = math.max(0, intOr(stats.best, 0)),
		cases = math.max(0, intOr(stats.opened, 0)),
		up = math.max(0, intOr(stats.upW, 0)),
		lvl = Formulas.levelFromXp(xp),
	}
end

function Leaderboard.remove(playerName)
	if type(playerName) == "string" and entries[playerName] then
		entries[playerName] = nil
	end
end

-- Топ по метрике: kind = "drops" | "cases" | "up" | "lvl", по убыванию
function Leaderboard.top(kind, limit)
	if not KINDS[kind] then
		kind = "drops"
	end
	limit = intOr(limit, LEADERBOARD_SIZE)
	if limit < 1 then
		limit = 1
	elseif limit > LEADERBOARD_SIZE then
		limit = LEADERBOARD_SIZE
	end

	local rows = {}
	for _, entry in pairs(entries) do
		table.insert(rows, { name = entry.name, value = entry[kind] or 0 })
	end
	table.sort(rows, function(a, b)
		if a.value == b.value then
			return a.name < b.name
		end
		return a.value > b.value
	end)

	while #rows > limit do
		table.remove(rows)
	end
	return rows
end

return Leaderboard
