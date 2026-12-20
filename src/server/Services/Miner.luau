--!nonstrict
-- Минёр 5×5: ставка списывается сразу, мины раскладываются provably-fair бросками
-- (Fisher-Yates по 24 числам). Активная игра живёт в profile.miner и переживает перезаход;
-- позиции мин — серверное поле, клиенту они не уходят. Открыли все безопасные — авто-кассаут.

local Miner = {}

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

local function limits(ctx)
	local source = (ctx.Config and ctx.Config.Limits) or {}
	return {
		cells = toInt(source.MinerCells) or 25,
		minBet = toInt(source.MinerMinBet) or 1,
		maxMines = toInt(source.MinerMaxMines) or 15,
		maxBet = toInt(source.BetMax) or 1e9,
	}
end

-- Сколько клеток открыто (opened — множество cell -> true, как ждёт Router.sanitizeMiner)
local function countOpened(miner)
	local count = 0
	if type(miner) ~= "table" or type(miner.opened) ~= "table" then
		return 0
	end
	for _, value in pairs(miner.opened) do
		if value then
			count = count + 1
		end
	end
	return count
end

-- Открытые клетки по возрастанию — это уходит клиенту
local function openedList(miner, cells)
	local list = {}
	if type(miner) ~= "table" or type(miner.opened) ~= "table" then
		return list
	end
	for cell = 1, cells do
		if miner.opened[cell] then
			table.insert(list, cell)
		end
	end
	return list
end

-- Проверка целостности сессии (битый профиль из старой версии считаем завершённым)
local function validMiner(miner, cells)
	if type(miner) ~= "table" then
		return false
	end
	local bet = toInt(miner.bet)
	local mines = toInt(miner.mines)
	if not bet or bet < 1 then
		return false
	end
	if not mines or mines < 1 or mines >= cells then
		return false
	end
	if type(miner.bombs) ~= "table" or type(miner.opened) ~= "table" then
		return false
	end
	return true
end

function Miner.start(ctx, player, data, profile)
	data = data or {}
	local conf = limits(ctx)

	if profile.miner ~= nil then
		ctx.fail("minerActive", "Сначала заверши текущую игру")
	end

	local bet = toInt(data.bet)
	if not bet or bet < conf.minBet or bet > conf.maxBet then
		ctx.fail("badRequest", "Некорректная ставка")
	end
	local mines = toInt(data.mines)
	if not mines or mines < 1 or mines > conf.maxMines then
		ctx.fail("badRequest", string.format("Число мин: от 1 до %d", conf.maxMines))
	end

	local coins = toInt(profile.coins) or 0
	if bet > coins then
		ctx.fail("noBalance", "Не хватает FC")
	end
	if not ctx.Economy.spend(profile, bet) then
		ctx.fail("noBalance", "Не хватает FC")
	end

	-- 25 клеток -> 24 числа для перемешивания
	local rolls = ctx.rolls(profile, conf.cells - 1)
	local bombs = ctx.Formulas.mineBombs(mines, rolls, conf.cells)

	-- bombs — только на сервере, в снапшот профиля не попадает (Router его не читает)
	profile.miner = {
		bet = bet,
		mines = mines,
		bombs = bombs,
		opened = {},
	}

	return {
		bet = bet,
		mines = mines,
		opened = {},
		safeTotal = conf.cells - mines,
		mult = ctx.Formulas.mineMultiplier(mines, 0, conf.cells),
		balance = profile.coins,
	}
end

function Miner.pick(ctx, player, data, profile)
	data = data or {}
	local conf = limits(ctx)
	local miner = profile.miner

	if not validMiner(miner, conf.cells) then
		profile.miner = nil
		ctx.fail("minerInactive", "Активной игры нет")
	end

	local cell = toInt(data.cell)
	if not cell or cell < 1 or cell > conf.cells then
		ctx.fail("badRequest", "Некорректная клетка")
	end
	if miner.opened[cell] then
		ctx.fail("badRequest", "Эта клетка уже открыта")
	end

	local bet = toInt(miner.bet) or 0
	local mines = toInt(miner.mines) or 0

	-- Мина: ставка сгорает, игра закрывается
	if miner.bombs[cell] then
		local opened = openedList(miner, conf.cells)
		profile.stats = profile.stats or {}
		bump(profile.stats, "mines", 1)
		ctx.addXp(profile, bet)
		ctx.addHistory(
			profile,
			string.format("Минёр: мина на клетке %d, ставка %d FC сгорела", cell, bet),
			-bet
		)
		profile.miner = nil
		return {
			cell = cell,
			hit = true,
			opened = opened,
			mult = 0,
			payout = 0,
			balance = profile.coins,
		}
	end

	-- Безопасная клетка: открываем и считаем новый множитель
	miner.opened[cell] = true
	local openedCount = countOpened(miner)
	local mult = ctx.Formulas.mineMultiplier(mines, openedCount, conf.cells)
	local opened = openedList(miner, conf.cells)
	local safeTotal = conf.cells - mines
	local payout = 0

	-- Все безопасные клетки открыты — автоматический забор
	if openedCount >= safeTotal then
		payout = math.floor(bet * mult)
		if payout ~= payout or payout == math.huge then
			payout = 0
		end
		if payout < 0 then
			payout = 0
		end
		ctx.Economy.addCoins(profile, payout)
		profile.stats = profile.stats or {}
		bump(profile.stats, "mines", 1)
		ctx.addXp(profile, bet)
		ctx.addHistory(
			profile,
			string.format("Минёр: открыты все безопасные клетки, выплата %d FC", payout),
			payout - bet
		)
		profile.miner = nil
	end

	return {
		cell = cell,
		hit = false,
		opened = opened,
		mult = mult,
		payout = payout,
		balance = profile.coins,
	}
end

function Miner.cashout(ctx, player, data, profile)
	local conf = limits(ctx)
	local miner = profile.miner

	if not validMiner(miner, conf.cells) then
		profile.miner = nil
		ctx.fail("minerInactive", "Активной игры нет")
	end

	local openedCount = countOpened(miner)
	if openedCount <= 0 then
		ctx.fail("badRequest", "Сначала открой хотя бы одну клетку")
	end

	local bet = toInt(miner.bet) or 0
	local mines = toInt(miner.mines) or 0
	local mult = ctx.Formulas.mineMultiplier(mines, openedCount, conf.cells)
	local payout = math.floor(bet * mult)
	if payout ~= payout or payout == math.huge then
		payout = 0
	end
	if payout < 0 then
		payout = 0
	end

	local opened = openedList(miner, conf.cells)
	ctx.Economy.addCoins(profile, payout)
	profile.stats = profile.stats or {}
	bump(profile.stats, "mines", 1)
	ctx.addXp(profile, bet)
	ctx.addHistory(
		profile,
		string.format("Минёр: забрал %d FC за %d клеток", payout, openedCount),
		payout - bet
	)
	profile.miner = nil

	return {
		opened = opened,
		mult = mult,
		payout = payout,
		balance = profile.coins,
	}
end

-- Профиль загружен: если осталась активная игра — считаем, что игрок не успел забрать,
-- ставка сгорела, сессию безопасно закрываем (баланс не трогаем).
function Miner.onPlayerReady(ctx, player, profile)
	if not profile or profile.miner == nil then
		return
	end
	local bet = toInt(profile.miner.bet) or 0
	profile.miner = nil
	profile.stats = profile.stats or {}
	bump(profile.stats, "mines", 1)
	ctx.addHistory(
		profile,
		string.format("Минёр: игра прервана при перезаходе, ставка %d FC сгорела", bet),
		-bet
	)
end

return Miner
