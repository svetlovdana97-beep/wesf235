--!nonstrict
-- 40 авторских предметов FortBattle (скины и кирки). Перенос из исходного ITEMS.
-- id идут строго 0..39 (проверяется при загрузке).
-- t = "skin" | "pick", r = редкость (c/r/e/l/m), p = цена в FC.

local Items = {}

Items.list = {
	{ id = 0, n = "Ржавый Бегун", t = "skin", r = "c", p = 10 },
	{ id = 1, n = "Старый Ледоруб", t = "pick", r = "c", p = 12 },
	{ id = 2, n = "Серый Скаут", t = "skin", r = "c", p = 20 },
	{ id = 3, n = "Жестяной Молот", t = "pick", r = "c", p = 28 },
	{ id = 4, n = "Кибер-Волк", t = "skin", r = "r", p = 70 },
	{ id = 5, n = "Лазурный Клинок", t = "pick", r = "r", p = 85 },
	{ id = 6, n = "Синий Рыцарь", t = "skin", r = "r", p = 130 },
	{ id = 7, n = "Грозовой Топор", t = "pick", r = "r", p = 160 },
	{ id = 8, n = "Маска Тумана", t = "skin", r = "e", p = 320 },
	{ id = 9, n = "Костяная Цепь", t = "pick", r = "e", p = 380 },
	{ id = 10, n = "Лунная Охотница", t = "skin", r = "e", p = 520 },
	{ id = 11, n = "Кристальный Бур", t = "pick", r = "e", p = 600 },
	{ id = 12, n = "Страж Бездны", t = "skin", r = "l", p = 1400 },
	{ id = 13, n = "Ночная Коса", t = "pick", r = "l", p = 1700 },
	{ id = 14, n = "Тыквенный Король", t = "skin", r = "l", p = 2400 },
	{ id = 15, n = "Пламя Дракона", t = "pick", r = "l", p = 3000 },
	{ id = 16, n = "Лунный Жнец", t = "skin", r = "m", p = 7500 },
	{ id = 17, n = "Неон-Самурай", t = "skin", r = "m", p = 12500 },
	{ id = 18, n = "Золотой Бур", t = "pick", r = "m", p = 19000 },
	{ id = 19, n = "Дымный Следопыт", t = "skin", r = "c", p = 15 },
	{ id = 20, n = "Ржавая Кирка", t = "pick", r = "c", p = 18 },
	{ id = 21, n = "Лесной Дозор", t = "skin", r = "c", p = 25 },
	{ id = 22, n = "Костяной Молоток", t = "pick", r = "c", p = 35 },
	{ id = 23, n = "Сталь и Гром", t = "skin", r = "r", p = 75 },
	{ id = 24, n = "Ледяной Клык", t = "pick", r = "r", p = 95 },
	{ id = 25, n = "Багровый Лис", t = "skin", r = "r", p = 110 },
	{ id = 26, n = "Шипастый Бур", t = "pick", r = "r", p = 140 },
	{ id = 27, n = "Отражение", t = "skin", r = "r", p = 180 },
	{ id = 28, n = "Звёздный Странник", t = "skin", r = "e", p = 340 },
	{ id = 29, n = "Теневой Серп", t = "pick", r = "e", p = 410 },
	{ id = 30, n = "Хрустальный Страж", t = "skin", r = "e", p = 480 },
	{ id = 31, n = "Грозовой Бур", t = "pick", r = "e", p = 560 },
	{ id = 32, n = "Алая Вдова", t = "skin", r = "e", p = 640 },
	{ id = 33, n = "Король Пепла", t = "skin", r = "l", p = 1600 },
	{ id = 34, n = "Лунный Посох", t = "pick", r = "l", p = 1850 },
	{ id = 35, n = "Повелитель Бури", t = "skin", r = "l", p = 2700 },
	{ id = 36, n = "Радужная Коса", t = "pick", r = "l", p = 3300 },
	{ id = 37, n = "Хрон", t = "skin", r = "m", p = 9000 },
	{ id = 38, n = "Сфера Вечности", t = "pick", r = "m", p = 15000 },
	{ id = 39, n = "Алмазная Кирка", t = "pick", r = "m", p = 24000 },
}

Items.byId = {}
Items.byRarity = { c = {}, r = {}, e = {}, l = {}, m = {} }

for index, item in ipairs(Items.list) do
	if item.id ~= index - 1 then
		error(string.format("Items: id %s должен быть %d", tostring(item.id), index - 1))
	end
	Items.byId[item.id] = item
	local bucket = Items.byRarity[item.r]
	if bucket then
		table.insert(bucket, item)
	end
end

function Items.get(id)
	return Items.byId[id]
end

function Items.count()
	return #Items.list
end

function Items.price(id)
	local item = Items.byId[id]
	return item and item.p or 0
end

function Items.nameOf(id)
	local item = Items.byId[id]
	return item and item.n or "?"
end

function Items.rarityOf(id)
	local item = Items.byId[id]
	return item and item.r or "c"
end

function Items.ofRarity(rarity)
	return Items.byRarity[rarity] or {}
end

-- Все предметы, отсортированные по цене (для контрактов/апгрейда)
function Items.sortedByPrice()
	local copy = {}
	for _, item in ipairs(Items.list) do
		table.insert(copy, item)
	end
	table.sort(copy, function(a, b)
		return a.p < b.p
	end)
	return copy
end

return Items
