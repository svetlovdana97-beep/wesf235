--!nonstrict
-- Фабрики UI-элементов и мелкие утилиты. Экраны собираются из этих функций,
-- чтобы не дублировать настройку UICorner/UIStroke/UIGradient.

local TweenService = game:GetService("TweenService")
local Theme = require(script.Parent.Theme)

local Util = {}

-- Слабый реестр "выключателей" кнопок. Roblox-инстансам нельзя присваивать
-- собственные поля/методы (button.SetEnabled = fn падает в рантайме),
-- поэтому состояние "включена" храним в замыкании + атрибуте Enabled.
local ENABLED_SETTERS = setmetatable({}, { __mode = "k" })

--------------------------------------------------------------------------------
-- Базовое создание
--------------------------------------------------------------------------------

local function applySpecial(inst, key, value)
	if key == "Corner" then
		Theme.corner(inst, value)
		return true
	elseif key == "Stroke" then
		if type(value) == "table" then
			Theme.stroke(inst, value.Color or value[1], value.Thickness or value[2] or 1, value.Transparency or value[3] or 0)
		elseif typeof(value) == "Color3" then
			Theme.stroke(inst, value, 1, 0)
		elseif value == false then
			local existing = inst:FindFirstChildOfClass("UIStroke")
			if existing then
				existing:Destroy()
			end
		end
		return true
	elseif key == "Gradient" then
		if type(value) == "table" then
			Theme.gradient(inst, value.From or value[1], value.To or value[2], value.Rotation or value[3] or 90)
		end
		return true
	elseif key == "Padding" then
		if type(value) == "number" then
			Theme.padding(inst, value)
		elseif type(value) == "table" then
			Theme.padding(inst, value.Top or value[1] or value[4], value.Right or value[2] or value[1], value.Bottom or value[3] or value[4] or value[1], value.Left or value[4] or value[1] or value[2])
		end
		return true
	elseif key == "List" then
		Util.list(inst, value)
		return true
	elseif key == "Grid" then
		Util.grid(inst, value)
		return true
	elseif key == "AspectRatio" then
		local constraint = Instance.new("UIAspectRatioConstraint")
		constraint.AspectRatio = value
		constraint.Parent = inst
		return true
	end
	return false
end

function Util.apply(inst, props)
	if not props then
		return inst
	end
	for key, value in pairs(props) do
		if key ~= "Parent" and key ~= "Children" then
			if not applySpecial(inst, key, value) then
				local ok = pcall(function()
					inst[key] = value
				end)
				if not ok and typeof(value) == "EnumItem" then
					inst[key] = value
				end
			end
		end
	end
	return inst
end

-- Util.create("Frame", {Size = ..., BackgroundColor3 = ...}, {child1, child2})
function Util.create(className, props, children)
	local inst = Instance.new(className)
	Util.apply(inst, props)
	if children then
		for _, child in ipairs(children) do
			if child then
				child.Parent = inst
			end
		end
	end
	return inst
end

function Util.add(parent, ...)
	for _, child in ipairs({ ... }) do
		if child then
			child.Parent = parent
		end
	end
	return parent
end

function Util.clear(inst)
	if not inst then
		return
	end
	for _, child in ipairs(inst:GetChildren()) do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
end

function Util.remove(inst)
	if inst then
		inst:Destroy()
	end
end

--------------------------------------------------------------------------------
-- Лейауты
--------------------------------------------------------------------------------

function Util.list(parent, opts)
	opts = opts or {}
	local layout = parent:FindFirstChildOfClass("UIListLayout")
	if not layout then
		layout = Instance.new("UIListLayout")
		layout.Parent = parent
	end
	layout.Padding = UDim.new(0, opts.Padding or 8)
	layout.FillDirection = (opts.Direction == "Horizontal") and Enum.FillDirection.Horizontal or Enum.FillDirection.Vertical
	layout.SortOrder = opts.SortOrder or Enum.SortOrder.LayoutOrder
	layout.HorizontalAlignment = opts.Align or Enum.HorizontalAlignment.Left
	layout.VerticalAlignment = opts.VerticalAlign or Enum.VerticalAlignment.Top
	return layout
end

function Util.grid(parent, opts)
	opts = opts or {}
	local layout = parent:FindFirstChildOfClass("UIGridLayout")
	if not layout then
		layout = Instance.new("UIGridLayout")
		layout.Parent = parent
	end
	layout.CellSize = opts.CellSize or UDim2.new(0, 132, 0, 176)
	layout.CellPadding = opts.CellPadding or UDim2.new(0, 10, 0, 10)
	layout.FillDirection = opts.Direction or Enum.FillDirection.Horizontal
	layout.FillDirectionMaxCells = opts.MaxCells or 0
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.HorizontalAlignment = opts.Align or Enum.HorizontalAlignment.Left
	return layout
end

-- Универсальный контейнер со списком
function Util.row(parent, props)
	props = props or {}
	local frame = Util.create("Frame", {
		Name = props.Name or "Row",
		Size = props.Size or UDim2.new(1, 0, 0, 0),
		AutomaticSize = props.AutomaticSize or Enum.AutomaticSize.Y,
		BackgroundTransparency = props.BackgroundTransparency or 1,
		BackgroundColor3 = props.BackgroundColor3 or Theme.Colors.surface,
		LayoutOrder = props.LayoutOrder,
		ClipsDescendants = props.ClipsDescendants,
		Position = props.Position,
		AnchorPoint = props.AnchorPoint,
	})
	Util.list(frame, { Padding = props.Gap or Theme.Pad.sm, Direction = "Horizontal", VerticalAlign = Enum.VerticalAlignment.Center, Align = props.Align or Enum.HorizontalAlignment.Left })
	if props.Pad then
		Theme.padding(frame, props.Pad)
	end
	frame.Parent = parent
	return frame
end

function Util.column(parent, props)
	props = props or {}
	local frame = Util.create("Frame", {
		Name = props.Name or "Column",
		Size = props.Size or UDim2.new(1, 0, 1, 0),
		AutomaticSize = props.AutomaticSize or Enum.AutomaticSize.Y,
		BackgroundTransparency = props.BackgroundTransparency or 1,
		BackgroundColor3 = props.BackgroundColor3 or Theme.Colors.surface,
		LayoutOrder = props.LayoutOrder,
		ClipsDescendants = props.ClipsDescendants,
	})
	Util.list(frame, { Padding = props.Gap or Theme.Pad.sm, Direction = "Vertical", Align = props.Align or Enum.HorizontalAlignment.Left })
	if props.Pad then
		Theme.padding(frame, props.Pad)
	end
	frame.Parent = parent
	return frame
end

function Util.scroll(parent, props)
	props = props or {}
	local frame = Util.create("ScrollingFrame", {
		Name = props.Name or "Scroll",
		Size = props.Size or UDim2.new(1, 0, 1, 0),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		CanvasSize = UDim2.new(0, 0, 0, 0),
		AutomaticCanvasSize = props.AutomaticCanvasSize or Enum.AutomaticSize.Y,
		ScrollingDirection = props.Direction or Enum.ScrollingDirection.Y,
		ScrollBarThickness = props.ScrollBarThickness or 4,
		ScrollBarImageColor3 = Theme.Colors.accent2,
		ScrollBarImageTransparency = 0.4,
		ElasticBehavior = Enum.ElasticBehavior.WhenScrollable,
		LayoutOrder = props.LayoutOrder,
		ClipsDescendants = true,
	})
	Util.list(frame, { Padding = props.Padding or Theme.Pad.sm, Direction = "Vertical" })
	if props.Pad then
		Theme.padding(frame, props.Pad)
	end
	frame.Parent = parent
	return frame
end

--------------------------------------------------------------------------------
-- Панели и текст
--------------------------------------------------------------------------------

function Util.panel(parent, props)
	props = props or {}
	local panel = Util.create("Frame", {
		Name = props.Name or "Panel",
		Size = props.Size or UDim2.new(1, 0, 1, 0),
		BackgroundColor3 = props.BackgroundColor3 or Theme.Colors.surface,
		BackgroundTransparency = props.BackgroundTransparency or 0,
		BorderSizePixel = 0,
		LayoutOrder = props.LayoutOrder,
		Position = props.Position,
		AnchorPoint = props.AnchorPoint,
		Visible = props.Visible ~= false,
		ClipsDescendants = props.ClipsDescendants == true,
		AutomaticSize = props.AutomaticSize,
	})
	Theme.corner(panel, props.Corner or Theme.Radius.lg)
	if props.Stroke ~= false then
		Theme.stroke(panel, props.StrokeColor or Theme.Colors.lineSoft, props.StrokeThickness or 1, props.StrokeTransparency or 0.25)
	end
	if props.Gradient then
		Theme.gradient(panel, props.Gradient[1], props.Gradient[2], props.Gradient[3])
	end
	if props.Pad then
		Theme.padding(panel, props.Pad)
	end
	if props.List then
		Util.list(panel, props.List)
	end
	if parent then
		panel.Parent = parent
	end
	return panel
end

-- TextLabel. opts.Align = "Left"|"Center"|"Right", opts.VerticalAlign = "Top"|"Center"|"Bottom"
function Util.label(parent, props)
	props = props or {}
	local align = props.Align
	local xAlign = Enum.TextXAlignment.Left
	if align == "Center" then
		xAlign = Enum.TextXAlignment.Center
	elseif align == "Right" then
		xAlign = Enum.TextXAlignment.Right
	end
	local yAlign = Enum.TextYAlignment.Center
	if props.VerticalAlign == "Top" then
		yAlign = Enum.TextYAlignment.Top
	elseif props.VerticalAlign == "Bottom" then
		yAlign = Enum.TextYAlignment.Bottom
	end

	local label = Util.create("TextLabel", {
		Name = props.Name or "Label",
		Size = props.Size or UDim2.new(1, 0, 0, 20),
		AutomaticSize = props.AutomaticSize,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Text = props.Text or "",
		TextColor3 = props.TextColor3 or Theme.Colors.text,
		TextSize = props.TextSize or 14,
		Font = props.Font or Theme.Font.body,
		TextXAlignment = props.TextXAlignment or xAlign,
		TextYAlignment = props.TextYAlignment or yAlign,
		TextWrapped = props.Wrapped == true,
		TextTruncate = props.Truncate or Enum.TextTruncate.AtEnd,
		RichText = props.RichText == true,
		LayoutOrder = props.LayoutOrder,
		Position = props.Position,
		AnchorPoint = props.AnchorPoint,
		ZIndex = props.ZIndex,
		Visible = props.Visible ~= false,
	})
	if props.Stroke then
		Theme.stroke(label, props.Stroke[1], props.Stroke[2] or 2, props.Stroke[3] or 0)
	end
	if parent then
		label.Parent = parent
	end
	return label
end

function Util.heading(parent, props)
	props = props or {}
	local box = Util.column(parent, { Gap = 4, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = props.LayoutOrder })
	Util.label(box, {
		Text = props.Title or "",
		Font = Theme.Font.display,
		TextSize = props.TitleSize or 24,
		Size = UDim2.new(1, 0, 0, 30),
		TextColor3 = props.TitleColor or Theme.Colors.text,
		LayoutOrder = 1,
	})
	if props.Subtitle then
		Util.label(box, {
			Text = props.Subtitle,
			TextSize = 13,
			TextColor3 = Theme.Colors.muted,
			Wrapped = true,
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			LayoutOrder = 2,
		})
	end
	return box
end

function Util.separator(parent, props)
	props = props or {}
	local line = Util.create("Frame", {
		Name = "Separator",
		Size = props.Size or UDim2.new(1, 0, 0, 1),
		BackgroundColor3 = props.Color or Theme.Colors.lineSoft,
		BackgroundTransparency = props.Transparency or 0.2,
		BorderSizePixel = 0,
		LayoutOrder = props.LayoutOrder,
	})
	line.Parent = parent
	return line
end

function Util.empty(parent, text)
	local box = Util.panel(parent, { BackgroundColor3 = Theme.Colors.surface2, BackgroundTransparency = 0.5, Size = UDim2.new(1, 0, 0, 90) })
	Util.label(box, {
		Text = text or "Пока пусто",
		Size = UDim2.new(1, -20, 1, -20),
		Position = UDim2.fromOffset(10, 10),
		Align = "Center",
		TextColor3 = Theme.Colors.muted,
		Wrapped = true,
	})
	return box
end

--------------------------------------------------------------------------------
-- Кнопки
--------------------------------------------------------------------------------

local VARIANTS = {
	primary = { bg = Theme.Colors.accent, bg2 = Theme.Colors.accent2, text = Color3.fromRGB(255, 255, 255), stroke = nil },
	good = { bg = Theme.Colors.good, bg2 = Theme.Colors.good, text = Theme.Colors.bgDeep },
	danger = { bg = Theme.Colors.bad, bg2 = Theme.Colors.bad, text = Color3.fromRGB(255, 255, 255) },
	ghost = { bg = Theme.Colors.surface2, bg2 = Theme.Colors.surface2, text = Theme.Colors.textDim, stroke = Theme.Colors.line },
	dark = { bg = Theme.Colors.surface3, bg2 = Theme.Colors.surface3, text = Theme.Colors.text, stroke = Theme.Colors.lineSoft },
	gold = { bg = Theme.Colors.gold, bg2 = Theme.Colors.warn, text = Theme.Colors.bgDeep },
}

-- opts: Text, Variant, Size, LayoutOrder, OnClick, Enabled, TextSize, Corner, Font
function Util.button(parent, opts)
	opts = opts or {}
	local variant = VARIANTS[opts.Variant or "primary"] or VARIANTS.primary
	local button = Util.create("TextButton", {
		Name = opts.Name or "Button",
		Size = opts.Size or UDim2.new(0, 170, 0, 42),
		BackgroundColor3 = variant.bg,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = opts.Text or "",
		TextColor3 = variant.text,
		TextSize = opts.TextSize or 15,
		Font = opts.Font or Theme.Font.bold,
		LayoutOrder = opts.LayoutOrder,
		Position = opts.Position,
		AnchorPoint = opts.AnchorPoint,
		Visible = opts.Visible ~= false,
		TextWrapped = opts.Wrapped == true,
	})
	Theme.corner(button, opts.Corner or Theme.Radius.md)
	if variant.bg ~= variant.bg2 then
		Theme.gradient(button, variant.bg, variant.bg2, 90)
	end
	if opts.Variant ~= "primary" and opts.Variant ~= "good" and opts.Variant ~= "danger" and opts.Variant ~= "gold" then
		Theme.stroke(button, variant.stroke or Theme.Colors.line, 1, 0.2)
	end
	if opts.Variant == "ghost" then
		button.TextColor3 = Theme.Colors.textDim
	end

	local enabled = opts.Enabled ~= false
	local function refreshEnabled()
		button.Active = enabled
		button.AutoButtonColor = false
		button.TextTransparency = enabled and 0 or 0.45
		button.BackgroundTransparency = enabled and 0 or 0.55
	end
	refreshEnabled()

	Util.hover(button)
	if opts.OnClick then
		button.MouseButton1Click:Connect(function()
			if enabled then
				opts.OnClick(button)
			end
		end)
		if opts.Variant ~= "primary" then
			button.MouseButton1Down:Connect(function() button.BackgroundTransparency = 0.25 end)
			button.MouseButton1Up:Connect(function() refreshEnabled() end)
		end
	end

	button:SetAttribute("Enabled", enabled)
	ENABLED_SETTERS[button] = function(value)
		enabled = value == true
		button:SetAttribute("Enabled", enabled)
		refreshEnabled()
	end

	if parent then
		button.Parent = parent
	end
	return button
end

-- Включить/выключить кнопку (замена несуществующего button:SetEnabled)
function Util.setEnabled(button, value)
	if not button then
		return
	end
	local setter = ENABLED_SETTERS[button]
	if setter then
		setter(value)
		return
	end
	-- Кнопка создана не через Util.button: только визуально
	local enabled = value ~= false
	button.Active = enabled
	button.AutoButtonColor = false
	if button:IsA("TextButton") then
		button.TextTransparency = enabled and 0 or 0.45
	end
	button.BackgroundTransparency = enabled and 0 or 0.55
end

-- Небольшая кнопка-плашка (чип) для выбора из набора
function Util.chip(parent, opts)
	opts = opts or {}
	local active = opts.Active == true
	local chip = Util.create("TextButton", {
		Name = opts.Name or "Chip",
		Size = opts.Size or UDim2.new(0, 0, 0, 32),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundColor3 = active and Theme.Colors.accent or Theme.Colors.surface2,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = opts.Text or "",
		TextColor3 = active and Color3.fromRGB(255, 255, 255) or Theme.Colors.textDim,
		TextSize = opts.TextSize or 13,
		Font = Theme.Font.bold,
		LayoutOrder = opts.LayoutOrder,
	})
	Theme.corner(chip, Theme.Radius.sm)
	Theme.stroke(chip, active and Theme.Colors.accent or Theme.Colors.line, 1, active and 0.1 or 0.35)
	Theme.padding(chip, 0, 12, 0, 12)
	Util.hover(chip)
	if opts.OnClick then
		chip.MouseButton1Click:Connect(function()
			opts.OnClick(chip)
		end)
	end
	if parent then
		chip.Parent = parent
	end
	return chip
end

function Util.textInput(parent, props)
	props = props or {}
	local box = Util.create("TextBox", {
		Name = props.Name or "Input",
		Size = props.Size or UDim2.new(1, 0, 0, 40),
		BackgroundColor3 = Theme.Colors.surface2,
		BorderSizePixel = 0,
		Text = props.Text or "",
		PlaceholderText = props.Placeholder or "",
		PlaceholderColor3 = Theme.Colors.muted,
		TextColor3 = Theme.Colors.text,
		TextSize = props.TextSize or 15,
		Font = props.Font or Theme.Font.body,
		TextXAlignment = Enum.TextXAlignment.Left,
		ClearTextOnFocus = props.ClearTextOnFocus == true,
		LayoutOrder = props.LayoutOrder,
	})
	Theme.corner(box, Theme.Radius.sm)
	Theme.stroke(box, Theme.Colors.line, 1, 0.2)
	Theme.padding(box, 0, 12, 0, 12)

	if props.Numeric then
		box:GetPropertyChangedSignal("Text"):Connect(function()
			local filtered = box.Text:gsub("[^%d]", "")
			if filtered ~= box.Text then
				box.Text = filtered
			end
		end)
	end
	if props.OnChanged then
		box:GetPropertyChangedSignal("Text"):Connect(function()
			props.OnChanged(box.Text)
		end)
	end
	box.Changed:Connect(function(property)
		if property == "Text" and props.Numeric then
			-- защита от вставки мусора
			if box.Text:match("[^%d]") then
				box.Text = box.Text:gsub("[^%d]", "")
			end
		end
	end)
	if parent then
		box.Parent = parent
	end
	return box
end

--------------------------------------------------------------------------------
-- Мелкие компоненты
--------------------------------------------------------------------------------

function Util.badge(parent, props)
	props = props or {}
	local badge = Util.create("Frame", {
		Name = "Badge",
		Size = UDim2.new(0, 0, 0, 20),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundColor3 = props.Color or Theme.Colors.accent,
		BackgroundTransparency = props.Transparency or 0.15,
		BorderSizePixel = 0,
		LayoutOrder = props.LayoutOrder,
	})
	Theme.corner(badge, Theme.Radius.sm)
	Theme.padding(badge, 0, 8, 0, 8)
	Util.label(badge, {
		Text = props.Text or "",
		Size = UDim2.new(1, 0, 1, 0),
		Align = "Center",
		TextSize = props.TextSize or 11,
		Font = Theme.Font.bold,
		TextColor3 = props.TextColor or Color3.fromRGB(255, 255, 255),
	})
	if parent then
		badge.Parent = parent
	end
	return badge
end

-- Возвращает {Track, Fill, SetProgress(alpha), SetColor(color)}
function Util.progressBar(parent, props)
	props = props or {}
	local track = Util.create("Frame", {
		Name = "Progress",
		Size = props.Size or UDim2.new(1, 0, 0, props.Height or 6),
		BackgroundColor3 = props.TrackColor or Theme.Colors.surface3,
		BorderSizePixel = 0,
		LayoutOrder = props.LayoutOrder,
	})
	Theme.corner(track, Theme.Radius.pill)
	local fill = Util.create("Frame", {
		Name = "Fill",
		Size = UDim2.new(0, 0, 1, 0),
		BackgroundColor3 = props.Color or Theme.Colors.accent,
		BorderSizePixel = 0,
	})
	Theme.corner(fill, Theme.Radius.pill)
	if props.Gradient ~= false then
		Theme.gradient(fill, props.Color or Theme.Colors.accent, props.Color2 or Theme.Colors.accent2, 0)
	end
	fill.Parent = track
	if parent then
		track.Parent = parent
	end
	return {
		Track = track,
		Fill = fill,
		SetProgress = function(alpha)
			alpha = math.clamp(alpha or 0, 0, 1)
			fill.Size = UDim2.new(alpha, 0, 1, 0)
		end,
		SetColor = function(color)
			fill.BackgroundColor3 = color
		end,
	}
end

-- Наведение и нажатие (мышь; на тач просто нажатие)
function Util.hover(button, opts)
	opts = opts or {}
	local baseTransparency = button.BackgroundTransparency
	local hoverColor = opts.HoverColor
	local hoverTransparency = opts.HoverTransparency

	button.MouseEnter:Connect(function()
		if hoverColor then
			button.BackgroundColor3 = hoverColor
		end
		button.BackgroundTransparency = hoverTransparency or math.max(0, baseTransparency - 0.08)
	end)
	button.MouseLeave:Connect(function()
		button.BackgroundTransparency = baseTransparency
	end)
	return button
end

function Util.tween(inst, duration, props, style, direction)
	local info = TweenInfo.new(duration or 0.2, style or Enum.EasingStyle.Quad, direction or Enum.EasingDirection.Out)
	local tween = TweenService:Create(inst, info, props)
	tween:Play()
	return tween
end

function Util.fadeIn(inst, duration)
	inst.Visible = true
	local targets = {}
	for _, descendant in ipairs(inst:GetDescendants()) do
		if descendant:IsA("GuiObject") then
			table.insert(targets, descendant)
		end
	end
	return nil
end

--------------------------------------------------------------------------------
-- Форматирование
--------------------------------------------------------------------------------

function Util.fmt(value)
	local number = math.floor(tonumber(value) or 0)
	local negative = number < 0
	local text = tostring(math.abs(number))
	local grouped = text:reverse():gsub("(%d%d%d)", "%1 "):reverse()
	grouped = grouped:gsub("^%s+", ""):gsub("%s+$", "")
	if negative then
		return "-" .. grouped
	end
	return grouped
end

function Util.money(value)
	return Util.fmt(value) .. " FC"
end

function Util.short(value)
	local number = tonumber(value) or 0
	if number >= 1e9 then
		return string.format("%.1fB", number / 1e9)
	elseif number >= 1e6 then
		return string.format("%.1fM", number / 1e6)
	elseif number >= 1e4 then
		return string.format("%.1fK", number / 1e3)
	end
	return tostring(math.floor(number))
end

return Util
