--!nonstrict
-- Баттлы кейсов с ботом (PvE-дуэль). В каждом раунде игрок и бот открывают по кейсу,
-- сравниваются суммы цен: больше — победа и в инвентарь уходят все предметы (свои + чужие),
-- ничья — остаются только свои, поражение — свои уходят боту (в инвентарь не попадают).
-- Математика выбора предмета — в shared Formulas, броски — только ctx.rolls (provably fair).

local Battle = {}

-- Порог «громкого» дропа: после него просим Router сразу разослать ленту (ARCHITECTURE §6)
local LOUD_DROP_PRICE = 1000

-- Безопасное приведение к целому (защита от NaN/бесконечности/строк)
local function toInt(value)
	local number = tonumber(value)
	if not number or number ~= number then
		return nil
	end
	if number == math.huge or number == -math.huge then
		return nil
	end
	return math.floor(number)
end

-- Инкремент статистики: только неотрицательные целые
local function bump(stats, key, amount)
	if type(stats) ~= "table" then
		return
	end
	local current = toInt(stats[key]) or 0
	stats[key] = math.max(0, current + (toInt(amount) or 0))
end

local function priceOf(item)
	return toInt(item and item.p) or 0
end

function Battle.start(ctx, player, data, profile)
	data = data or {}

	-- Кейс: существует, активен, не бесплатный (free идёт только через Cases)
	local caseId = tostring(data.caseId or "")
	local caseDef = ctx.Cases.get(caseId)
	if not caseDef or caseDef.free or not ctx.Cases.isActive(caseDef) then
		ctx.fail("invalidCase", "Этот кейс недоступен для баттла")
	end
	local price = toInt(caseDef.p) or 0
	if price <= 0 then
		ctx.fail("invalidCase", "Этот кейс недоступен для баттла")
	end

	-- 1..3 раундов
	local maxRounds = toInt(ctx.Config.Limits.BattleRoundsMax) or 3
	local rounds = toInt(data.rounds) or 1
	if rounds < 1 then
		rounds = 1
	elseif rounds > maxRounds then
		rounds = maxRounds
	end

	local cost = price * rounds
	if not ctx.Economy.spend(profile, cost) then
		ctx.fail("noBalance", "Не хватает FC")
	end

	-- Оверрайды шансов (админка) читаем один раз на всю дуэль
	local override = nil
	if ctx.getOverride then
		override = ctx.getOverride(caseId)
	end

	local mineIds = {}
	local theirsIds = {}
	local mineSum = 0
	local theirsSum = 0

	for _ = 1, rounds do
		-- Один хеш на раунд: (f1,f2) игроку, (f3,f4) боту
		local floats = ctx.rolls(profile, 4)
		local mine = ctx.Formulas.pickItem(caseDef, floats[1], floats[2], override)
		local theirs = ctx.Formulas.pickItem(caseDef, floats[3], floats[4], override)

		table.insert(mineIds, mine.id)
		table.insert(theirsIds, theirs.id)
		mineSum = mineSum + priceOf(mine)
		theirsSum = theirsSum + priceOf(theirs)
	end

	local win = 0
	if mineSum > theirsSum then
		win = 1
	elseif mineSum < theirsSum then
		win = -1
	end

	-- Что реально уходит в инвентарь
	local received = {}
	if win == 1 then
		for _, itemId in ipairs(mineIds) do
			table.insert(received, itemId)
		end
		for _, itemId in ipairs(theirsIds) do
			table.insert(received, itemId)
		end
	elseif win == 0 then
		for _, itemId in ipairs(mineIds) do
			table.insert(received, itemId)
		end
	end

	local receivedValue = 0
	local loud = false
	for _, itemId in ipairs(received) do
		ctx.Economy.addItem(profile, itemId)
		if ctx.Drops and ctx.Drops.push then
			ctx.Drops.push(player, itemId)
		end
		local priceValue = toInt(ctx.Items.price(itemId)) or 0
		receivedValue = receivedValue + priceValue
		if priceValue >= LOUD_DROP_PRICE then
			loud = true
		end
	end

	-- Статистика, квесты, опыт, история
	profile.stats = profile.stats or {}
	bump(profile.stats, "battles", 1)
	bump(profile.stats, "opened", rounds)
	bump(profile.stats, "spent", cost)
	if win == 1 then
		bump(profile.stats, "battlesW", 1)
	end

	if ctx.Meta and ctx.Meta.progressQuest then
		ctx.Meta.progressQuest(profile, "open", rounds)
	end
	ctx.addXp(profile, cost)

	local resultText = "ничья"
	if win == 1 then
		resultText = "победа"
	elseif win == -1 then
		resultText = "поражение"
	end
	ctx.addHistory(
		profile,
		string.format("Баттл «%s» ×%d: %s", tostring(caseDef.n), rounds, resultText),
		receivedValue - cost
	)

	-- Дорогой дроп — сразу обновляем ленту у всех
	if loud then
		ctx.pushFeed(true)
	end

	return {
		caseId = caseId,
		rounds = rounds,
		cost = cost,
		mine = mineIds,
		theirs = theirsIds,
		mineSum = mineSum,
		theirsSum = theirsSum,
		win = win,
		balance = profile.coins,
	}
end

return Battle
