--!nonstrict
-- Контракты: 3..10 своих предметов сгорают, награда — предмет с ценой,
-- ближайшей к сумме источников, умноженной на коэффициент 0.45..1.45.
-- Коэффициент и подбор награды — в shared/Formulas.

local Contract = {}

-- «Громкий» дроп для ленты (см. ARCHITECTURE §6)
local FEED_MIN_PRICE = 1000

-- uid -> itemId по текущему инвентарю
local function inventoryIndex(profile)
	local index = {}
	for _, entry in ipairs(profile.inventory or {}) do
		if entry and entry.u and entry.id ~= nil then
			index[entry.u] = entry.id
		end
	end
	return index
end

function Contract.sign(ctx, player, data, profile)
	local uids = ctx.uids(data and data.uids)
	local minCount = ctx.Config.Limits.ContractMin
	local maxCount = ctx.Config.Limits.ContractMax
	if #uids < minCount or #uids > maxCount then
		ctx.fail("badRequest", string.format("Выбери от %d до %d предметов", minCount, maxCount))
	end

	-- Проверка владения: каждый uid должен быть в инвентаре
	local owned = inventoryIndex(profile)
	local burned = {}
	for _, uid in ipairs(uids) do
		local itemId = owned[uid]
		if itemId == nil then
			ctx.fail("noItem", "Этих предметов нет в инвентаре")
		end
		burned[#burned + 1] = itemId
	end

	local sourceValue = ctx.Economy.sumValue(profile, uids)
	if not sourceValue or sourceValue <= 0 then
		ctx.fail("noItem", "Этих предметов нет в инвентаре")
	end

	-- Коэффициент 0.45..1.45 и ближайший по цене предмет
	local factor = ctx.Formulas.contractFactor(ctx.roll(profile))
	local targetValue = sourceValue * factor
	local reward = ctx.Formulas.nearestPriceItem(targetValue)
	local rewardPrice = tonumber(reward.p) or 0

	-- Источники сгорают, награда сразу в инвентарь
	ctx.Economy.removeItems(profile, uids)
	ctx.Economy.addItem(profile, reward.id)

	profile.stats = profile.stats or {}
	local stats = profile.stats
	stats.contracts = (tonumber(stats.contracts) or 0) + 1
	ctx.addHistory(
		profile,
		string.format("Контракт: %d предметов → «%s»", #uids, tostring(reward.n)),
		math.floor(rewardPrice - sourceValue)
	)
	ctx.Drops.push(player, reward.id)
	if rewardPrice >= FEED_MIN_PRICE then
		ctx.pushFeed(true)
	end

	return {
		factor = factor,
		targetValue = math.floor(targetValue),
		rewardId = reward.id,
		count = #uids,
		value = rewardPrice,
		burned = burned,
		balance = profile.coins or 0,
	}
end

return Contract
