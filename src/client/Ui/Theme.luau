--!nonstrict
-- Тема оформления: цвета, шрифты, отступы. Единственное место, где задаются цвета UI.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("FortBattle")
local Rarity = require(Shared:WaitForChild("Rarity"))

local Theme = {}

local function rgb(r, g, b)
	return Color3.fromRGB(r, g, b)
end

local function hexColor(hex)
	local r, g, b = Rarity.rgb(hex)
	return Color3.fromRGB(r, g, b)
end

Theme.Colors = {
	bg = rgb(8, 6, 26),
	bgDeep = rgb(5, 4, 18),
	bgGlow = rgb(28, 18, 68),
	surface = rgb(18, 14, 44),
	surface2 = rgb(26, 20, 62),
	surface3 = rgb(36, 29, 82),
	line = rgb(54, 44, 110),
	lineSoft = rgb(40, 33, 84),
	text = rgb(244, 242, 255),
	textDim = rgb(196, 190, 226),
	muted = rgb(142, 136, 180),
	accent = rgb(168, 85, 247),
	accent2 = rgb(99, 102, 241),
	accentSoft = rgb(88, 60, 160),
	good = rgb(52, 211, 153),
	bad = rgb(251, 113, 133),
	warn = rgb(255, 181, 71),
	gold = rgb(255, 209, 102),
	halloween = rgb(255, 138, 42),
	halloweenDeep = rgb(120, 46, 10),
}

Theme.RarityOrder = { "c", "r", "e", "l", "m" }
Theme.Rarity = {}
for _, key in ipairs(Theme.RarityOrder) do
	Theme.Rarity[key] = hexColor(Rarity.hexOf(key))
end

Theme.Font = {
	display = Enum.Font.GothamBlack,
	bold = Enum.Font.GothamBold,
	body = Enum.Font.GothamMedium,
	mono = Enum.Font.RobotoMono,
}

Theme.Radius = { xs = 4, sm = 6, md = 10, lg = 14, xl = 20, pill = 999 }
Theme.Pad = { xs = 4, sm = 8, md = 12, lg = 18, xl = 26, xxl = 36 }

-- Размер "полотна" UI: интерфейс рисуется на фиксированном канвасе и масштабируется под экран.
Theme.Canvas = { w = 1180, h = 680 }

function Theme.rarityColor(key)
	return Theme.Rarity[key] or Theme.Colors.muted
end

function Theme.rarityName(key)
	return Rarity.nameOf(key)
end

-- Имитация прозрачности: смешиваем цвет с фоном.
function Theme.fade(color, amount)
	amount = math.clamp(amount or 0.5, 0, 1)
	return Color3.new(
		color.R + (Theme.Colors.bg.R - color.R) * amount,
		color.G + (Theme.Colors.bg.G - color.G) * amount,
		color.B + (Theme.Colors.bg.B - color.B) * amount
	)
end

function Theme.mix(a, b, t)
	t = math.clamp(t or 0.5, 0, 1)
	return Color3.new(a.R + (b.R - a.R) * t, a.G + (b.G - a.G) * t, a.B + (b.B - a.B) * t)
end

function Theme.corner(parent, radius)
	if not parent then
		return nil
	end
	local existing = parent:FindFirstChildOfClass("UICorner")
	if existing then
		existing.CornerRadius = UDim.new(0, radius or Theme.Radius.md)
		return existing
	end
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radius or Theme.Radius.md)
	corner.Parent = parent
	return corner
end

function Theme.stroke(parent, color, thickness, transparency)
	if not parent then
		return nil
	end
	local stroke = parent:FindFirstChildOfClass("UIStroke")
	if not stroke then
		stroke = Instance.new("UIStroke")
		stroke.Parent = parent
	end
	stroke.Color = color or Theme.Colors.line
	stroke.Thickness = thickness or 1
	stroke.Transparency = transparency or 0
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	return stroke
end

function Theme.gradient(parent, from, to, rotation)
	if not parent then
		return nil
	end
	local gradient = parent:FindFirstChildOfClass("UIGradient")
	if not gradient then
		gradient = Instance.new("UIGradient")
		gradient.Parent = parent
	end
	gradient.Color = ColorSequence.new(from or Theme.Colors.accent, to or Theme.Colors.accent2)
	gradient.Rotation = rotation or 90
	return gradient
end

function Theme.padding(parent, top, right, bottom, left)
	local padding = parent:FindFirstChildOfClass("UIPadding")
	if not padding then
		padding = Instance.new("UIPadding")
		padding.Parent = parent
	end
	padding.PaddingTop = UDim.new(0, top or 0)
	padding.PaddingRight = UDim.new(0, right or top or 0)
	padding.PaddingBottom = UDim.new(0, bottom or top or 0)
	padding.PaddingLeft = UDim.new(0, left or right or top or 0)
	return padding
end

return Theme
