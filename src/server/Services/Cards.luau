--!nonstrict
-- Карточки: 5 карточек «рубашкой вверх» со значениями 5/5/10/30/50 FC.
-- Игрок выбирает одну — приз сразу начисляется на баланс (предмет не выдаётся).
-- Раскладку значений считает shared Formulas.cardItems (5 provably-fair чисел).

local Cards = {}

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

local function bump(stats, key, amount)
	if type(stats) ~= "table" then
		return
	end
	local current = toInt(stats[key]) or 0
	stats[key] = math.max(0, current + (toInt(amount) or 0))
end

function Cards.deal(ctx, player, data, profile)
	data = data or {}

	local pick = toInt(data.pick)
	if not pick or pick < 1 or pick > 5 then
		ctx.fail("badRequest", "Выбери карточку от 1 до 5")
	end

	local cost = toInt(ctx.Config.CardPrice) or 0
	if cost <= 0 then
		ctx.fail("internal", "Цена карточки не настроена")
	end

	if not ctx.Economy.spend(profile, cost) then
		ctx.fail("noBalance", "Не хватает FC")
	end

	-- 5 карточек из одного набора чисел
	local floats = ctx.rolls(profile, 5)
	local items = ctx.Formulas.cardItems(floats)

	local pickedItem = items[pick]
	local prize = toInt(pickedItem and pickedItem.p) or 0
	if prize < 0 then
		prize = 0
	end

	ctx.Economy.addCoins(profile, prize)

	profile.stats = profile.stats or {}
	bump(profile.stats, "cards", 1)
	ctx.addXp(profile, cost)
	ctx.addHistory(
		profile,
		string.format("Карточки: приз %d FC (карточка %d)", prize, pick),
		prize - cost
	)

	local itemIds = {}
	for _, item in ipairs(items) do
		table.insert(itemIds, item.id)
	end

	return {
		items = itemIds,
		picked = pick,
		prize = prize,
		balance = profile.coins,
	}
end

return Cards
