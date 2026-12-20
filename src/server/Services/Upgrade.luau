--!nonstrict
-- Апгрейд: 1..N своих предметов на более дорогой. Источники сгорают всегда,
-- награда выдаётся при roll < chance. Шанс и правила — в shared/Formulas.

local Upgrade = {}

-- «Громкий» дроп для ленты (см. ARCHITECTURE §6)
local FEED_MIN_PRICE = 1000

-- uid -> itemId по текущему инвентарю (нужно для проверки владения и списка burned)
local function inventoryIndex(profile)
	local index = {}
	for _, entry in ipairs(profile.inventory or {}) do
		if entry and entry.u and entry.id ~= nil then
			index[entry.u] = entry.id
		end
	end
	return index
end

-- «Имя», «Имя» — для текста истории
local function joinQuoted(ctx, itemIds)
	local names = {}
	for _, itemId in ipairs(itemIds) do
		names[#names + 1] = string.format("«%s»", ctx.Items.nameOf(itemId))
	end
	return table.concat(names, ", ")
end

function Upgrade.upgrade(ctx, player, data, profile)
	local uids = ctx.uids(data and data.uids)
	local maxSources = ctx.Config.Limits.UpgradeMaxSources
	if #uids < 1 then
		ctx.fail("badRequest", "Выбери хотя бы один предмет")
	end
	if #uids > maxSources then
		ctx.fail("badRequest", string.format("За один апгрейд не больше %d предметов", maxSources))
	end

	local targetId = ctx.uint(data and data.targetId, -1)
	local target = ctx.Items.get(targetId)
	if not target then
		ctx.fail("badRequest", "Выбери предмет-цель")
	end
	local targetPrice = tonumber(target.p) or 0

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

	local srcValue = ctx.Economy.sumValue(profile, uids)
	if not srcValue or srcValue <= 0 then
		ctx.fail("noItem", "Этих предметов нет в инвентаре")
	end

	if not ctx.Formulas.upgradeEligible(srcValue, targetPrice) then
		ctx.fail("badRequest", "Цель должна быть дороже источника минимум на 5%")
	end

	local chance = ctx.Formulas.upgradeChance(srcValue, targetPrice)
	local roll = ctx.roll(profile)
	local win = roll < chance

	-- Источники сгорают в любом случае
	ctx.Economy.removeItems(profile, uids)

	profile.stats = profile.stats or {}
	local stats = profile.stats
	stats.upT = (tonumber(stats.upT) or 0) + 1
	ctx.Meta.progressQuest(profile, "up", 1)

	local got = nil
	if win then
		got = ctx.Economy.addItem(profile, target.id)
		stats.upW = (tonumber(stats.upW) or 0) + 1
		ctx.Drops.push(player, target.id)
		ctx.addHistory(
			profile,
			string.format("Апгрейд: %s → «%s»", joinQuoted(ctx, burned), tostring(target.n)),
			math.floor(targetPrice - srcValue)
		)
		if targetPrice >= FEED_MIN_PRICE then
			ctx.pushFeed(true)
		end
	else
		ctx.addHistory(
			profile,
			string.format("Апгрейд не удался: %s", joinQuoted(ctx, burned)),
			-math.floor(srcValue)
		)
	end

	return {
		win = win,
		roll = roll,
		chance = chance,
		targetId = target.id,
		got = got,
		burned = burned,
		srcValue = math.floor(srcValue),
		tgtValue = targetPrice,
		balance = profile.coins or 0,
	}
end

return Upgrade
