--!nonstrict
-- Уведомления: всплывающие тосты снизу-справа и модальные окна.
-- Своя ScreenGui с DisplayOrder 90; инициализируется один раз из init.client.luau.

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local Theme = require(script.Parent.Theme)
local Util = require(script.Parent.Util)

local Notice = {}

local TOAST_WIDTH = 360
local TOAST_HEIGHT = 54
local TOAST_GAP = 8
local TOAST_LIMIT = 5
local TOAST_LIFE = 3

local COLORS = {
	info = Theme.Colors.accent2,
	good = Theme.Colors.good,
	bad = Theme.Colors.bad,
	warn = Theme.Colors.warn,
}

local GLYPHS = {
	info = "i",
	good = "+",
	bad = "x",
	warn = "!",
}

local host = nil
local toastLayer = nil
local toasts = {}
local modal = nil

-------------------------------------------------------------------------------
-- Общие анимации
-------------------------------------------------------------------------------

local function tween(inst, duration, props, style, direction)
	if not inst or not inst.Parent then
		return nil
	end
	local info = TweenInfo.new(duration or 0.2, style or Enum.EasingStyle.Quad, direction or Enum.EasingDirection.Out)
	local created = TweenService:Create(inst, info, props)
	created:Play()
	return created
end

-- Плавно погасить всё, что есть внутри root (не сам root).
local function fadeChildren(root, duration)
	if not root then
		return
	end
	for _, object in ipairs(root:GetDescendants()) do
		if object:IsA("GuiObject") then
			tween(object, duration, { BackgroundTransparency = 1 })
			if object:IsA("TextLabel") or object:IsA("TextButton") or object:IsA("TextBox") then
				tween(object, duration, { TextTransparency = 1 })
			end
		elseif object:IsA("UIStroke") then
			tween(object, duration, { Transparency = 1 })
		end
	end
end

local function fadeAndDestroy(root, duration)
	if not root then
		return
	end
	fadeChildren(root, duration)
	tween(root, duration, { BackgroundTransparency = 1 })
	task.delay((duration or 0.15) + 0.02, function()
		if root then
			root:Destroy()
		end
	end)
end

-------------------------------------------------------------------------------
-- Инициализация
-------------------------------------------------------------------------------

function Notice.init(guiParent)
	if host then
		host:Destroy()
		host = nil
	end
	toasts = {}

	local created = Instance.new("ScreenGui")
	created.Name = "FortBattleNotice"
	created.ResetOnSpawn = false
	created.IgnoreGuiInset = true
	created.DisplayOrder = 90
	created.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	-- Если пришёл готовый ScreenGui, лучше повесить свой в PlayerGui: вложенные
	-- ScreenGui не всегда рисуются. Иначе используем переданный контейнер.
	local playerGui = nil
	local player = Players.LocalPlayer
	if player then
		playerGui = player:FindFirstChildOfClass("PlayerGui")
	end
	if playerGui then
		created.Parent = playerGui
	elseif guiParent then
		created.Parent = guiParent
	end
	host = created

	toastLayer = Util.create("Frame", {
		Name = "Toasts",
		Size = UDim2.fromOffset(TOAST_WIDTH, 520),
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -20, 1, -20),
		BackgroundTransparency = 1,
		ZIndex = 100,
	})
	toastLayer.Parent = host
end

-------------------------------------------------------------------------------
-- Тосты
-------------------------------------------------------------------------------

local function repositionToasts(instant)
	for index, entry in ipairs(toasts) do
		local frame = entry.frame
		if frame and frame.Parent then
			local fromBottom = #toasts - index
			local target = UDim2.new(1, 0, 1, -fromBottom * (TOAST_HEIGHT + TOAST_GAP))
			if instant then
				frame.Position = target
			else
				tween(frame, 0.15, { Position = target })
			end
		end
	end
end

local function hideToast(entry)
	if not entry or entry.dying or not entry.frame then
		return
	end
	entry.dying = true
	local frame = entry.frame
	fadeChildren(frame, 0.18)
	tween(frame, 0.18, { Position = frame.Position + UDim2.fromOffset(70, 0) })
	task.wait(0.2)
	for index, item in ipairs(toasts) do
		if item == entry then
			table.remove(toasts, index)
			break
		end
	end
	if frame then
		frame:Destroy()
	end
	repositionToasts(false)
end

local function createToast(text, kind)
	local color = COLORS[kind] or COLORS.info
	local frame = Util.create("Frame", {
		Name = "Toast",
		Size = UDim2.fromOffset(TOAST_WIDTH, TOAST_HEIGHT),
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, 70, 1, 0),
		BackgroundColor3 = Theme.Colors.surface2,
		BorderSizePixel = 0,
		ZIndex = 101,
	})
	Theme.corner(frame, Theme.Radius.md)
	Theme.stroke(frame, color, 1.5, 0.1)
	Theme.gradient(frame, Theme.Colors.surface2, Theme.mix(Theme.Colors.surface2, color, 0.22), 90)

	-- Иконка-кружок с глифом.
	local icon = Util.create("Frame", {
		Name = "Icon",
		Size = UDim2.fromOffset(34, 34),
		Position = UDim2.fromOffset(10, 10),
		BackgroundColor3 = color,
		BackgroundTransparency = 0.72,
		BorderSizePixel = 0,
	})
	Theme.corner(icon, Theme.Radius.pill)
	Theme.stroke(icon, color, 1.5, 0.1)
	Util.label(icon, {
		Text = GLYPHS[kind] or "i",
		Size = UDim2.fromScale(1, 1),
		Align = "Center",
		TextSize = 16,
		Font = Theme.Font.display,
		TextColor3 = Theme.Colors.text,
	})
	icon.Parent = frame

	Util.label(frame, {
		Name = "Text",
		Text = tostring(text),
		Size = UDim2.new(1, -64, 1, -12),
		Position = UDim2.fromOffset(54, 6),
		TextSize = 13,
		TextColor3 = Theme.Colors.text,
		Wrapped = true,
		VerticalAlign = "Center",
	})

	return frame
end

function Notice.show(text, kind)
	if not host or not toastLayer then
		return
	end
	text = tostring(text or "")
	if text == "" then
		return
	end
	if not COLORS[kind] then
		kind = "info"
	end

	while #toasts >= TOAST_LIMIT do
		local oldest = table.remove(toasts, 1)
		if oldest and oldest.frame then
			oldest.frame:Destroy()
		end
	end

	local frame = createToast(text, kind)
	frame.Parent = toastLayer
	local entry = { frame = frame, kind = kind, dying = false }
	table.insert(toasts, entry)

	-- Остальные сдвигаем сразу, новый тост влетает справа.
	repositionToasts(true)
	local targetPosition = frame.Position
	frame.Position = targetPosition + UDim2.fromOffset(70, 0)
	tween(frame, 0.22, { Position = targetPosition }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)

	task.delay(TOAST_LIFE, function()
		hideToast(entry)
	end)
end

function Notice.error(text)
	Notice.show(text, "bad")
end

function Notice.success(text)
	Notice.show(text, "good")
end

function Notice.warn(text)
	Notice.show(text, "warn")
end

-------------------------------------------------------------------------------
-- Модальные окна
-------------------------------------------------------------------------------

-- opts = {title, text, content, buttons = {{text, variant, onClick}}, onClose, dismissible}
function Notice.modal(opts)
	opts = opts or {}
	if not host then
		return nil
	end
	Notice.closeModal()

	local overlay = Util.create("Frame", {
		Name = "ModalOverlay",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = 400,
	})
	overlay.Parent = host
	tween(overlay, 0.15, { BackgroundTransparency = 0.45 })

	-- Отдельная прозрачная кнопка-затемнение: клик по фону закрывает модалку,
	-- клики по панели и её кнопкам до неё не доходят.
	if opts.dismissible ~= false then
		local dismiss = Util.create("TextButton", {
			Name = "ModalDismiss",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Text = "",
			AutoButtonColor = false,
			ZIndex = 400,
		})
		dismiss.Parent = overlay
		dismiss.MouseButton1Click:Connect(function()
			Notice.closeModal()
		end)
	end

	local panel = Util.create("Frame", {
		Name = "ModalPanel",
		Size = UDim2.fromOffset(460, 0),
		Position = UDim2.fromScale(0.5, 0.5),
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = Theme.Colors.surface,
		BorderSizePixel = 0,
		AutomaticSize = Enum.AutomaticSize.Y,
		ZIndex = 401,
	})
	Theme.corner(panel, Theme.Radius.xl)
	Theme.stroke(panel, Theme.Colors.accent, 1.5, 0.15)
	Theme.padding(panel, 22, 24, 22, 24)
	Theme.gradient(panel, Theme.Colors.surface, Theme.Colors.surface2, 90)
	Util.list(panel, { Padding = 14, Direction = "Vertical" })
	panel.Parent = overlay

	local scale = Instance.new("UIScale")
	scale.Scale = 0.94
	scale.Parent = panel
	tween(scale, 0.16, { Scale = 1 }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)

	local order = 1
	if opts.title then
		Util.label(panel, {
			Name = "Title",
			Text = tostring(opts.title),
			Size = UDim2.new(1, 0, 0, 28),
			TextSize = 21,
			Font = Theme.Font.display,
			TextColor3 = Theme.Colors.text,
			Wrapped = true,
			LayoutOrder = order,
		})
		order = order + 1
	end
	if opts.text then
		Util.label(panel, {
			Name = "Text",
			Text = tostring(opts.text),
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			TextSize = 13,
			TextColor3 = Theme.Colors.textDim,
			Wrapped = true,
			LayoutOrder = order,
		})
		order = order + 1
	end
	if opts.content then
		local content = opts.content
		if typeof(content) == "Instance" then
			content.LayoutOrder = order
			content.Parent = panel
			order = order + 1
		end
	end

	local buttons = opts.buttons
	if type(buttons) == "table" and #buttons > 0 then
		local row = Util.create("Frame", {
			Name = "Buttons",
			Size = UDim2.new(1, 0, 0, 40),
			BackgroundTransparency = 1,
			LayoutOrder = 100,
		})
		Util.list(row, {
			Padding = 10,
			Direction = "Horizontal",
			Align = Enum.HorizontalAlignment.Right,
			VerticalAlign = Enum.VerticalAlignment.Center,
		})
		row.Parent = panel

		for index, config in ipairs(buttons) do
			local variant = config.variant or (index == #buttons and "primary" or "ghost")
			local text = tostring(config.text or "Ок")
			Util.button(row, {
				Text = text,
				Variant = variant,
				Size = UDim2.fromOffset(math.max(108, #text * 9 + 36), 38),
				TextSize = 14,
				LayoutOrder = index,
				OnClick = function()
					if config.onClick then
						local ok, err = pcall(config.onClick)
						if not ok then
							warn("FortBattle: кнопка модалки упала: " .. tostring(err))
						end
					end
					if not config.keepOpen then
						Notice.closeModal()
					end
				end,
			})
		end
	end

	modal = { overlay = overlay, panel = panel, onClose = opts.onClose }

	return panel
end

function Notice.closeModal()
	if not modal then
		return
	end
	local current = modal
	modal = nil
	fadeAndDestroy(current.overlay, 0.15)
	if current.onClose then
		task.spawn(function()
			local ok, err = pcall(current.onClose)
			if not ok then
				warn("FortBattle: onClose модалки упал: " .. tostring(err))
			end
		end)
	end
end

function Notice.confirm(text, onYes, onNo)
	local answered = false
	Notice.modal({
		title = "Подтверждение",
		text = text,
		buttons = {
			{
				text = "Отмена",
				variant = "ghost",
				onClick = function()
					answered = true
					if onNo then
						onNo()
					end
				end,
			},
			{
				text = "Подтвердить",
				variant = "primary",
				onClick = function()
					answered = true
					if onYes then
						onYes()
					end
				end,
			},
		},
		onClose = function()
			if not answered and onNo then
				onNo()
			end
		end,
	})
end

return Notice
