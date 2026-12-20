--!nonstrict
-- Экран «Минёр»: сетка 5×5, ставка и мины. Позиции мин клиенту не приходят —
-- только результат каждого клика, всё считает сервер.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("FortBattle")
local Config = require(Shared:WaitForChild("Config"))
local Formulas = require(Shared:WaitForChild("Formulas"))

local Theme = require(script.Parent.Parent.Ui.Theme)
local Util = require(script.Parent.Parent.Ui.Util)
local Art = require(script.Parent.Parent.Ui.Art)
local Anim = require(script.Parent.Parent.Anim)
local Store = require(script.Parent.Parent.Store)
local Notice = require(script.Parent.Parent.Ui.Notice)

local Screen = {
	id = "miner",
	title = "Минёр",
	order = 7,
	page = nil,
}

local CELLS = Config.Limits.MinerCells or 25
local MINES_OPTIONS = { 1, 3, 5, 10, 15 }
local QUICK_BETS = { 10, 50, 100, 500 }

local S = {
	api = nil,
	mines = 3,
	busy = false,
	resolving = false,
	hitCell = nil,
	miner = nil, -- активная игра (из снапшота или локально после старта)
	localMiner = nil,
	opened = {},
	ui = {},
	cells = {},
}

--------------------------------------------------------------------------------
-- Помощники
--------------------------------------------------------------------------------

local function setText(inst, text)
	if inst and inst.Text ~= text then
		inst.Text = text
	end
end

local function setEnabled(button, enabled)
	-- У Roblox-инстансов нельзя заводить свои методы: используем Util.setEnabled
	Util.setEnabled(button, enabled == true)
end

local function setVisible(inst, visible)
	if inst and inst.Visible ~= visible then
		inst.Visible = visible
	end
end

local function cellGem(cell)
	local gem = Art.gem(24)
	if gem then
		gem.Name = "Gem"
		gem.AnchorPoint = Vector2.new(0.5, 0.5)
		gem.Position = UDim2.fromScale(0.5, 0.5)
		gem.Parent = cell
	end
end

local function cellBomb(cell)
	local bomb = Art.bomb(24)
	if bomb then
		bomb.Name = "Bomb"
		bomb.AnchorPoint = Vector2.new(0.5, 0.5)
		bomb.Position = UDim2.fromScale(0.5, 0.5)
		bomb.Parent = cell
	end
end

local function paintGrid(miner)
	local opened = {}
	for _, index in ipairs((miner and miner.opened) or {}) do
		opened[index] = true
	end
	S.opened = opened

	for index, cell in ipairs(S.ui.cells) do
		local isOpen = opened[index] == true
		local isBomb = S.hitCell == index
		local isGame = miner ~= nil

		if isBomb then
			cell.BackgroundColor3 = Theme.fade(Theme.Colors.bad, 0.3)
			cell.BackgroundTransparency = 0
		elseif isOpen then
			cell.BackgroundColor3 = Theme.fade(Theme.Colors.good, 0.6)
			cell.BackgroundTransparency = 0
		elseif isGame then
			cell.BackgroundColor3 = Theme.Colors.surface2
			cell.BackgroundTransparency = 0
		else
			cell.BackgroundColor3 = Theme.Colors.surface
			cell.BackgroundTransparency = 0.4
		end

		local gem = cell:FindFirstChild("Gem")
		local bomb = cell:FindFirstChild("Bomb")
		if isBomb then
			if gem then
				gem:Destroy()
			end
			if not bomb then
				cellBomb(cell)
			end
		elseif isOpen then
			if bomb then
				bomb:Destroy()
			end
			if not gem then
				cellGem(cell)
			end
		else
			if gem then
				gem:Destroy()
			end
			if bomb then
				bomb:Destroy()
			end
		end
	end
end

local function showSetup(state)
	setVisible(S.ui.setupPanel, true)
	setVisible(S.ui.gamePanel, false)
	S.miner = nil
	paintGrid(nil)
	setText(S.ui.statusLabel, "Ставка и мины — и вперёд")
	setText(S.ui.setupHint, string.format(
		"Мин: %d из %d. Множитель после первой клетки: ×%.2f. Забери выплату до мины.",
		S.mines,
		CELLS,
		Formulas.mineMultiplier(S.mines, 1, CELLS)
	))
	local coins = state and state.coins or 0
	setText(S.ui.balanceLabel, "Баланс: " .. Util.money(coins))
	setEnabled(S.ui.startBtn, not S.busy)
end

local function showGame(miner)
	setVisible(S.ui.setupPanel, false)
	setVisible(S.ui.gamePanel, true)
	S.miner = miner

	local opened = miner.opened or {}
	local count = #opened
	local mult = tonumber(miner.mult) or Formulas.mineMultiplier(miner.mines, count, CELLS)
	local payout = math.floor((miner.bet or 0) * mult)
	local safeTotal = CELLS - (miner.mines or 0)

	setText(S.ui.betLabel, "Ставка: " .. Util.money(miner.bet or 0))
	setText(S.ui.minesLabel, string.format("Мин: %d", miner.mines or 0))
	setText(S.ui.openedLabel, string.format("Открыто: %d из %d", count, safeTotal))
	setText(S.ui.multLabel, string.format("×%.2f", mult))
	if count < safeTotal then
		setText(S.ui.nextLabel, string.format(
			"Следующий: ×%.2f",
			Formulas.mineMultiplier(miner.mines or 1, count + 1, CELLS)
		))
	else
		setText(S.ui.nextLabel, "Все безопасные клетки открыты")
	end
	setText(S.ui.payoutLabel, "Выплата: " .. Util.money(payout))
	setText(S.ui.cashBtn, "Забрать " .. Util.money(payout))
	setEnabled(S.ui.cashBtn, count > 0 and not S.busy)
	setText(S.ui.statusLabel, count > 0 and "Можно забирать или открыть ещё" or "Открой первую клетку")
	paintGrid(miner)
end

--------------------------------------------------------------------------------
-- Действия
--------------------------------------------------------------------------------

local function explode(index)
	S.localMiner = nil
	S.hitCell = index
	local cell = S.ui.cells[index]
	if cell then
		pcall(Anim.flash, cell, Theme.Colors.bad)
		pcall(Anim.shake, cell)
	end
	paintGrid(S.miner)
	setText(S.ui.statusLabel, "Мина! Ставка сгорела")
	Notice.error("Мина. Ставка сгорела")
	task.delay(1.6, function()
		S.hitCell = nil
		S.miner = nil
		Screen.render(Store.state(), Store.feed())
	end)
end

local function pickCell(index)
	if S.busy or not S.miner then
		return
	end
	if S.opened[index] then
		return
	end
	S.busy = true
	S.resolving = true
	local ok, result = Store.request("minerPick", { cell = index })
	S.resolving = false
	S.busy = false
	if not ok then
		Screen.render(Store.state(), Store.feed())
		return
	end
	if result and result.hit then
		explode(index)
		return
	end
	if result then
		-- Сервер сам закрыл игру (открыты все безопасные клетки) — выплата уже начислена
		if (tonumber(result.payout) or 0) > 0 then
			S.localMiner = nil
			Notice.success("Все безопасные клетки открыты: " .. Util.money(result.payout))
			Anim.burst(S.page, Theme.Colors.good, 14)
			Screen.render(Store.state(), Store.feed())
			return
		end
		S.localMiner = {
			bet = S.miner.bet,
			mines = S.miner.mines,
			opened = result.opened or S.miner.opened,
			mult = result.mult or S.miner.mult,
		}
		local state = Store.state()
		if state and state.miner then
			S.localMiner = nil
		end
		Anim.pop(S.ui.cells[index])
		Screen.render(Store.state(), Store.feed())
	end
end

local function startGame()
	if S.busy then
		return
	end
	local bet = tonumber(S.ui.betInput.Text) or 0
	if bet < 1 then
		Notice.error("Ставка минимум 1 FC")
		return
	end
	if bet > (Store.coins() or 0) then
		Notice.error("Не хватает FC")
		return
	end
	if Store.state() == nil then
		Notice.error("Профиль ещё загружается")
		return
	end

	S.busy = true
	setEnabled(S.ui.startBtn, false)
	local ok, result = Store.request("minerStart", { bet = bet, mines = S.mines })
	S.busy = false
	if not ok then
		setEnabled(S.ui.startBtn, true)
		return
	end

	S.localMiner = {
		bet = (result and result.bet) or bet,
		mines = (result and result.mines) or S.mines,
		opened = (result and result.opened) or {},
		mult = (result and result.mult) or Formulas.mineMultiplier(S.mines, 0, CELLS),
	}
	local state = Store.state()
	if state and state.miner then
		S.localMiner = nil
	end
	Screen.render(Store.state(), Store.feed())
end

local function cashout()
	if S.busy or not S.miner then
		return
	end
	S.busy = true
	S.resolving = true
	setEnabled(S.ui.cashBtn, false)
	local ok, result = Store.request("minerCashout", {})
	S.resolving = false
	S.busy = false
	if not ok then
		Screen.render(Store.state(), Store.feed())
		return
	end
	S.localMiner = nil
	S.hitCell = nil
	local payout = result and result.payout or 0
	Notice.success("Забрал " .. Util.money(payout))
	Anim.burst(S.page, Theme.Colors.good, 14)
	Screen.render(Store.state(), Store.feed())
end

--------------------------------------------------------------------------------
-- Вёрстка
--------------------------------------------------------------------------------

local function buildMineChips()
	local box = S.ui.minesBox
	if not box then
		return
	end
	Util.clear(box)
	for index, mines in ipairs(MINES_OPTIONS) do
		Util.chip(box, {
			Text = tostring(mines),
			Active = (S.mines == mines),
			Size = UDim2.fromOffset(46, 30),
			LayoutOrder = index,
			OnClick = function()
				if S.busy then
					return
				end
				S.mines = mines
				buildMineChips()
				Screen.render(Store.state(), Store.feed())
			end,
		})
	end
end

local function setBet(text)
	if S.ui.betInput then
		S.ui.betInput.Text = tostring(text)
	end
end

local function buildSetupPanel(parent)
	local panel = Util.create("Frame", {
		Name = "Setup",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
	})
	Util.list(panel, { Padding = 10 })
	panel.Parent = parent
	S.ui.setupPanel = panel

	Util.label(panel, {
		Text = "Ставка (FC)",
		Size = UDim2.new(1, 0, 0, 18),
		TextSize = 12,
		Font = Theme.Font.bold,
		TextColor3 = Theme.Colors.muted,
		LayoutOrder = 1,
	})
	S.ui.betInput = Util.textInput(panel, {
		Text = "10",
		Placeholder = "Минимум 1 FC",
		Numeric = true,
		Size = UDim2.new(1, 0, 0, 40),
		LayoutOrder = 2,
	})

	local quickRow = Util.create("Frame", {
		Size = UDim2.new(1, 0, 0, 30),
		BackgroundTransparency = 1,
		LayoutOrder = 3,
	})
	Util.list(quickRow, { Direction = "Horizontal", Padding = 6 })
	quickRow.Parent = panel
	for index, value in ipairs(QUICK_BETS) do
		Util.chip(quickRow, {
			Text = tostring(value),
			Size = UDim2.fromOffset(52, 28),
			LayoutOrder = index,
			OnClick = function()
				setBet(value)
			end,
		})
	end
	Util.chip(quickRow, {
		Text = "Макс",
		Size = UDim2.fromOffset(70, 28),
		LayoutOrder = #QUICK_BETS + 1,
		OnClick = function()
			setBet(math.max(1, math.floor(Store.coins() or 1)))
		end,
	})

	Util.label(panel, {
		Text = "Мин",
		Size = UDim2.new(1, 0, 0, 18),
		TextSize = 12,
		Font = Theme.Font.bold,
		TextColor3 = Theme.Colors.muted,
		LayoutOrder = 4,
	})
	local minesBox = Util.create("Frame", {
		Size = UDim2.new(1, 0, 0, 30),
		BackgroundTransparency = 1,
		LayoutOrder = 5,
	})
	Util.list(minesBox, { Direction = "Horizontal", Padding = 6 })
	minesBox.Parent = panel
	S.ui.minesBox = minesBox

	S.ui.startBtn = Util.button(panel, {
		Text = "Начать игру",
		Size = UDim2.new(1, 0, 0, 48),
		LayoutOrder = 6,
		OnClick = function()
			startGame()
		end,
	})

	S.ui.balanceLabel = Util.label(panel, {
		Text = "Баланс: 0 FC",
		Size = UDim2.new(1, 0, 0, 18),
		TextSize = 12,
		TextColor3 = Theme.Colors.gold,
		LayoutOrder = 7,
	})

	S.ui.setupHint = Util.label(panel, {
		Text = "",
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		TextSize = 11,
		TextColor3 = Theme.Colors.muted,
		Wrapped = true,
		LayoutOrder = 8,
	})
end

local function buildGamePanel(parent)
	local panel = Util.create("Frame", {
		Name = "Game",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
	})
	Util.list(panel, { Padding = 8 })
	panel.Parent = parent
	S.ui.gamePanel = panel

	S.ui.betLabel = Util.label(panel, {
		Text = "Ставка: 0 FC",
		Size = UDim2.new(1, 0, 0, 20),
		TextSize = 13,
		Font = Theme.Font.bold,
		LayoutOrder = 1,
	})
	S.ui.minesLabel = Util.label(panel, {
		Text = "Мин: 3",
		Size = UDim2.new(1, 0, 0, 18),
		TextSize = 12,
		TextColor3 = Theme.Colors.textDim,
		LayoutOrder = 2,
	})
	S.ui.openedLabel = Util.label(panel, {
		Text = "Открыто: 0",
		Size = UDim2.new(1, 0, 0, 18),
		TextSize = 12,
		TextColor3 = Theme.Colors.textDim,
		LayoutOrder = 3,
	})
	S.ui.multLabel = Util.label(panel, {
		Text = "×1.00",
		Size = UDim2.new(1, 0, 0, 46),
		TextSize = 34,
		Font = Theme.Font.display,
		TextColor3 = Theme.Colors.accent,
		LayoutOrder = 4,
	})
	S.ui.nextLabel = Util.label(panel, {
		Text = "Следующий: ×1.00",
		Size = UDim2.new(1, 0, 0, 18),
		TextSize = 12,
		TextColor3 = Theme.Colors.muted,
		LayoutOrder = 5,
	})
	Util.separator(panel, { LayoutOrder = 6 })
	S.ui.payoutLabel = Util.label(panel, {
		Text = "Выплата: 0 FC",
		Size = UDim2.new(1, 0, 0, 24),
		TextSize = 18,
		Font = Theme.Font.bold,
		TextColor3 = Theme.Colors.gold,
		LayoutOrder = 7,
	})
	S.ui.cashBtn = Util.button(panel, {
		Text = "Забрать",
		Variant = "good",
		Size = UDim2.new(1, 0, 0, 48),
		LayoutOrder = 8,
		Enabled = false,
		OnClick = function()
			cashout()
		end,
	})
	Util.label(panel, {
		Text = "Позиции мин сервер не раскрывает: каждая клетка — честный бросок из цепочки сидов.",
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		TextSize = 11,
		TextColor3 = Theme.Colors.muted,
		Wrapped = true,
		LayoutOrder = 9,
	})
end

local function buildFieldPanel(page)
	local panel = Util.panel(page, {
		Size = UDim2.fromOffset(636, 526),
		Position = UDim2.fromOffset(312, 62),
	})
	S.ui.fieldPanel = panel

	Util.label(panel, {
		Text = "Поле 5×5",
		Size = UDim2.fromOffset(200, 22),
		Position = UDim2.fromOffset(14, 12),
		TextSize = 15,
		Font = Theme.Font.bold,
	})
	S.ui.statusLabel = Util.label(panel, {
		Text = "",
		Size = UDim2.fromOffset(330, 22),
		Position = UDim2.new(1, -344, 0, 12),
		Align = "Right",
		TextSize = 12,
		TextColor3 = Theme.Colors.textDim,
	})

	local grid = Util.create("Frame", {
		Name = "Grid",
		Size = UDim2.fromOffset(312, 312),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 48),
		BackgroundTransparency = 1,
	})
	Util.grid(grid, {
		CellSize = UDim2.fromOffset(56, 56),
		CellPadding = UDim2.fromOffset(8, 8),
		MaxCells = 5,
	})
	grid.Parent = panel
	S.ui.cells = {}

	for index = 1, CELLS do
		local cell = Util.create("TextButton", {
			Name = "Cell" .. tostring(index),
			Size = UDim2.fromOffset(56, 56),
			BackgroundColor3 = Theme.Colors.surface,
			BackgroundTransparency = 0.4,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Text = "",
			LayoutOrder = index,
		})
		Theme.corner(cell, Theme.Radius.md)
		Theme.stroke(cell, Theme.Colors.line, 1, 0.3)
		Util.hover(cell)
		cell.Parent = grid
		S.ui.cells[index] = cell
		cell.MouseButton1Click:Connect(function()
			pickCell(index)
		end)
	end

	Util.label(panel, {
		Text = "◆ безопасно   ✖ мина   множитель растёт с каждой открытой клеткой",
		Size = UDim2.new(1, -28, 0, 40),
		Position = UDim2.fromOffset(14, 376),
		TextSize = 12,
		TextColor3 = Theme.Colors.textDim,
		Wrapped = true,
	})
end

--------------------------------------------------------------------------------
-- Контракт экрана
--------------------------------------------------------------------------------

function Screen.create(parent, api)
	S.api = api
	S.ui = {}
	S.cells = {}
	S.busy = false
	S.hitCell = nil
	S.miner = nil
	S.localMiner = nil
	S.opened = {}

	local page = Util.create("Frame", {
		Name = "MinerPage",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
	})
	S.page = page

	local head = Util.heading(page, {
		Title = "Минёр",
		Subtitle = "Открывай клетки, множитель растёт, но одна мина забирает ставку",
	})
	head.Position = UDim2.fromOffset(0, 0)
	head.Size = UDim2.new(1, 0, 0, 54)

	local left = Util.panel(page, {
		Size = UDim2.fromOffset(300, 526),
		Position = UDim2.fromOffset(0, 62),
		Pad = 14,
	})
	buildSetupPanel(left)
	buildGamePanel(left)
	buildMineChips()
	buildFieldPanel(page)

	page.Parent = parent
	paintGrid(nil)
	return page
end

function Screen.render(state, feed)
	if not S.page then
		return
	end
	if state == nil then
		setText(S.ui.statusLabel, "Загрузка профиля…")
		return
	end

	if S.resolving then
		-- идёт запрос: не переключаем фазу, чтобы не мигало между ставкой и полем
		return
	end

	local miner = state.miner
	if miner then
		S.localMiner = nil
	elseif S.localMiner then
		miner = S.localMiner
	end

	if S.hitCell and miner == nil then
		-- идёт анимация взрыва: экран ставки не показываем
		return
	end

	if miner then
		showGame(miner)
	else
		showSetup(state)
	end
end

function Screen.onHide()
	S.busy = false
end

return Screen
