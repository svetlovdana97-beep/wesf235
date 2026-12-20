--!nonstrict
-- Редкости предметов. Цвета храним строками "#rrggbb", клиент переводит в Color3.

local Rarity = {}

Rarity.order = { "c", "r", "e", "l", "m" }

Rarity.defs = {
	c = { key = "c", name = "Обычный", hex = "#7c86b8" },
	r = { key = "r", name = "Редкий", hex = "#4f8cff" },
	e = { key = "e", name = "Эпический", hex = "#a05cff" },
	l = { key = "l", name = "Легендарный", hex = "#ff4fd8" },
	m = { key = "m", name = "Мифический", hex = "#ffb547" },
}

function Rarity.get(key)
	return Rarity.defs[key]
end

function Rarity.exists(key)
	return Rarity.defs[key] ~= nil
end

function Rarity.nameOf(key)
	local def = Rarity.defs[key]
	return def and def.name or "?"
end

function Rarity.hexOf(key)
	local def = Rarity.defs[key]
	return def and def.hex or "#ffffff"
end

function Rarity.indexOf(key)
	for i, k in ipairs(Rarity.order) do
		if k == key then
			return i
		end
	end
	return 0
end

-- "#rrggbb" -> {r, g, b} в 0..255
function Rarity.rgb(hex)
	hex = (hex or "#ffffff"):gsub("#", "")
	local r = tonumber(hex:sub(1, 2), 16) or 255
	local g = tonumber(hex:sub(3, 4), 16) or 255
	local b = tonumber(hex:sub(5, 6), 16) or 255
	return r, g, b
end

return Rarity
