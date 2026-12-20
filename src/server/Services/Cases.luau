--!nonstrict
-- Кейсы: открытие 1..10 за раз. Все броски — из provably-fair цепочки игрока,
-- предметы и деньги выдаются только здесь, на сервере.
-- Математика (пул, веса, выбор предмета) — в shared/Formulas, здесь только оркестрация.

local Cases = {}

-- Дроп от этой цены сразу пушит ленту (см. ARCHITECTURE §6)
local FEED_MIN_PRICE = 1000

-- Текст кулдауна бесплатного кейса из остатка миллисекунд
local function cooldownText(msLeft)
	msLeft = tonumber(msLeft) or 0
	if msLeft <= 0 then
		return "Бесплатный кейс скоро будет доступен"
	end
	local minutes = math.floor(msLeft / 60000)
	if minutes < 1 then
		return "Бесплатный кейс будет меньше чем через минуту"
	end
	local hours = math.floor(minutes / 60)
	minutes = minutes - hours * 60
	if hours > 0 then
		return string.format("Бесплатный кейс будет через %d ч %d мин", hours, minutes)
	end
	return string.format("Бесплатный кейс будет через %d мин", minutes)
end

-- Имена дропа для истории
local function joinNames(ctx, itemIds)
	local names = {}
	for _, itemId in ipairs(itemIds) do
		names[#names + 1] = ctx.Items.nameOf(itemId)
	end
	return table.concat(names, ", ")
end

function Cases.open(ctx, player, data, profile)
	local caseId = tostring((data and data.caseId) or "")
	local case = ctx.Cases.get(caseId)
	if not case then
		ctx.fail("invalidCase", "Такого кейса нет")
	end
	if not ctx.Cases.isActive(case) then
		ctx.fail("eventEnded", string.format("Кейс «%s» больше недоступен", tostring(case.n)))
	end

	local isFree = case.free == true

	-- Мультиоткрытие 1..10, бесплатный кейс всегда один
	local count = ctx.uint(data and data.count, 1, ctx.Config.Limits.CaseMaxCount)
	if isFree or count < 1 then
		count = 1
	end

	-- Бесплатный кейс: суточный кулдаун проверяем до любых списаний
	if isFree then
		local ready, msLeft = ctx.Meta.freeCaseReady(profile)
		if not ready then
			ctx.fail("cooldown", cooldownText(msLeft))
		end
	end

	-- Место в инвентаре проверяем заранее, чтобы не списать деньги впустую
	local inventory = profile.inventory or {}
	if #inventory + count > ctx.Config.Limits.InventoryMax then
		ctx.fail("badRequest", "Инвентарь заполнен — продай предметы")
	end

	-- Списание за платный кейс
	local cost = 0
	if not isFree then
		cost = math.floor((tonumber(case.p) or 0) * count)
		if cost > 0 and not ctx.Economy.spend(profile, cost) then
			ctx.fail("noBalance", "Не хватает FC")
		end
	end

	-- Крутим кейсы: по 2 числа на предмет (редкость + предмет внутри редкости)
	local override = ctx.getOverride(case.id)
	local items = {}
	local uids = {}
	local sumPrices = 0
	local bestPrice = 0
	for _ = 1, count do
		local floats = ctx.rolls(profile, 2)
		local item = ctx.Formulas.pickItem(case, floats[1], floats[2], override)
		local price = tonumber(item.p) or 0
		local uid = ctx.Economy.addItem(profile, item.id)
		items[#items + 1] = item.id
		uids[#uids + 1] = uid or 0
		sumPrices = sumPrices + price
		if price > bestPrice then
			bestPrice = price
		end
		ctx.Drops.push(player, item.id)
	end

	-- Статистика, квесты, опыт, история
	profile.stats = profile.stats or {}
	local stats = profile.stats
	stats.opened = (tonumber(stats.opened) or 0) + count
	stats.spent = (tonumber(stats.spent) or 0) + cost
	ctx.Meta.progressQuest(profile, "open", count)
	ctx.addXp(profile, cost)
	ctx.addHistory(profile, string.format("Кейс «%s» ×%d: %s", tostring(case.n), count, joinNames(ctx, items)), sumPrices - cost)
	if isFree then
		ctx.Meta.touchFreeCase(profile)
	end

	-- «Громкий» дроп сразу уходит в ленту
	if bestPrice >= FEED_MIN_PRICE then
		ctx.pushFeed(true)
	end

	return {
		caseId = case.id,
		count = count,
		items = items,
		uids = uids,
		cost = cost,
		balance = profile.coins or 0,
		free = isFree,
	}
end

return Cases
