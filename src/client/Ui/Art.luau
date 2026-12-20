--!nonstrict
-- Процедурный арт FortBattle: предметы, кейсы, валюта, шкала шансов.
-- Ни одного ассета: всё рисуется Frame'ами, UICorner, UIStroke и UIGradient.
-- Публичный API зафиксирован в docs/ARCHITECTURE.md §7 (Ui/Art.luau).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("FortBattle")
local Items = require(Shared:WaitForChild("Items"))
local Cases = require(Shared:WaitForChild("Cases"))
local Formulas = require(Shared:WaitForChild("Formulas"))

local Theme = require(script.Parent.Theme)
local Util = require(script.Parent.Util)

local Art = {}

local PILL = Theme.Radius.pill
local WHITE = Color3.fromRGB(255, 255, 255)
local DARK = Theme.Colors.bgDeep

-------------------------------------------------------------------------------
-- Базовые хелперы рисования
-------------------------------------------------------------------------------

local function newFrame(parent, name, size, position, color, radius, transparency, anchor)
	local frame = Instance.new("Frame")
	frame.Name = name or "Shape"
	frame.Size = size
	frame.Position = position or UDim2.fromScale(0, 0)
	frame.AnchorPoint = anchor or Vector2.new(0, 0)
	frame.BackgroundColor3 = color or Theme.Colors.surface
	frame.BackgroundTransparency = transparency or 0
	frame.BorderSizePixel = 0
	if radius and radius > 0 then
		Theme.corner(frame, radius)
	end
	if parent then
		frame.Parent = parent
	end
	return frame
end

-- Деталь силуэта: размеры и позиция задаются в долях от родителя (0..1).
local function shape(parent, name, w, h, x, y, color, radius, transparency)
	return newFrame(
		parent,
		name,
		UDim2.fromScale(w, h),
		UDim2.fromScale(x, y),
		color,
		radius,
		transparency,
		Vector2.new(0.5, 0.5)
	)
end

local function glow(parent, color, w, h, x, y, transparency)
	return shape(parent, "Glow", w, h, x, y, color, PILL, transparency or 0.9)
end

local function outline(inst, color, thickness, transparency)
	if inst then
		Theme.stroke(inst, color or DARK, thickness or 1.5, transparency or 0.35)
	end
	return inst
end

-------------------------------------------------------------------------------
-- Предметы: палитра и силуэты
-------------------------------------------------------------------------------

local function resolveItem(itemId)
	local item = Items.get(itemId)
	if not item then
		item = Items.list[1]
	end
	return item
end

local function resolveCase(caseId)
	local case = Cases.get(caseId)
	if not case then
		case = Cases.list[1]
	end
	return case
end

local function caseHueColor(case)
	local hue = (tonumber(case.hue) or 270) / 360
	local color = Color3.fromHSV(hue % 1, 0.68, 0.92)
	if case.id == "hall" then
		color = Theme.mix(color, Theme.Colors.halloween, 0.7)
	elseif case.id == "free" then
		color = Theme.mix(color, Theme.Colors.good, 0.25)
	end
	return color
end

-- Палитра предмета: база — цвет редкости, оттенок — от id предмета.
local function palette(item)
	local base = Theme.rarityColor(item.r)
	local drift = (item.id % 7) / 20
	local body = Theme.mix(base, Theme.Colors.surface3, 0.42 + drift * 0.15)
	local dark = Theme.mix(base, DARK, 0.62)
	local light = Theme.mix(base, WHITE, 0.34)
	local accent = Theme.mix(base, Theme.Colors.gold, 0.5)
	local wood = Theme.mix(Theme.Colors.halloweenDeep, base, 0.28 + drift * 0.2)
	return base, body, dark, light, accent, wood
end

local function drawAura(box, base)
	glow(box, base, 0.92, 0.92, 0.5, 0.5, 0.93)
	glow(box, base, 0.62, 0.62, 0.5, 0.5, 0.88)
	-- «пол» под предметом
	shape(box, "Floor", 0.56, 0.07, 0.5, 0.95, Theme.mix(base, DARK, 0.55), PILL, 0.45)
end

-- Скины: 6 вариантов силуэта (item.id % 6)
local function drawSkin(box, item, base, body, dark, light, accent)
	local variant = item.id % 6
	local stage = newFrame(
		box,
		"Stage",
		UDim2.fromScale(0.92, 0.96),
		UDim2.fromScale(0.5, 0.5),
		DARK,
		0,
		1,
		Vector2.new(0.5, 0.5)
	)

	if variant == 0 then
		-- Пехотинец: плечи, торс, пояс, тёмный визор.
		shape(stage, "Cape", 0.48, 0.44, 0.5, 0.58, dark, 10, 0.45)
		shape(stage, "LegL", 0.14, 0.26, 0.42, 0.84, dark, 4)
		shape(stage, "LegR", 0.14, 0.26, 0.58, 0.84, dark, 4)
		shape(stage, "Torso", 0.38, 0.34, 0.5, 0.57, body, 9)
		shape(stage, "ArmL", 0.11, 0.28, 0.29, 0.58, dark, 5)
		shape(stage, "ArmR", 0.11, 0.28, 0.71, 0.58, dark, 5)
		shape(stage, "Belt", 0.38, 0.06, 0.5, 0.68, accent, 2)
		shape(stage, "ShoulderL", 0.14, 0.09, 0.32, 0.43, body, 4)
		shape(stage, "ShoulderR", 0.14, 0.09, 0.68, 0.43, body, 4)
		outline(shape(stage, "Head", 0.30, 0.27, 0.5, 0.25, light, PILL), DARK, 1.5, 0.5)
		shape(stage, "Visor", 0.19, 0.07, 0.5, 0.25, DARK, 2)
	elseif variant == 1 then
		-- Плащ и капюшон.
		shape(stage, "CloakBack", 0.54, 0.52, 0.5, 0.58, dark, 12, 0.15)
		shape(stage, "Cloak", 0.36, 0.44, 0.5, 0.6, body, 9)
		shape(stage, "Hem", 0.52, 0.09, 0.5, 0.85, DARK, 4, 0.2)
		shape(stage, "ArmL", 0.09, 0.22, 0.32, 0.58, dark, 5)
		shape(stage, "ArmR", 0.09, 0.22, 0.68, 0.58, dark, 5)
		shape(stage, "Belt", 0.36, 0.05, 0.5, 0.62, accent, 2)
		shape(stage, "Collar", 0.28, 0.08, 0.5, 0.42, light, 3)
		shape(stage, "Hood", 0.34, 0.34, 0.5, 0.26, body, PILL)
		shape(stage, "Face", 0.2, 0.18, 0.5, 0.28, DARK, PILL)
		shape(stage, "EyeL", 0.05, 0.06, 0.44, 0.27, light, PILL)
		shape(stage, "EyeR", 0.05, 0.06, 0.56, 0.27, light, PILL)
		shape(stage, "Orb", 0.1, 0.1, 0.68, 0.53, accent, PILL, 0.2)
	elseif variant == 2 then
		-- Робот: визор, антенна, энергоядро.
		shape(stage, "Antenna", 0.03, 0.14, 0.5, 0.07, light, 2)
		shape(stage, "AntennaTip", 0.07, 0.07, 0.5, 0.02, accent, PILL)
		shape(stage, "LegL", 0.15, 0.24, 0.42, 0.85, dark, 3)
		shape(stage, "LegR", 0.15, 0.24, 0.58, 0.85, dark, 3)
		shape(stage, "Torso", 0.38, 0.32, 0.5, 0.57, body, 5)
		shape(stage, "Core", 0.13, 0.13, 0.5, 0.56, light, PILL, 0.15)
		shape(stage, "CoreDot", 0.06, 0.06, 0.5, 0.56, accent, PILL)
		shape(stage, "ShoulderL", 0.14, 0.1, 0.29, 0.44, dark, 3)
		shape(stage, "ShoulderR", 0.14, 0.1, 0.71, 0.44, dark, 3)
		shape(stage, "Head", 0.32, 0.28, 0.5, 0.25, body, 5)
		shape(stage, "Visor", 0.24, 0.08, 0.5, 0.25, accent, 2)
		shape(stage, "Jaw", 0.18, 0.05, 0.5, 0.35, dark, 2)
	elseif variant == 3 then
		-- Тыквенный шлем: круглый «шлем», стебель, корона.
		shape(stage, "Robe", 0.44, 0.42, 0.5, 0.62, dark, 12, 0.15)
		shape(stage, "LegL", 0.14, 0.22, 0.43, 0.85, dark, 4)
		shape(stage, "LegR", 0.14, 0.22, 0.57, 0.85, dark, 4)
		shape(stage, "Body", 0.36, 0.3, 0.5, 0.6, body, 9)
		shape(stage, "ArmL", 0.1, 0.24, 0.31, 0.58, dark, 5)
		shape(stage, "ArmR", 0.1, 0.24, 0.69, 0.58, dark, 5)
		shape(stage, "Sash", 0.36, 0.06, 0.5, 0.64, accent, 2)
		shape(stage, "Stem", 0.06, 0.1, 0.5, 0.07, Theme.Colors.good, 2, 0.15)
		shape(stage, "CrownL", 0.07, 0.07, 0.4, 0.06, Theme.Colors.gold, 2)
		shape(stage, "CrownR", 0.07, 0.07, 0.6, 0.06, Theme.Colors.gold, 2)
		outline(shape(stage, "Head", 0.36, 0.34, 0.5, 0.27, light, PILL), DARK, 1.5, 0.45)
		shape(stage, "RidgeL", 0.02, 0.26, 0.41, 0.27, DARK, 2, 0.35)
		shape(stage, "RidgeR", 0.02, 0.26, 0.59, 0.27, DARK, 2, 0.35)
		shape(stage, "EyeL", 0.06, 0.05, 0.43, 0.26, DARK, 2)
		shape(stage, "EyeR", 0.06, 0.05, 0.57, 0.26, DARK, 2)
	elseif variant == 4 then
		-- Ниндзя: маска, пояс, клинок за спиной.
		local blade = shape(stage, "Blade", 0.05, 0.5, 0.71, 0.42, light, 2, 0.1)
		blade.Rotation = 26
		local hilt = shape(stage, "Hilt", 0.11, 0.05, 0.75, 0.63, accent, 2)
		hilt.Rotation = 26
		shape(stage, "LegL", 0.14, 0.25, 0.43, 0.85, dark, 4)
		shape(stage, "LegR", 0.14, 0.25, 0.57, 0.85, dark, 4)
		shape(stage, "Torso", 0.36, 0.34, 0.5, 0.58, body, 8)
		shape(stage, "Sash", 0.38, 0.07, 0.5, 0.68, accent, 2)
		shape(stage, "ArmL", 0.1, 0.26, 0.31, 0.58, dark, 5)
		shape(stage, "ArmR", 0.1, 0.26, 0.69, 0.58, dark, 5)
		local tail = shape(stage, "Tail", 0.09, 0.22, 0.66, 0.36, accent, 3, 0.15)
		tail.Rotation = -18
		shape(stage, "Head", 0.3, 0.26, 0.5, 0.25, dark, PILL)
		shape(stage, "Band", 0.3, 0.09, 0.5, 0.24, body, 2)
		shape(stage, "EyeL", 0.05, 0.04, 0.44, 0.26, light, 2)
		shape(stage, "EyeR", 0.05, 0.04, 0.56, 0.26, light, 2)
	else
		-- Призрак: парящая фигура с ореолом.
		shape(stage, "Halo", 0.42, 0.06, 0.5, 0.13, accent, PILL, 0.35)
		shape(stage, "WispLow", 0.16, 0.14, 0.5, 0.82, body, PILL, 0.55)
		shape(stage, "WispMid", 0.26, 0.16, 0.5, 0.7, body, PILL, 0.35)
		shape(stage, "Body", 0.34, 0.26, 0.5, 0.52, body, PILL, 0.08)
		shape(stage, "ArmL", 0.1, 0.16, 0.29, 0.52, body, PILL, 0.25)
		shape(stage, "ArmR", 0.1, 0.16, 0.71, 0.52, body, PILL, 0.25)
		shape(stage, "Head", 0.32, 0.28, 0.5, 0.28, light, PILL, 0.05)
		shape(stage, "EyeL", 0.06, 0.07, 0.44, 0.27, DARK, PILL)
		shape(stage, "EyeR", 0.06, 0.07, 0.56, 0.27, DARK, PILL)
		shape(stage, "Cheek", 0.16, 0.03, 0.5, 0.34, DARK, PILL, 0.5)
	end

	return stage
end

-- Кирки: 6 вариантов головы, общая рукоять.
local function drawPick(box, item, base, body, dark, light, accent, wood)
	local variant = item.id % 6
	local stage = newFrame(
		box,
		"Stage",
		UDim2.fromScale(0.94, 0.94),
		UDim2.fromScale(0.5, 0.5),
		DARK,
		0,
		1,
		Vector2.new(0.5, 0.5)
	)
	stage.Rotation = 18

	-- Рукоять (общая для всех кирок) + обмотка.
	shape(stage, "Handle", 0.085, 0.64, 0.5, 0.58, wood, 3)
	shape(stage, "Grip", 0.1, 0.07, 0.5, 0.72, dark, 2)
	shape(stage, "GripTop", 0.1, 0.05, 0.5, 0.44, accent, 2, 0.1)

	if variant == 0 then
		-- Пика: длинный обух и остриё.
		shape(stage, "Head", 0.58, 0.09, 0.5, 0.2, light, 2)
		shape(stage, "TipL", 0.1, 0.07, 0.22, 0.2, light, 2)
		shape(stage, "TipR", 0.1, 0.07, 0.78, 0.2, light, 2)
		shape(stage, "Spike", 0.05, 0.13, 0.5, 0.12, light, 2)
		shape(stage, "Collar", 0.16, 0.05, 0.5, 0.3, accent, 2)
	elseif variant == 1 then
		-- Топор: широкое лезвие с кромкой.
		outline(shape(stage, "Blade", 0.3, 0.32, 0.67, 0.24, body, 4), DARK, 1.5, 0.4)
		shape(stage, "Edge", 0.07, 0.32, 0.81, 0.24, light, 3)
		shape(stage, "Notch", 0.1, 0.1, 0.6, 0.36, dark, 2)
		shape(stage, "Collar", 0.14, 0.06, 0.53, 0.22, accent, 2)
	elseif variant == 2 then
		-- Молот: тяжёлый обух и светлая боёвка.
		outline(shape(stage, "Head", 0.42, 0.2, 0.5, 0.21, dark, 4), base, 1.5, 0.2)
		shape(stage, "Face", 0.42, 0.08, 0.5, 0.17, light, 3)
		shape(stage, "BandL", 0.06, 0.22, 0.33, 0.21, accent, 2)
		shape(stage, "BandR", 0.06, 0.22, 0.67, 0.21, accent, 2)
		shape(stage, "Collar", 0.14, 0.06, 0.5, 0.34, accent, 2)
	elseif variant == 3 then
		-- Коса: изогнутое лезвие.
		local blade = shape(stage, "Blade", 0.46, 0.07, 0.68, 0.2, light, 2)
		blade.Rotation = 10
		local blade2 = shape(stage, "BladeTip", 0.2, 0.06, 0.85, 0.26, light, 2)
		blade2.Rotation = 38
		shape(stage, "Collar", 0.1, 0.08, 0.5, 0.26, accent, 2)
		shape(stage, "Band", 0.09, 0.06, 0.5, 0.34, accent, 2)
	elseif variant == 4 then
		-- Бур: ступенчатый бур-конус.
		shape(stage, "Tip", 0.06, 0.12, 0.5, 0.1, light, 2)
		shape(stage, "Seg1", 0.12, 0.1, 0.5, 0.2, body, 2)
		shape(stage, "Seg2", 0.17, 0.1, 0.5, 0.3, body, 2)
		shape(stage, "Seg3", 0.22, 0.08, 0.5, 0.39, accent, 2)
		local spiral = shape(stage, "Spiral", 0.025, 0.2, 0.58, 0.27, accent, 2, 0.2)
		spiral.Rotation = 22
	else
		-- Серп: три сегмента дуги.
		local arc1 = shape(stage, "Arc1", 0.26, 0.09, 0.63, 0.19, light, 2)
		arc1.Rotation = 4
		local arc2 = shape(stage, "Arc2", 0.2, 0.09, 0.75, 0.28, light, 2)
		arc2.Rotation = 42
		local arc3 = shape(stage, "Arc3", 0.13, 0.08, 0.79, 0.38, light, 2)
		arc3.Rotation = 72
		shape(stage, "Collar", 0.12, 0.08, 0.53, 0.24, accent, 2)
	end

	return stage
end

local function drawItem(box, item)
	local base, body, dark, light, accent, wood = palette(item)
	drawAura(box, base)
	if item.t == "pick" then
		drawPick(box, item, base, body, dark, light, accent, wood)
	else
		drawSkin(box, item, base, body, dark, light, accent)
	end
end

-------------------------------------------------------------------------------
-- Публичный API: предметы
-------------------------------------------------------------------------------

-- Только картинка предмета (без рамки/подписей).
function Art.itemArt(itemId, size, parent)
	local item = resolveItem(itemId)
	local box = newFrame(parent, "ItemArt", size or UDim2.fromOffset(96, 96), UDim2.fromScale(0, 0), DARK, 0, 1)
	box.ClipsDescendants = true
	drawItem(box, item)
	return box
end

-- Плитка предмета: тёмная карточка с рамкой редкости, артом, названием и ценой.
function Art.itemTile(itemId, opts)
	opts = opts or {}
	local item = resolveItem(itemId)
	local width = opts.Width or 132
	local height = opts.Height or 176
	local big = opts.Big == true
	local showName = opts.ShowName ~= false
	local showPrice = opts.ShowPrice ~= false
	local rarityColor = Theme.rarityColor(item.r)

	local tile = Util.panel(opts.Parent, {
		Name = opts.Name or "ItemTile",
		Size = UDim2.fromOffset(width, height),
		BackgroundColor3 = Theme.Colors.surface2,
		Corner = Theme.Radius.md,
		StrokeColor = rarityColor,
		StrokeThickness = big and 2 or 1.5,
		StrokeTransparency = 0.15,
		LayoutOrder = opts.LayoutOrder,
	})
	Util.clear(tile) -- на случай повторного использования
	Theme.gradient(tile, Theme.Colors.surface2, Theme.fade(rarityColor, 0.82), 90)

	-- Тонкая полоска редкости сверху.
	local strip = newFrame(
		tile,
		"RarityStrip",
		UDim2.new(1, -16, 0, 3),
		UDim2.fromOffset(8, 7),
		rarityColor,
		PILL,
		0.05
	)
	Theme.gradient(strip, rarityColor, Theme.mix(rarityColor, WHITE, 0.35), 0)

	local textArea = (showName and (big and 26 or 22) or 0) + (showPrice and (big and 24 or 20) or 0)
	local artHeight = math.max(24, height - textArea - 16)
	Art.itemArt(item.id, UDim2.new(1, -14, 0, artHeight), tile).Position = UDim2.fromOffset(7, 13)

	if showName then
		Util.label(tile, {
			Name = "ItemName",
			Text = item.n,
			Size = UDim2.new(1, -16, 0, big and 22 or 18),
			Position = UDim2.new(0, 8, 1, -textArea - 2),
			TextSize = big and 15 or 12,
			Font = big and Theme.Font.bold or Theme.Font.body,
			TextColor3 = Theme.Colors.text,
			Align = "Left",
			Truncate = Enum.TextTruncate.AtEnd,
		})
	end
	if showPrice then
		Util.label(tile, {
			Name = "ItemPrice",
			Text = Util.money(item.p),
			Size = UDim2.new(1, -16, 0, big and 22 or 18),
			Position = UDim2.new(0, 8, 1, -(showPrice and (big and 26 or 22) or 4)),
			TextSize = big and 14 or 11,
			Font = Theme.Font.bold,
			TextColor3 = Theme.Colors.gold,
			Align = "Left",
		})
	end
	return tile
end

-------------------------------------------------------------------------------
-- Кейсы
-------------------------------------------------------------------------------

-- Только сундук/кейс: корпус, крышка, замок, неоновое свечение.
function Art.caseIcon(caseId, pixels)
	pixels = pixels or 96
	local case = resolveCase(caseId)
	local base = caseHueColor(case)
	local dark = Theme.mix(base, DARK, 0.62)
	local mid = Theme.mix(base, Theme.Colors.surface3, 0.42)
	local bright = Theme.mix(base, WHITE, 0.4)
	local gold = Theme.Colors.gold

	local box = newFrame(nil, "CaseIcon", UDim2.fromOffset(pixels, pixels), UDim2.fromScale(0, 0), DARK, 0, 1)
	box.ClipsDescendants = true

	-- Неоновое свечение и «пол».
	glow(box, base, 1.05, 1.05, 0.5, 0.52, 0.88)
	glow(box, base, 0.7, 0.7, 0.5, 0.52, 0.8)
	shape(box, "Floor", 0.66, 0.08, 0.5, 0.93, dark, PILL, 0.4)

	-- Корпус.
	local body = shape(box, "ChestBody", 0.7, 0.44, 0.5, 0.66, mid, math.floor(pixels * 0.08))
	outline(body, bright, 1.5, 0.35)
	-- Крышка.
	local lid = shape(box, "ChestLid", 0.76, 0.24, 0.5, 0.42, base, math.floor(pixels * 0.09))
	Theme.gradient(lid, bright, base, 90)
	outline(lid, bright, 1.5, 0.25)
	-- Верхняя полка крышки.
	shape(box, "LidTop", 0.76, 0.06, 0.5, 0.32, bright, 3, 0.15)
	-- Неоновая линия стыка.
	shape(box, "NeonLine", 0.72, 0.025, 0.5, 0.55, bright, 2)
	-- Замок.
	local lock = shape(box, "Lock", 0.16, 0.18, 0.5, 0.6, gold, math.floor(pixels * 0.04))
	outline(lock, dark, 1.5, 0.15)
	shape(box, "Keyhole", 0.05, 0.07, 0.5, 0.6, DARK, PILL)
	-- Замковые стяжки по бокам.
	shape(box, "StrapL", 0.07, 0.44, 0.3, 0.63, dark, 3, 0.15)
	shape(box, "StrapR", 0.07, 0.44, 0.7, 0.63, dark, 3, 0.15)
	shape(box, "RivetL", 0.045, 0.045, 0.3, 0.52, gold, PILL)
	shape(box, "RivetR", 0.045, 0.045, 0.7, 0.52, gold, PILL)
	-- Уголки-накладки.
	shape(box, "CornerL", 0.08, 0.08, 0.17, 0.78, dark, 2, 0.1)
	shape(box, "CornerR", 0.08, 0.08, 0.83, 0.78, dark, 2, 0.1)

	if case.id == "hall" then
		-- Тыквенный акцент: стебель и «дольки» на крышке.
		shape(box, "Stem", 0.06, 0.12, 0.5, 0.16, Theme.Colors.good, 3, 0.15)
		shape(box, "RidgeL", 0.02, 0.2, 0.38, 0.42, DARK, 2, 0.4)
		shape(box, "RidgeR", 0.02, 0.2, 0.62, 0.42, DARK, 2, 0.4)
	elseif case.id == "free" then
		-- У «бесплатного» — циферблат таймера.
		local dial = shape(box, "Dial", 0.16, 0.16, 0.5, 0.42, Theme.Colors.surface, PILL)
		outline(dial, bright, 1.5, 0.2)
		local hand = shape(box, "Hand", 0.02, 0.08, 0.5, 0.4, bright, 2)
		hand.Rotation = 35
	elseif case.id == "legend" then
		-- Легенда: корона на крышке.
		shape(box, "CrownL", 0.06, 0.09, 0.42, 0.24, gold, 2)
		shape(box, "CrownC", 0.06, 0.12, 0.5, 0.22, gold, 2)
		shape(box, "CrownR", 0.06, 0.09, 0.58, 0.24, gold, 2)
	end

	return box
end

-- Карточка кейса: иконка, имя, цена, шансы, клик.
function Art.caseCard(caseId, opts)
	opts = opts or {}
	local case = resolveCase(caseId)
	local width = opts.Width or 210
	local height = opts.Height or 250
	local base = caseHueColor(case)

	local card = Util.panel(opts.Parent, {
		Name = "CaseCard",
		Size = UDim2.fromOffset(width, height),
		BackgroundColor3 = Theme.Colors.surface2,
		Corner = Theme.Radius.lg,
		StrokeColor = opts.Active and Theme.Colors.accent or base,
		StrokeThickness = opts.Active and 2.5 or 1.5,
		StrokeTransparency = opts.Active and 0 or 0.25,
		LayoutOrder = opts.LayoutOrder,
	})
	Util.clear(card)
	Theme.gradient(card, Theme.Colors.surface2, Theme.mix(Theme.Colors.surface2, base, 0.22), 90)

	-- Верхняя подсветка.
	local topGlow = newFrame(card, "TopGlow", UDim2.new(1, -24, 0, 2), UDim2.fromOffset(12, 6), base, PILL, 0.15)
	Theme.gradient(topGlow, base, Theme.mix(base, WHITE, 0.4), 0)

	local iconSize = math.min(width - 40, 116)
	local icon = Art.caseIcon(case.id, iconSize)
	icon.Parent = card
	icon.AnchorPoint = Vector2.new(0.5, 0)
	icon.Position = UDim2.new(0.5, 0, 0, 14)

	local nameY = 14 + iconSize + 6
	Util.label(card, {
		Name = "CaseName",
		Text = case.n,
		Size = UDim2.new(1, -20, 0, 20),
		Position = UDim2.fromOffset(10, nameY),
		TextSize = 15,
		Font = Theme.Font.bold,
		TextColor3 = Theme.Colors.text,
		Align = "Center",
		Truncate = Enum.TextTruncate.AtEnd,
	})
	Util.label(card, {
		Name = "CaseDesc",
		Text = case.desc or "",
		Size = UDim2.new(1, -24, 0, 26),
		Position = UDim2.fromOffset(12, nameY + 20),
		TextSize = 10,
		TextColor3 = Theme.Colors.muted,
		Align = "Center",
		Wrapped = true,
	})

	local priceY = nameY + 48
	local priceText = case.free and "Бесплатно раз в 24 ч" or Util.money(case.p)
	Util.label(card, {
		Name = "CasePrice",
		Text = priceText,
		Size = UDim2.new(1, -20, 0, 18),
		Position = UDim2.fromOffset(10, priceY),
		TextSize = 12,
		Font = Theme.Font.bold,
		TextColor3 = case.free and Theme.Colors.good or Theme.Colors.gold,
		Align = "Center",
	})

	if opts.ShowOdds ~= false then
		local barY = priceY + 24
		local odds = Art.oddsBar(case.id, width - 32)
		odds.Position = UDim2.fromOffset(16, barY)
		odds.Parent = card
		Util.label(card, {
			Name = "OddsLabel",
			Text = "Шансы",
			Size = UDim2.fromOffset(width - 32, 12),
			Position = UDim2.fromOffset(16, barY + 11),
			TextSize = 9,
			TextColor3 = Theme.Colors.muted,
			Align = "Left",
		})
	end

	if opts.Active then
		local dot = newFrame(card, "ActiveDot", UDim2.fromOffset(8, 8), UDim2.new(1, -14, 0, 14), Theme.Colors.accent, PILL, 0)
		glow(card, Theme.Colors.accent, 0.14, 0.14, 0.9, 0.06, 0.7)
		dot.ZIndex = 3
	end

	-- Клик: прозрачная кнопка поверх карточки.
	if opts.OnClick then
		local hit = Util.create("TextButton", {
			Name = "Hit",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Text = "",
			AutoButtonColor = false,
			ZIndex = 5,
		})
		hit.Parent = card
		hit.MouseButton1Click:Connect(function()
			opts.OnClick(card)
		end)
		hit.MouseEnter:Connect(function()
			Theme.stroke(card, Theme.Colors.accent, 2, 0.05)
		end)
		hit.MouseLeave:Connect(function()
			Theme.stroke(card, opts.Active and Theme.Colors.accent or base, opts.Active and 2.5 or 1.5, opts.Active and 0 or 0.25)
		end)
	end

	return card
end

-------------------------------------------------------------------------------
-- Плашки, валюта, шкала шансов
-------------------------------------------------------------------------------

-- Плашка редкости: возвращается Frame, родителя назначает вызывающий код.
function Art.rarityTag(rarityKey)
	local tag = Util.badge(nil, {
		Text = Theme.rarityName(rarityKey),
		Color = Theme.rarityColor(rarityKey),
		Transparency = 0.35,
		TextSize = 10,
	})
	return tag
end

-- Монета FC: круг с ободком и бликом.
function Art.coin(pixels)
	pixels = pixels or 16
	local box = newFrame(nil, "Coin", UDim2.fromOffset(pixels, pixels), UDim2.fromScale(0, 0), DARK, 0, 1)
	local gold = Theme.Colors.gold
	local rim = shape(box, "Rim", 1, 1, 0.5, 0.5, gold, PILL)
	outline(rim, Theme.mix(gold, DARK, 0.5), 1, 0.2)
	shape(box, "Face", 0.76, 0.76, 0.5, 0.5, Theme.mix(gold, DARK, 0.3), PILL)
	shape(box, "Spark", 0.24, 0.24, 0.38, 0.34, Theme.mix(gold, WHITE, 0.5), PILL, 0.2)
	if pixels >= 18 then
		Util.label(box, {
			Text = "FC",
			Size = UDim2.fromScale(1, 1),
			Align = "Center",
			TextSize = math.max(7, math.floor(pixels * 0.34)),
			Font = Theme.Font.display,
			TextColor3 = Theme.Colors.bgDeep,
		})
	end
	return box
end

-- Кристалл (гранёный ромб).
function Art.gem(pixels)
	pixels = pixels or 18
	local box = newFrame(nil, "Gem", UDim2.fromOffset(pixels, pixels), UDim2.fromScale(0, 0), DARK, 0, 1)
	glow(box, Theme.Colors.accent2, 0.9, 0.9, 0.5, 0.5, 0.75)
	local outer = shape(box, "Outer", 0.56, 0.56, 0.5, 0.5, Theme.Colors.accent2, 3)
	outer.Rotation = 45
	Theme.gradient(outer, Theme.Colors.accent2, Color3.fromRGB(120, 240, 255), 30)
	outline(outer, Theme.mix(Theme.Colors.accent2, WHITE, 0.5), 1.2, 0.15)
	local inner = shape(box, "Inner", 0.3, 0.3, 0.5, 0.5, Theme.mix(Theme.Colors.accent2, WHITE, 0.55), 2, 0.1)
	inner.Rotation = 45
	return box
end

-- Бомба минёра.
function Art.bomb(pixels)
	pixels = pixels or 20
	local box = newFrame(nil, "Bomb", UDim2.fromOffset(pixels, pixels), UDim2.fromScale(0, 0), DARK, 0, 1)
	glow(box, Theme.Colors.bad, 0.92, 0.92, 0.5, 0.56, 0.8)
	local fuse = shape(box, "Fuse", 0.07, 0.2, 0.66, 0.2, Theme.Colors.warn, 2)
	fuse.Rotation = 32
	shape(box, "Spark", 0.16, 0.16, 0.74, 0.1, Theme.Colors.warn, PILL)
	shape(box, "SparkCore", 0.07, 0.07, 0.74, 0.1, WHITE, PILL)
	local body = shape(box, "Body", 0.66, 0.66, 0.46, 0.6, Theme.mix(Theme.Colors.bad, DARK, 0.55), PILL)
	outline(body, Theme.Colors.bad, 1.5, 0.2)
	shape(box, "Shine", 0.18, 0.12, 0.34, 0.44, Theme.mix(Theme.Colors.bad, WHITE, 0.5), PILL, 0.45)
	return box
end

-- Полоска шансов по редкостям кейса (веса — Formulas.effectiveWeights).
function Art.oddsBar(caseId, widthPx)
	widthPx = widthPx or 200
	local case = resolveCase(caseId)
	local weights = Formulas.effectiveWeights(case)

	local bar = newFrame(nil, "OddsBar", UDim2.fromOffset(widthPx, 8), UDim2.fromScale(0, 0), Theme.Colors.surface3, 3, 0)
	bar.ClipsDescendants = true
	Theme.corner(bar, 3)

	local total = 0
	for _, value in pairs(weights) do
		total = total + (tonumber(value) or 0)
	end
	if total <= 0 then
		return bar
	end

	local x = 0
	for _, key in ipairs(Theme.RarityOrder) do
		local weight = tonumber(weights[key]) or 0
		if weight > 0 then
			local segmentWidth = widthPx * weight / total
			local segment = newFrame(
				bar,
				"Odds_" .. key,
				UDim2.fromOffset(math.max(1, segmentWidth), 8),
				UDim2.fromOffset(x, 0),
				Theme.rarityColor(key),
				0,
				0
			)
			segment.BorderSizePixel = 0
			x = x + segmentWidth
		end
	end
	return bar
end

return Art
