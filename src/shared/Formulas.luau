--!nonstrict
-- Чистые формулы игры. Перенос логики из index.html, с теми же числами.
-- Модуль без Roblox API: используется и сервером, и клиентом (для превью шансов),
-- и локальными юнит-тестами через luau.exe.

local Config = require(script.Parent.Config)
local Rarity = require(script.Parent.Rarity)
local Items = require(script.Parent.Items)
local Cases = require(script.Parent.Cases)

local Formulas = {}

-- Насколько реже выпадают дорогие предметы внутри редкости
local RARITY_PENALTY = { c = 1, r = 0.85, e = 0.55, l = 0.28, m = 0.12 }

local function clamp(value, minValue, maxValue)
	if value < minValue then
		return minValue
	elseif value > maxValue then
		return maxValue
	end
	return value
end

local function priceOf(item)
	return item and item.p or 0
end

--------------------------------------------------------------------------------
-- Кейсы
--------------------------------------------------------------------------------

-- Тематическая близость предмета к теме кейса (0 = не подходит)
function Formulas.themeScore(item, theme)
	local keys = Config.ThemeKeys[theme]
	if not keys then
		return 0
	end
	local name = string.lower(item.n)
	local score = 0
	for _, keyword in ipairs(keys) do
		if string.find(name, keyword, 1, true) then
			score = score + 3
		end
	end
	if theme == "legend" and (item.r == "l" or item.r == "m") then
		score = score + 2
	elseif theme == "uv" and (item.r == "e" or item.r == "l" or item.r == "m") then
		score = score + 1
	elseif theme == "hall" and (item.r == "e" or item.r == "l") then
		score = score + 1
	elseif theme == "start" and (item.r == "c" or item.r == "r") then
		score = score + 1
	elseif theme == "daily" and item.r == "c" then
		score = score + 1
	end
	return score
end

-- Пул предметов кейса (с учётом админских оверрайдов)
function Formulas.casePool(case, override)
	override = override or {}

	if override.pool and #override.pool > 0 then
		local allowed = {}
		for _, id in ipairs(override.pool) do
			allowed[id] = true
		end
		local pool = {}
		for _, item in ipairs(Items.list) do
			if allowed[item.id] then
				table.insert(pool, item)
			end
		end
		if #pool > 0 then
			return pool
		end
	end

	if case.onlyHighRarity then
		local pool = {}
		for _, item in ipairs(Items.list) do
			if item.r == "e" or item.r == "l" or item.r == "m" then
				table.insert(pool, item)
			end
		end
		if #pool > 0 then
			return pool
		end
	end

	local themed = {}
	for _, item in ipairs(Items.list) do
		if Formulas.themeScore(item, case.theme or "") > 0 then
			table.insert(themed, item)
		end
	end
	if #themed >= 12 then
		return themed
	end

	-- Мало тематических предметов: берём все предметы разрешённых редкостей,
	-- тематические — в начале списка.
	local allowedRarities = {}
	for rarity in pairs(case.w or {}) do
		allowedRarities[rarity] = true
	end
	local preferred = {}
	for _, item in ipairs(themed) do
		preferred[item.id] = true
	end
	local pool = {}
	for _, item in ipairs(themed) do
		table.insert(pool, item)
	end
	for _, item in ipairs(Items.list) do
		if allowedRarities[item.r] and not preferred[item.id] then
			table.insert(pool, item)
		end
	end
	return pool
end

-- Упорядоченные ключи редкостей (детерминированный порядок c,r,e,l,m)
local function orderedRarityKeys(weights)
	local keys = {}
	for _, key in ipairs(Rarity.order) do
		if weights[key] ~= nil then
			table.insert(keys, key)
		end
	end
	return keys
end

-- Веса редкостей с учётом оверрайдов (админка)
function Formulas.effectiveWeights(case, override)
	local base = {}
	for key, value in pairs(case.w or {}) do
		base[key] = value
	end

	local overrideWeights = (override and override.w) or {}
	local fixed = {}
	local fixedSum = 0
	for key in pairs(base) do
		local value = tonumber(overrideWeights[key])
		if value ~= nil and value >= 0 then
			fixed[key] = value
			fixedSum = fixedSum + value
		end
	end

	if fixedSum == 0 and next(fixed) == nil then
		return base
	end

	local scale = 1
	if fixedSum > 100 then
		scale = 100 / fixedSum
		fixedSum = 100
	end

	local untouched = {}
	local untouchedSum = 0
	for key, value in pairs(base) do
		if fixed[key] == nil then
			table.insert(untouched, key)
			untouchedSum = untouchedSum + value
		end
	end

	local out = {}
	for key, value in pairs(fixed) do
		out[key] = value * scale
	end
	for _, key in ipairs(untouched) do
		if untouchedSum > 0 then
			out[key] = base[key] / untouchedSum * (100 - fixedSum)
		else
			out[key] = 0
		end
	end
	return out
end

-- Вес предмета внутри пула редкости (дешёвые выпадают чаще)
function Formulas.itemWeight(item, itemWeights)
	if itemWeights then
		local custom = tonumber(itemWeights[item.id])
		if custom ~= nil and custom >= 0 then
			return custom
		end
	end
	local penalty = RARITY_PENALTY[item.r] or 0.5
	return math.max(0.05, (1 / math.sqrt(math.max(8, item.p))) * penalty * 100)
end

-- Выбор предмета из пула по f1
function Formulas.pickFromPool(pool, f1, itemWeights)
	if not pool or #pool == 0 then
		return Items.list[1]
	end
	local weights = {}
	local total = 0
	for index, item in ipairs(pool) do
		local weight = Formulas.itemWeight(item, itemWeights)
		weights[index] = weight
		total = total + weight
	end
	if total <= 0 then
		return pool[1]
	end
	local roll = f1 * total
	for index, item in ipairs(pool) do
		if roll < weights[index] then
			return item
		end
		roll = roll - weights[index]
	end
	return pool[#pool]
end

-- Полный выбор предмета: редкость по f0, предмет внутри редкости по f1
function Formulas.pickItem(case, f0, f1, override)
	local weights = Formulas.effectiveWeights(case, override)
	local keys = orderedRarityKeys(weights)
	if #keys == 0 then
		return Items.list[1]
	end

	local total = 0
	for _, key in ipairs(keys) do
		total = total + weights[key]
	end
	if total <= 0 then
		return Items.list[1]
	end

	local roll = f0 * total
	local chosen = keys[#keys]
	for _, key in ipairs(keys) do
		if roll < weights[key] then
			chosen = key
			break
		end
		roll = roll - weights[key]
	end

	local pool = {}
	for _, item in ipairs(Formulas.casePool(case, override)) do
		if item.r == chosen then
			table.insert(pool, item)
		end
	end
	if #pool == 0 then
		pool = Items.ofRarity(chosen)
	end
	return Formulas.pickFromPool(pool, f1, override and override.items)
end

-- Ожидаемая стоимость дропа (RTP)
function Formulas.caseRtp(case, override)
	local weights = Formulas.effectiveWeights(case, override)
	local total = 0
	for _, value in pairs(weights) do
		total = total + value
	end
	if total <= 0 then
		return 0
	end
	local pool = Formulas.casePool(case, override)
	local expected = 0
	for rarity, weight in pairs(weights) do
		local inPool = {}
		for _, item in ipairs(pool) do
			if item.r == rarity then
				table.insert(inPool, item)
			end
		end
		if #inPool == 0 then
			inPool = Items.ofRarity(rarity)
		end
		local sum = 0
		for _, item in ipairs(inPool) do
			sum = sum + item.p
		end
		local average = (#inPool > 0) and (sum / #inPool) or 0
		expected = expected + (weight / total) * average
	end
	return expected
end

--------------------------------------------------------------------------------
-- Апгрейд
--------------------------------------------------------------------------------

function Formulas.upgradeChance(sourceValue, targetValue)
	if not targetValue or targetValue <= 0 then
		return 0
	end
	return clamp(sourceValue / targetValue * 0.95, Config.Limits.UpgradeMinChance, Config.Limits.UpgradeMaxChance)
end

function Formulas.upgradeEligible(sourceValue, targetValue)
	if sourceValue <= 0 or targetValue <= sourceValue * 1.05 then
		return false
	end
	return sourceValue / targetValue * 0.95 >= Config.Limits.UpgradeMinChance
end

-- Ближайшая цель под нужный шанс в процентах
function Formulas.nearestUpgradeTarget(sourceValue, wantPercent)
	local best = nil
	local bestDistance = math.huge
	for _, item in ipairs(Items.list) do
		if Formulas.upgradeEligible(sourceValue, item.p) then
			local distance = math.abs(Formulas.upgradeChance(sourceValue, item.p) * 100 - wantPercent)
			if distance < bestDistance then
				bestDistance = distance
				best = item
			end
		end
	end
	return best
end

--------------------------------------------------------------------------------
-- Минёр
--------------------------------------------------------------------------------

function Formulas.mineMultiplier(mines, opened, cells)
	cells = cells or Config.Limits.MinerCells
	local multiplier = 0.96
	for index = 0, opened - 1 do
		multiplier = multiplier * ((cells - index) / (cells - mines - index))
	end
	return multiplier
end

-- Позиции мин: перемешивание Фишера-Йетса, rolls = 24 числа
function Formulas.mineBombs(mines, rolls, cells)
	cells = cells or Config.Limits.MinerCells
	local order = {}
	for index = 1, cells do
		order[index] = index - 1
	end
	for k = cells, 2, -1 do
		local roll = rolls[k - 1] or 0
		local j = math.floor(roll * k) + 1
		order[k], order[j] = order[j], order[k]
	end
	local bombs = {}
	for index = 1, cells do
		bombs[index] = false
	end
	local count = math.min(mines, cells)
	for index = 1, count do
		bombs[order[index] + 1] = true
	end
	return bombs
end

--------------------------------------------------------------------------------
-- Опыт и уровни
--------------------------------------------------------------------------------

function Formulas.levelFromXp(xp)
	if xp <= 0 then
		return 1
	end
	return math.floor(math.sqrt(xp / 40)) + 1
end

function Formulas.levelBounds(xp)
	local level = Formulas.levelFromXp(xp)
	local startXp = 40 * (level - 1) ^ 2
	local nextXp = 40 * level ^ 2
	local progress = 0
	if nextXp > startXp then
		progress = clamp((xp - startXp) / (nextXp - startXp), 0, 1)
	end
	return {
		level = level,
		startXp = startXp,
		nextXp = nextXp,
		progress = progress,
		toNext = math.max(0, nextXp - xp),
	}
end

function Formulas.levelUpReward(fromLevel, toLevel)
	local reward = 0
	for level = fromLevel + 1, toLevel do
		reward = reward + 25 * level
	end
	return reward
end

--------------------------------------------------------------------------------
-- Контракты и карточки
--------------------------------------------------------------------------------

function Formulas.contractFactor(f0)
	return 0.45 + f0
end

function Formulas.nearestPriceItem(target)
	local best = Items.list[1]
	local bestDistance = math.huge
	for _, item in ipairs(Items.list) do
		local distance = math.abs(item.p - target)
		if distance < bestDistance then
			bestDistance = distance
			best = item
		end
	end
	return best
end

-- 5 предметов для карточек: значения 5,5,10,30,50 выбираются без повторов
function Formulas.cardItems(floats)
	local pool = {}
	for index, value in ipairs(Config.CardValues) do
		pool[index] = value
	end
	local out = {}
	for index = 1, 5 do
		local roll = floats[index] or 0
		local slot = math.min(#pool, math.floor(roll * #pool) + 1)
		local value = table.remove(pool, slot) or 5
		table.insert(out, Formulas.nearestPriceItem(value))
	end
	return out
end

--------------------------------------------------------------------------------
-- Колесо
--------------------------------------------------------------------------------

function Formulas.wheelSpin(f0, f1)
	local segments = Config.WheelSegments
	local count = #segments
	local index = math.min(count, math.floor(f0 * count) + 1)
	local multiplier = segments[index]
	-- лёгкий сдвиг стрелки, как в оригинале (для визуала)
	local center = (index - 0.5) * (360 / count) + ((f1 or 0.5) - 0.5) * 10
	return {
		index = index,
		multiplier = multiplier,
		centerDeg = center,
	}
end

return Formulas
