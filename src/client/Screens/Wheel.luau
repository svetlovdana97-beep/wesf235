--!nonstrict
--------------------------------------------------------------------------------
-- Экран «Колесо»: 20 секторов, ставка и прокрутка. Выпавший сектор и выплату
-- считает сервер, клиент только крутит визуал через Anim.wheel и показывает итог.
--------------------------------------------------------------------------------

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("FortBattle")
local Config = require(Shared:WaitForChild("Config"))

local Theme = require(script.Parent.Parent.Ui.Theme)
local Util = require(script.Parent.Parent.Ui.Util)
local Notice = require(script.Parent.Parent.Ui.Notice)
local Anim = require(script.Parent.Parent.Anim)
local Store = require(script.Parent.Parent.Store)

local Screen = {
	id = "wheel",
	title = "Колесо",
	order = 4,
	page = nil,
}

local SEGMENTS = Config.WheelSegments
local SEGMENT_COUNT = #SEGMENTS
local SEGMENT_DEG = 360 / SEGMENT_COUNT

-- Живые элементы страницы
local page, balanceLabel, wheelHost, wheelRot
local betInput, betHint, spinButton, resultLabel, resultSub

local bet = 50
local busy = false
local lastState = nil
local suppressBet = false

--------------------------------------------------------------------------------
-- Множители и цвета
--------------------------------------------------------------------------------

local function multText(value)
	return string.format("×%g", value)
end

local function multColor(value)
	if value <= 0 then
		return Theme.Colors.muted
	elseif value < 1 then
		return Theme.Colors.accent2
	elseif value < 2 then
		return Theme.Colors.good
	elseif value < 3 then
		return Theme.Colors.warn
	elseif value < 8 then
		return Theme.Colors.gold
	end
	return Theme.Colors.halloween
end

-- Считаем, сколько раз каждый множитель встречается на колесе
local multOrder = {}
local multCounts = {}
for _, value in ipairs(SEGMENTS) do
	if multCounts[value] == nil then
		multCounts[value] = 0
		table.insert(multOrder, value)
	end
	multCounts[value] = multCounts[value] + 1
end
table.sort(multOrder)

--------------------------------------------------------------------------------
-- Ставка
--------------------------------------------------------------------------------

local function setBet(value, syncInput)
	local number = math.floor(tonumber(value) or 1)
	if number < 1 then
		number = 1
	end
	if number > Config.Limits.BetMax then
		number = Config.Limits.BetMax
	end
	bet = number
	if syncInput and betInput then
		suppressBet = true
		betInput.Text = tostring(number)
		suppressBet = false
	end
end

local function setBusy(value)
	busy = value
	if spinButton then
		Util.setEnabled(spinButton, (not busy) and lastState ~= nil)
		spinButton.Text = busy and "Крутим…" or "Крутить"
	end
end

local function updateControls(state)
	lastState = state
	if balanceLabel then
		balanceLabel.Text = "Баланс: " .. Util.money(state and state.coins or 0)
	end
	if spinButton then
		Util.setEnabled(spinButton, state ~= nil and not busy)
	end
	if betHint then
		local coins = state and tonumber(state.coins) or 0
		if coins and bet > coins then
			betHint.Text = "Ставка больше баланса — уменьши её"
			betHint.TextColor3 = Theme.Colors.warn
		else
			betHint.Text = "Максимальный множитель ×8 — 1 сектор из 20 (5%)"
			betHint.TextColor3 = Theme.Colors.muted
		end
	end
end

--------------------------------------------------------------------------------
-- Результат
--------------------------------------------------------------------------------

local function showResult(result)
	if not result then
		return
	end
	local multiplier = tonumber(result.mult) or 0
	local betUsed = tonumber(result.bet) or bet
	local payout = tonumber(result.payout) or 0
	if multiplier <= 0 then
		resultLabel.Text = "Ставка сгорела"
		resultLabel.TextColor3 = Theme.Colors.bad
		resultSub.Text = "Сектор ×0 · −" .. Util.money(betUsed)
		return
	end
	local net = payout - betUsed
	local sign = (net >= 0) and "+" or "−"
	resultLabel.Text = multText(multiplier) .. " · " .. sign .. Util.money(math.abs(net))
	if net > 0 then
		resultLabel.TextColor3 = Theme.Colors.good
	elseif net < 0 then
		resultLabel.TextColor3 = Theme.Colors.warn
	else
		resultLabel.TextColor3 = Theme.Colors.textDim
	end
	resultSub.Text = "Ставка " .. Util.money(betUsed) .. " · возврат " .. Util.money(payout)
end

--------------------------------------------------------------------------------
-- Крутить
--------------------------------------------------------------------------------

local function spin()
	if busy then
		return
	end
	local state = lastState
	if not state then
		Notice.warn("Профиль ещё загружается")
		return
	end
	if bet < 1 then
		Notice.warn("Минимальная ставка — 1 FC")
		return
	end
	local coins = tonumber(state.coins) or 0
	if bet > coins then
		Notice.warn("Не хватает FC: на балансе " .. Util.money(coins))
		return
	end

	setBusy(true)
	resultLabel.Text = "Крутим…"
	resultLabel.TextColor3 = Theme.Colors.textDim
	resultSub.Text = ""

	local ok, result = Store.request("wheel", { bet = bet })
	if not ok then
		setBusy(false)
		resultLabel.Text = "Сделай ставку и крути"
		resultLabel.TextColor3 = Theme.Colors.textDim
		return
	end

	local animOk, animErr = pcall(function()
		Anim.wheel(wheelRot, (result and result.index) or 1)
	end)
	if not animOk then
		warn("FortBattle: анимация колеса упала: " .. tostring(animErr))
	end

	setBusy(false)
	showResult(result)
end

--------------------------------------------------------------------------------
-- Вёрстка: колесо
--------------------------------------------------------------------------------

local function buildWheel(area)
	wheelHost = Util.create("Frame", {
		Name = "WheelHost",
		Size = UDim2.fromOffset(500, 500),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundTransparency = 1,
	})
	wheelHost.Parent = area

	-- Неоновое свечение вокруг колеса
	local glow = Util.create("Frame", {
		Name = "Glow",
		Size = UDim2.fromOffset(524, 524),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundTransparency = 1,
		ZIndex = 0,
	})
	glow.Parent = wheelHost
	Theme.corner(glow, 999)
	Theme.stroke(glow, Theme.Colors.accent, 12, 0.82)

	-- Тёмный диск с обводкой
	local base = Util.create("Frame", {
		Name = "Base",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Theme.Colors.bgDeep,
		BorderSizePixel = 0,
		ZIndex = 1,
	})
	base.Parent = wheelHost
	Theme.corner(base, 999)
	Theme.stroke(base, Theme.Colors.accent, 3, 0.1)

	-- Именно этот контейнер крутит Anim.wheel
	wheelRot = Util.create("Frame", {
		Name = "WheelRot",
		Size = UDim2.fromScale(1, 1),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundTransparency = 1,
		ZIndex = 2,
	})
	wheelRot.Parent = base

	for index = 1, SEGMENT_COUNT do
		local multiplier = SEGMENTS[index] or 0
		local boundary = (index - 1) * SEGMENT_DEG

		-- Радиальная линия-спица (на границе сектора)
		local spoke = Util.create("Frame", {
			Name = "Spoke" .. tostring(index),
			Size = UDim2.fromOffset(2, 232),
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.fromScale(0.5, 0.5),
			Rotation = boundary,
			BackgroundColor3 = Theme.mix(multColor(multiplier), Theme.Colors.line, 0.45),
			BackgroundTransparency = 0.25,
			BorderSizePixel = 0,
			ZIndex = 2,
		})
		spoke.Parent = wheelRot

		-- Подпись множителя по центру сектора
		local centerAngle = (index - 0.5) * SEGMENT_DEG
		local radians = math.rad(centerAngle)
		Util.label(wheelRot, {
			Text = multText(multiplier),
			Size = UDim2.fromOffset(54, 24),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5 + math.sin(radians) * 0.72, 0.5 - math.cos(radians) * 0.72),
			Align = "Center",
			TextSize = (multiplier >= 3) and 16 or 14,
			Font = Theme.Font.bold,
			TextColor3 = multColor(multiplier),
			ZIndex = 3,
		})

		-- Цветная точка на ободе
		local dot = Util.create("Frame", {
			Name = "Dot" .. tostring(index),
			Size = UDim2.fromOffset(10, 10),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5 + math.sin(radians) * 0.9, 0.5 - math.cos(radians) * 0.9),
			BackgroundColor3 = multColor(multiplier),
			BackgroundTransparency = 0.05,
			BorderSizePixel = 0,
			ZIndex = 3,
		})
		dot.Parent = wheelRot
		Theme.corner(dot, 999)
	end

	local innerRing = Util.create("Frame", {
		Name = "InnerRing",
		Size = UDim2.fromScale(0.6, 0.6),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundTransparency = 1,
		ZIndex = 2,
	})
	innerRing.Parent = wheelRot
	Theme.corner(innerRing, 999)
	Theme.stroke(innerRing, Theme.Colors.lineSoft, 1, 0.55)

	-- Центральный хаб (не вращается)
	local hub = Util.create("Frame", {
		Name = "Hub",
		Size = UDim2.fromOffset(96, 96),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundColor3 = Theme.Colors.accent,
		BorderSizePixel = 0,
		ZIndex = 4,
		Gradient = { Theme.Colors.accent, Theme.Colors.accent2, 90 },
	})
	hub.Parent = wheelHost
	Theme.corner(hub, 999)
	Theme.stroke(hub, Theme.Colors.text, 2, 0.5)
	Util.label(hub, {
		Text = "FC",
		Size = UDim2.fromScale(1, 1),
		Align = "Center",
		TextSize = 22,
		Font = Theme.Font.display,
		ZIndex = 5,
	})

	-- Указатель сверху: плашка + ромб-остриё
	local pointer = Util.create("Frame", {
		Name = "Pointer",
		Size = UDim2.fromOffset(30, 46),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, -12),
		BackgroundTransparency = 1,
		ZIndex = 10,
	})
	pointer.Parent = wheelHost
	local head = Util.create("Frame", {
		Name = "Head",
		Size = UDim2.fromOffset(28, 28),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 0),
		BackgroundColor3 = Theme.Colors.bad,
		BorderSizePixel = 0,
		ZIndex = 10,
	})
	head.Parent = pointer
	Theme.corner(head, 8)
	Theme.stroke(head, Color3.fromRGB(255, 255, 255), 1, 0.4)
	local tip = Util.create("Frame", {
		Name = "Tip",
		Size = UDim2.fromOffset(18, 18),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0, 34),
		Rotation = 45,
		BackgroundColor3 = Theme.Colors.bad,
		BorderSizePixel = 0,
		ZIndex = 10,
	})
	tip.Parent = pointer
	Theme.corner(tip, 3)
end

--------------------------------------------------------------------------------
-- Вёрстка: панель ставки
--------------------------------------------------------------------------------

local function buildPanel(content)
	local panel = Util.panel(content, {
		Name = "Controls",
		Size = UDim2.new(1, -552, 1, 0),
		Position = UDim2.fromOffset(552, 0),
		Pad = 14,
		BackgroundColor3 = Theme.Colors.surface,
		List = { Padding = 8 },
	})

	balanceLabel = Util.label(panel, {
		Text = "Баланс: 0 FC",
		Size = UDim2.new(1, 0, 0, 24),
		TextSize = 15,
		Font = Theme.Font.bold,
		TextColor3 = Theme.Colors.gold,
		LayoutOrder = 1,
	})
	Util.label(panel, {
		Text = "Ставка, FC",
		Size = UDim2.new(1, 0, 0, 16),
		TextSize = 11,
		TextColor3 = Theme.Colors.muted,
		LayoutOrder = 2,
	})

	betInput = Util.textInput(panel, {
		Numeric = true,
		Text = tostring(bet),
		Size = UDim2.new(1, 0, 0, 40),
		TextSize = 15,
		LayoutOrder = 3,
		OnChanged = function(text)
			if suppressBet then
				return
			end
			local parsed = tonumber(text)
			if not parsed then
				return
			end
			bet = math.clamp(math.floor(parsed), 1, Config.Limits.BetMax)
		end,
	})

	local quickRow = Util.row(panel, { Gap = 6, LayoutOrder = 4 })
	for index, value in ipairs({ 10, 50, 100, 500 }) do
		Util.chip(quickRow, {
			Text = tostring(value),
			LayoutOrder = index,
			OnClick = function()
				setBet(value, true)
			end,
		})
	end

	local mathRow = Util.row(panel, { Gap = 6, LayoutOrder = 5 })
	Util.chip(mathRow, {
		Text = "½",
		LayoutOrder = 1,
		OnClick = function()
			setBet(math.max(1, math.floor(bet / 2)), true)
		end,
	})
	Util.chip(mathRow, {
		Text = "×2",
		LayoutOrder = 2,
		OnClick = function()
			setBet(math.min(Config.Limits.BetMax, bet * 2), true)
		end,
	})
	Util.chip(mathRow, {
		Text = "Макс",
		LayoutOrder = 3,
		OnClick = function()
			setBet(math.max(1, Store.coins()), true)
		end,
	})

	spinButton = Util.button(panel, {
		Text = "Крутить",
		Variant = "primary",
		Size = UDim2.new(1, 0, 0, 52),
		TextSize = 18,
		Font = Theme.Font.display,
		LayoutOrder = 6,
		OnClick = function()
			spin()
		end,
	})

	resultLabel = Util.label(panel, {
		Text = "Сделай ставку и крути",
		Size = UDim2.new(1, 0, 0, 28),
		Align = "Center",
		TextSize = 19,
		Font = Theme.Font.display,
		TextColor3 = Theme.Colors.textDim,
		LayoutOrder = 7,
	})
	resultSub = Util.label(panel, {
		Text = "",
		Size = UDim2.new(1, 0, 0, 16),
		Align = "Center",
		TextSize = 11,
		TextColor3 = Theme.Colors.muted,
		LayoutOrder = 8,
	})

	Util.separator(panel, { LayoutOrder = 9 })
	Util.label(panel, {
		Text = "Секторы и шансы",
		Size = UDim2.new(1, 0, 0, 16),
		TextSize = 11,
		TextColor3 = Theme.Colors.muted,
		LayoutOrder = 10,
	})

	local rows = math.ceil(#multOrder / 2)
	local gridHost = Util.create("Frame", {
		Name = "Segments",
		Size = UDim2.new(1, 0, 0, rows * 26 + (rows - 1) * 6),
		BackgroundTransparency = 1,
		LayoutOrder = 11,
	})
	gridHost.Parent = panel
	Util.grid(gridHost, {
		CellSize = UDim2.new(0.5, -4, 0, 26),
		CellPadding = UDim2.fromOffset(0, 6),
	})
	for index, multiplier in ipairs(multOrder) do
		local count = multCounts[multiplier]
		local cell = Util.create("Frame", {
			Name = "Seg" .. tostring(index),
			BackgroundTransparency = 1,
			LayoutOrder = index,
		})
		cell.Parent = gridHost
		local dot = Util.create("Frame", {
			Size = UDim2.fromOffset(8, 8),
			Position = UDim2.fromOffset(0, 9),
			BackgroundColor3 = multColor(multiplier),
			BorderSizePixel = 0,
		})
		dot.Parent = cell
		Theme.corner(dot, 999)
		Util.label(cell, {
			Text = string.format("%s · %d из %d (%d%%)", multText(multiplier), count, SEGMENT_COUNT, math.floor(count / SEGMENT_COUNT * 100 + 0.5)),
			Size = UDim2.new(1, -12, 1, 0),
			Position = UDim2.fromOffset(14, 0),
			TextSize = 10,
			Font = Theme.Font.bold,
			TextColor3 = Theme.Colors.textDim,
		})
	end

	betHint = Util.label(panel, {
		Text = "Максимальный множитель ×8 — 1 сектор из 20 (5%)",
		Size = UDim2.new(1, 0, 0, 26),
		TextSize = 10,
		TextColor3 = Theme.Colors.muted,
		Wrapped = true,
		LayoutOrder = 12,
	})
end

--------------------------------------------------------------------------------
-- Сборка страницы
--------------------------------------------------------------------------------

local function buildPage(parent)
	page = Util.create("Frame", {
		Name = "WheelPage",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
	})
	page.Parent = parent

	local header = Util.create("Frame", {
		Name = "Header",
		Size = UDim2.new(1, 0, 0, 52),
		BackgroundTransparency = 1,
	})
	header.Parent = page
	Util.label(header, {
		Text = "Колесо",
		Size = UDim2.new(0, 260, 0, 26),
		TextSize = 22,
		Font = Theme.Font.display,
	})
	Util.label(header, {
		Text = "20 секторов: ×0 сгорает, ×8 — джекпот",
		Size = UDim2.new(0, 520, 0, 16),
		Position = UDim2.fromOffset(1, 28),
		TextSize = 11,
		TextColor3 = Theme.Colors.muted,
	})
	balanceLabel = Util.label(header, {
		Text = "Баланс: 0 FC",
		Size = UDim2.new(0, 240, 0, 22),
		Position = UDim2.new(1, 0, 0, 2),
		AnchorPoint = Vector2.new(1, 0),
		Align = "Right",
		TextSize = 14,
		Font = Theme.Font.bold,
		TextColor3 = Theme.Colors.gold,
	})

	local content = Util.create("Frame", {
		Name = "Content",
		Size = UDim2.new(1, 0, 1, -52),
		Position = UDim2.fromOffset(0, 52),
		BackgroundTransparency = 1,
	})
	content.Parent = page

	local wheelArea = Util.create("Frame", {
		Name = "WheelArea",
		Size = UDim2.new(0, 540, 1, 0),
		BackgroundTransparency = 1,
	})
	wheelArea.Parent = content
	buildWheel(wheelArea)
	buildPanel(content)
end

--------------------------------------------------------------------------------
-- Контракт экрана
--------------------------------------------------------------------------------

function Screen.create(parent, api)
	buildPage(parent)
	updateControls(Store.state())
	return page
end

function Screen.render(state, feed)
	if not page then
		return
	end
	updateControls(state)
end

return Screen
