--!nonstrict
-- Проверка формул игры: числа должны совпадать с исходной JS-логикой.

return function(T)
	local Config = T.require("Config")
	local Items = T.require("Items")
	local Cases = T.require("Cases")
	local Formulas = T.require("Formulas")

	T.test("Items: 40 предметов, id 0..39, цены растут по редкости", function()
		T.eq(Items.count(), 40)
		for id = 0, 39 do
			T.ok(Items.get(id) ~= nil, "предмет " .. id)
		end
		T.eq(Items.get(0).p, 10)
		T.eq(Items.get(18).p, 19000)
		T.eq(Items.get(39).p, 24000)
	end)

	T.test("Items: у каждой редкости есть предметы", function()
		for _, rarity in ipairs({ "c", "r", "e", "l", "m" }) do
			T.ok(#Items.ofRarity(rarity) > 0, "редкость " .. rarity)
		end
	end)

	T.test("Cases: 6 кейсов, только legend = только высокие редкости", function()
		T.eq(#Cases.list, 6)
		local legend = Cases.get("legend")
		T.ok(legend.onlyHighRarity, "legend.onlyHighRarity")
		for _, item in ipairs(Formulas.casePool(legend)) do
			T.ok(item.r == "e" or item.r == "l" or item.r == "m", "legend пул: " .. item.n)
		end
	end)

	T.test("Formulas.casePool: пул не пустой у всех кейсов", function()
		for _, case in ipairs(Cases.list) do
			local pool = Formulas.casePool(case)
			T.ok(#pool > 0, "пул кейса " .. case.id)
		end
	end)

	T.test("Formulas.effectiveWeights: без оверрайдов = базовые веса", function()
		local weights = Formulas.effectiveWeights(Cases.get("start"))
		T.eq(weights.c, 97)
		T.eq(weights.r, 3)
	end)

	T.test("Formulas.effectiveWeights: оверрайд пересчитывает остальные", function()
		local weights = Formulas.effectiveWeights(Cases.get("start"), { w = { c = 50, r = 50 } })
		T.eq(weights.c, 50)
		T.eq(weights.r, 50)
		T.eq(weights.e, 0)
		T.eq(weights.l, 0)
	end)

	T.test("Formulas.itemWeight: дешёвый предмет вероятнее дорогого в той же редкости", function()
		local cheap = Formulas.itemWeight(Items.get(0)) -- 10 FC
		local pricey = Formulas.itemWeight(Items.get(22)) -- 35 FC
		T.ok(cheap > pricey, "10 FC должен быть вероятнее 35 FC")
	end)

	T.test("Formulas.pickItem: f0 в начале = обычная редкость, в конце = редкая", function()
		local case = Cases.get("start")
		local low = Formulas.pickItem(case, 0.0, 0.5)
		local high = Formulas.pickItem(case, 0.999, 0.5)
		T.eq(low.r, "c")
		T.eq(high.r, "r")
	end)

	T.test("Formulas.pickItem: детерминирован при одинаковых входах", function()
		local case = Cases.get("uv")
		local a = Formulas.pickItem(case, 0.42, 0.77)
		local b = Formulas.pickItem(case, 0.42, 0.77)
		T.eq(a.id, b.id)
	end)

	T.test("Formulas.caseRtp: разумные значения по кейсам", function()
		for _, case in ipairs(Cases.list) do
			local rtp = Formulas.caseRtp(case)
			T.ok(rtp > 0 and rtp < 30000, "rtp кейса " .. case.id .. " = " .. tostring(rtp))
		end
	end)

	T.test("Formulas.upgradeChance: формула и клампы", function()
		T.near(Formulas.upgradeChance(100, 1000), 0.095, 1e-12)
		T.near(Formulas.upgradeChance(1000, 1100), 0.863636363636, 1e-9)
		T.near(Formulas.upgradeChance(1, 1000), 0.01, 1e-12) -- нижний кламп
		T.near(Formulas.upgradeChance(1000, 1001), 0.9, 1e-12) -- верхний кламп
		T.eq(Formulas.upgradeChance(100, 0), 0)
	end)

	T.test("Formulas.upgradeEligible: цель дороже на 5% и шанс >= 1%", function()
		T.ok(Formulas.upgradeEligible(100, 200), "100 -> 200 можно")
		T.ok(not Formulas.upgradeEligible(100, 104), "100 -> 104 нельзя (меньше 5%)")
		T.ok(not Formulas.upgradeEligible(0, 100), "0 -> 100 нельзя")
	end)

	T.test("Formulas.nearestUpgradeTarget: подбирает ближайший шанс", function()
		local target = Formulas.nearestUpgradeTarget(100, 25)
		T.ok(target ~= nil, "цель найдена")
		local chance = Formulas.upgradeChance(100, target.p) * 100
		T.ok(math.abs(chance - 25) < 6, "шанс близок к 25%: " .. tostring(chance))
	end)

	T.test("Formulas.mineMultiplier: совпадает с JS", function()
		T.near(Formulas.mineMultiplier(3, 0), 0.96, 1e-12)
		T.near(Formulas.mineMultiplier(3, 1), 0.96 * 25 / 22, 1e-12)
		T.near(Formulas.mineMultiplier(3, 2), 0.96 * (25 / 22) * (24 / 21), 1e-12)
		T.near(Formulas.mineMultiplier(1, 24), 0.96 * 25, 1e-9) -- все безопасные открыты
	end)

	T.test("Formulas.mineBombs: ровно N мин, без повторов", function()
		local rolls = { 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 }
		local bombs = Formulas.mineBombs(3, rolls)
		local count = 0
		for index = 1, 25 do
			if bombs[index] then
				count = count + 1
			end
		end
		T.eq(count, 3)
	end)

	T.test("Formulas.mineBombs: разные раунды -> разные раскладки", function()
		local rollsA = {}
		local rollsB = {}
		for index = 1, 24 do
			rollsA[index] = 0.1
			rollsB[index] = 0.9
		end
		local bombsA = Formulas.mineBombs(5, rollsA)
		local bombsB = Formulas.mineBombs(5, rollsB)
		local same = true
		for index = 1, 25 do
			if bombsA[index] ~= bombsB[index] then
				same = false
				break
			end
		end
		T.ok(not same, "раскладки должны различаться")
	end)

	T.test("Formulas.levelFromXp / levelBounds", function()
		T.eq(Formulas.levelFromXp(0), 1)
		T.eq(Formulas.levelFromXp(40), 2)
		T.eq(Formulas.levelFromXp(159), 2)
		T.eq(Formulas.levelFromXp(160), 3)
		local bounds = Formulas.levelBounds(100)
		T.eq(bounds.level, 2)
		T.eq(bounds.startXp, 40)
		T.eq(bounds.nextXp, 160)
		T.near(bounds.progress, 0.5, 1e-12)
	end)

	T.test("Formulas.levelUpReward: 25 FC за уровень", function()
		T.eq(Formulas.levelUpReward(1, 2), 50)
		T.eq(Formulas.levelUpReward(1, 3), 50 + 75)
		T.eq(Formulas.levelUpReward(3, 3), 0)
	end)

	T.test("Formulas.contractFactor и nearestPriceItem", function()
		T.near(Formulas.contractFactor(0), 0.45, 1e-12)
		T.near(Formulas.contractFactor(1), 1.45, 1e-12)
		local item = Formulas.nearestPriceItem(11)
		T.ok(item.p == 10 or item.p == 12, "ближайший к 11 FC: " .. item.n)
	end)

	T.test("Formulas.cardItems: значения 5,5,10,30,50 без повторов", function()
		local zeros = { 0, 0, 0, 0, 0 }
		local items = Formulas.cardItems(zeros)
		T.eq(#items, 5)
		T.eq(items[1].id, 0) -- 5 -> ближайший 10 FC
		T.eq(items[2].id, 0) -- вторые 5 -> тоже 10 FC
		T.eq(items[4].id, 3) -- 30 -> 28 FC
		T.eq(items[5].id, 22) -- 50 -> 35 FC (ближе, чем 28 и 70)
	end)

	T.test("Formulas.wheelSpin: 20 секторов, множители из Config", function()
		local first = Formulas.wheelSpin(0, 0.5)
		T.eq(first.index, 1)
		T.eq(first.multiplier, 0)
		local x8 = Formulas.wheelSpin(17.5 / 20, 0.5)
		T.eq(x8.index, 18)
		T.eq(x8.multiplier, 8)
		local last = Formulas.wheelSpin(0.99999, 0.5)
		T.eq(last.index, 20)
		T.eq(last.multiplier, 0.5)
	end)

	T.test("Config.dayKey: формат даты", function()
		local key = Config.dayKey(os.time())
		T.eq(#key, 10)
		T.ok(string.match(key, "^%d%d%d%d%-%d%d%-%d%d$") ~= nil, "формат YYYY-MM-DD")
	end)

	T.test("Formulas.themeScore: хэллоуинские предметы попадают в тему hall", function()
		local pumpking = Items.get(14) -- Тыквенный Король
		T.ok(Formulas.themeScore(pumpking, "hall") > 0, "Тыквенный Король в теме hall")
		local boneChain = Items.get(9) -- Костяная Цепь
		T.ok(Formulas.themeScore(boneChain, "hall") > 0, "Костяная Цепь в теме hall")
	end)
end
