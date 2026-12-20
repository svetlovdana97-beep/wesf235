--!nonstrict
-- Экономика: баланс, инвентарь, продажа. Все суммы — целые FC.
-- Контракт: docs/ARCHITECTURE.md §4 (профиль) и A4 (сигнатуры).
-- Зависит от Meta (опыт/уровни), поэтому в Services/init.luau Meta идёт первой.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("FortBattle")
local Config = require(Shared:WaitForChild("Config"))
local Items = require(Shared:WaitForChild("Items"))

-- Сестринский модуль: нужен только для Economy.addXp (§5)
local Meta = require(script.Parent.Meta)

local Economy = {}

local INVENTORY_MAX = Config.Limits.InventoryMax
local MAX_COINS = 1e12

--------------------------------------------------------------------------------
-- Утилиты
--------------------------------------------------------------------------------

-- Безопасное целое: защита от NaN, бесконечностей, строк и мусора
local function intOr(value, default)
	local number = tonumber(value)
	if not number or number ~= number or number == math.huge or number == -math.huge then
		return default
	end
	return math.floor(number)
end

local function ensureInventory(profile)
	local inventory = profile.inventory
	if type(inventory) ~= "table" then
		inventory = {}
		profile.inventory = inventory
	end
	return inventory
end

local function ensureStats(profile)
	local stats = profile.stats
	if type(stats) ~= "table" then
		stats = {}
		profile.stats = stats
	end
	return stats
end

--------------------------------------------------------------------------------
-- Баланс
--------------------------------------------------------------------------------

-- Начислить FC (n >= 0). Возвращает новый баланс.
function Economy.addCoins(profile, amount)
	if type(profile) ~= "table" then
		return 0
	end
	local value = intOr(amount, 0)
	if value <= 0 then
		return math.max(0, intOr(profile.coins, 0))
	end
	local coins = math.max(0, intOr(profile.coins, 0))
	profile.coins = math.min(MAX_COINS, coins + value)
	return profile.coins
end

-- Списать FC, если хватает. true — списано, false — не хватает.
function Economy.spend(profile, amount)
	if type(profile) ~= "table" then
		return false
	end
	local value = intOr(amount, 0)
	if value <= 0 then
		-- бесплатно: платить нечего
		return true
	end
	local coins = math.max(0, intOr(profile.coins, 0))
	if coins < value then
		return false
	end
	profile.coins = coins - value
	return true
end

--------------------------------------------------------------------------------
-- Инвентарь
--------------------------------------------------------------------------------

-- Положить предмет в инвентарь. Возвращает uid или nil (неверный id / инвентарь полон).
function Economy.addItem(profile, itemId)
	if type(profile) ~= "table" then
		return nil
	end
	local id = intOr(itemId, -1)
	local item = Items.byId[id]
	if not item then
		return nil
	end

	local inventory = ensureInventory(profile)
	if #inventory >= INVENTORY_MAX then
		return nil
	end

	local uid = math.max(1, intOr(profile.nextUid, 1))
	-- на всякий случай не выдаём уже занятый uid (битые данные из старых версий)
	if inventory[1] ~= nil then
		local used = {}
		for _, entry in ipairs(inventory) do
			if type(entry) == "table" and entry.u ~= nil then
				used[entry.u] = true
			end
		end
		while used[uid] do
			uid = uid + 1
		end
	end

	profile.nextUid = uid + 1
	table.insert(inventory, { u = uid, id = id })

	-- лучший дроп за всё время
	local stats = ensureStats(profile)
	local best = math.max(0, intOr(stats.best, 0))
	local price = math.max(0, intOr(item.p, 0))
	if price > best then
		stats.best = price
	end

	return uid
end

-- Собрать множество uid из аргумента
local function uidSet(uids)
	local set = {}
	if type(uids) ~= "table" then
		return set
	end
	for _, raw in ipairs(uids) do
		local uid = intOr(raw, 0)
		if uid > 0 then
			set[uid] = true
		end
	end
	return set
end

-- Удалить предметы из инвентаря (только реально принадлежащие).
-- Возвращает {count = сколько удалено, value = их суммарная цена}.
function Economy.removeItems(profile, uids)
	if type(profile) ~= "table" then
		return { count = 0, value = 0 }
	end
	local wanted = uidSet(uids)
	if next(wanted) == nil then
		return { count = 0, value = 0 }
	end

	local inventory = ensureInventory(profile)
	local remaining = table.create(#inventory)
	local count = 0
	local value = 0
	for _, entry in ipairs(inventory) do
		if type(entry) == "table" and wanted[entry.u] then
			count = count + 1
			value = value + math.max(0, intOr(Items.price(entry.id), 0))
		else
			table.insert(remaining, entry)
		end
	end

	if count > 0 then
		profile.inventory = remaining
	end
	return { count = count, value = value }
end

-- Сумма цен принадлежащих игроку предметов из списка uid
function Economy.sumValue(profile, uids)
	if type(profile) ~= "table" then
		return 0
	end
	local wanted = uidSet(uids)
	if next(wanted) == nil then
		return 0
	end

	local sum = 0
	for _, entry in ipairs(ensureInventory(profile)) do
		if type(entry) == "table" and wanted[entry.u] then
			sum = sum + math.max(0, intOr(Items.price(entry.id), 0))
		end
	end
	return sum
end

-- Продать предметы: удалить и начислить полную стоимость. Возвращает сумму.
function Economy.sellItems(profile, uids)
	local removed = Economy.removeItems(profile, uids)
	local value = math.max(0, intOr(removed.value, 0))
	if value > 0 then
		Economy.addCoins(profile, value)
	end
	return value
end

-- Суммарная стоимость всего инвентаря
function Economy.inventoryValue(profile)
	if type(profile) ~= "table" then
		return 0
	end
	local sum = 0
	for _, entry in ipairs(ensureInventory(profile)) do
		if type(entry) == "table" then
			sum = sum + math.max(0, intOr(Items.price(entry.id), 0))
		end
	end
	return sum
end

--------------------------------------------------------------------------------
-- Опыт (§5: Economy.addXp вызывает Meta.levelUp внутри)
--------------------------------------------------------------------------------

function Economy.addXp(profile, xp)
	if type(profile) ~= "table" then
		return { levels = 0, reward = 0 }
	end
	return Meta.addXp(profile, xp)
end

return Economy
