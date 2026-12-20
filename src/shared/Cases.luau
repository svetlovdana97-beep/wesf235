--!nonstrict
-- Кейсы. w = веса редкостей в процентах (сумма ~100), theme — тема пула предметов.

local Config = require(script.Parent.Config)

local Cases = {}

Cases.list = {
	{
		id = "free",
		n = "Ежедневный",
		p = 0,
		free = true,
		hue = 195,
		theme = "daily",
		w = { c = 98, r = 2, e = 0 },
		desc = "Бесплатно раз в 24 часа",
	},
	{
		id = "start",
		n = "Стартовый 50",
		p = 50,
		hue = 225,
		theme = "start",
		w = { c = 97, r = 3, e = 0, l = 0 },
		desc = "Дешёвый кейс на каждый день",
	},
	{
		id = "dusk",
		n = "Сумерки",
		p = 150,
		hue = 255,
		theme = "dusk",
		w = { c = 85, r = 14, e = 1, l = 0, m = 0 },
		desc = "Тёмные и ночные предметы",
	},
	{
		id = "hall",
		n = "Хэллоуин",
		p = 300,
		hue = 28,
		theme = "hall",
		event = "halloween",
		w = { c = 75, r = 22, e = 3, l = 0, m = 0 },
		desc = "Лимитированный ивент",
	},
	{
		id = "uv",
		n = "Ультрафиолет",
		p = 500,
		hue = 275,
		theme = "uv",
		w = { r = 80, e = 19, l = 1, m = 0 },
		desc = "Неон и яркие легенды",
	},
	{
		id = "legend",
		n = "Легенда",
		p = 1500,
		hue = 300,
		theme = "legend",
		onlyHighRarity = true,
		w = { e = 92, l = 7, m = 1 },
		desc = "Только эпик и выше",
	},
}

Cases.byId = {}
for _, case in ipairs(Cases.list) do
	Cases.byId[case.id] = case
end

function Cases.get(id)
	return Cases.byId[id]
end

function Cases.isActive(case)
	if not case then
		return false
	end
	if case.event == Config.Event.id then
		return Config.Event.enabled
	end
	return true
end

function Cases.active()
	local out = {}
	for _, case in ipairs(Cases.list) do
		if Cases.isActive(case) then
			table.insert(out, case)
		end
	end
	return out
end

function Cases.activePaid()
	local out = {}
	for _, case in ipairs(Cases.list) do
		if Cases.isActive(case) and not case.free then
			table.insert(out, case)
		end
	end
	return out
end

return Cases
