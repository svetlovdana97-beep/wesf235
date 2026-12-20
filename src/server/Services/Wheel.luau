--!nonstrict
-- Колесо: ставка списывается, сектор и множитель берутся из provably-fair броска.
-- Сами сектора и их множители — в shared/Config + shared/Formulas.wheelSpin.

local Wheel = {}

function Wheel.spin(ctx, player, data, profile)
	local betMax = ctx.Config.Limits.BetMax
	local bet = ctx.uint(data and data.bet, 0, betMax)
	if bet < 1 then
		ctx.fail("badRequest", "Ставка должна быть не меньше 1 FC")
	end

	local coins = tonumber(profile.coins) or 0
	if bet > coins then
		ctx.fail("noBalance", "Не хватает FC")
	end

	-- Списываем ставку, потом крутим
	if not ctx.Economy.spend(profile, bet) then
		ctx.fail("noBalance", "Не хватает FC")
	end

	local floats = ctx.rolls(profile, 2)
	local spin = ctx.Formulas.wheelSpin(floats[1], floats[2])
	local multiplier = tonumber(spin.multiplier) or 0
	local payout = math.floor(bet * multiplier)
	if payout > 0 then
		ctx.Economy.addCoins(profile, payout)
	end

	-- Статистика, квесты, опыт, история
	profile.stats = profile.stats or {}
	local stats = profile.stats
	stats.spins = (tonumber(stats.spins) or 0) + 1
	ctx.Meta.progressQuest(profile, "wheel", 1)
	ctx.addXp(profile, bet)
	ctx.addHistory(profile, string.format("Колесо ×%g, ставка %d", multiplier, bet), payout - bet)

	return {
		index = spin.index,
		mult = multiplier,
		bet = bet,
		payout = payout,
		balance = profile.coins or 0,
		-- Дополнительно: центр сектора для анимации клиента
		centerDeg = spin.centerDeg,
	}
end

return Wheel
