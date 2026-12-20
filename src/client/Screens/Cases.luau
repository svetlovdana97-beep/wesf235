--!nonstrict
--------------------------------------------------------------------------------
-- Экран «Кейсы»: витрина 6 кейсов, превью шансов по редкостям, открытие 1/3/5/10
-- и модалка с результатом (продать дроп или оставить в инвентаре).
-- Экономики и случайности здесь нет: только Store.request("openCase"/"sell"),
-- сервер сам пришлёт новое состояние, и Lead перерисует экран через render().
--------------------------------------------------------------------------------

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("FortBattle")
local Items = require(Shared:WaitForChild("Items"))
local Cases = require(Shared:WaitForChild("Cases"))
local Rarity = require(Shared:WaitForChild("Rarity"))
local Formulas = require(Shared:WaitForChild("Formulas"))

local Theme = require(script.Parent.Parent.Ui.Theme)
local Util = require(script.Parent.Parent.Ui.Util)
local Art = require(script.Parent.Parent.Ui.Art)
local Notice = require(script.Parent.Parent.Ui.Notice)
local Anim = require(script.Parent.Parent.Anim)
local Store = require(script.Parent.Parent.Store)

local Screen = {
	id = "cases",
	title = "Кейсы",
	order = 2,
	page = nil,
}

local COUNT_OPTIONS = { 1, 3, 5, 10 }

-- Живые элементы страницы. Пересобираются при смене выбранного кейса.
local page, balanceLabel, gridHost, detailsBox, actionsHost
local overlay, stripHost, stripTitle
local refs = { buttons = {} }
local selectedId, builtId
local busy = false
local lastState = nil
local freeDeadlineSec = 0

-- Взаимные ссылки между функциями экрана (объявляем заранее, чтобы замыкания
-- видели именно локальные функции, а не глобальные).
local updateDynamic, buildDetails, buildGrid, selectCase, openCase, showResultModal

--------------------------------------------------------------------------------
-- Мелкие помощники
--------------------------------------------------------------------------------

local function fmtPercent(value)
	if math.abs(value - math.floor(value + 0.5)) < 0.05 then
		return string.format("%.0f%%", value)
	end
	return string.format("%.1f%%", value)
end

-- Миллисекунды -> «мм:сс» или «чч:мм:сс»
local function fmtLeft(ms)
	local total = math.max(0, math.floor(ms / 1000))
	local hours = math.floor(total / 3600)
	local minutes = math.floor((total % 3600) / 60)
	local seconds = total % 60
	if hours > 0 then
		return string.format("%02d:%02d:%02d", hours, minutes, seconds)
	end
	return string.format("%02d:%02d", minutes, seconds)
end

local function defaultCaseId()
	local start = Cases.get("start")
	if start and Cases.isActive(start) then
		return start.id
	end
	local list = Cases.active()
	return list[1] and list[1].id or nil
end

--------------------------------------------------------------------------------
-- Таймер бесплатного кейса
--------------------------------------------------------------------------------

local function freeMsLeft()
	local left = freeDeadlineSec - os.time()
	if left < 0 then
		left = 0
	end
	return left * 1000
end

local function updateFreeUI()
	if not refs or not refs.freeButton or not refs.freeTimer then
		return
	end
	if lastState == nil then
		Util.setEnabled(refs.freeButton, false)
		refs.freeTimer.Text = "Загружаем профиль…"
		refs.freeTimer.TextColor3 = Theme.Colors.muted
		return
	end
	local leftMs = freeMsLeft()
	local ready = leftMs <= 0
	Util.setEnabled(refs.freeButton, ready and not busy)
	refs.freeButton.Text = ready and "Открыть бесплатно" or "Кейс ещё не готов"
	if ready then
		refs.freeTimer.Text = "Бесплатно / раз в 24 часа — доступно сейчас"
		refs.freeTimer.TextColor3 = Theme.Colors.good
	else
		refs.freeTimer.Text = "Бесплатно / раз в 24 часа · через " .. fmtLeft(leftMs)
		refs.freeTimer.TextColor3 = Theme.Colors.muted
	end
end

--------------------------------------------------------------------------------
-- Общие состояния
--------------------------------------------------------------------------------

local function setBusy(value)
	busy = value
	if not refs then
		return
	end
	for _, entry in ipairs(refs.buttons or {}) do
		Util.setEnabled(entry.button, not busy)
	end
	updateFreeUI()
end

--------------------------------------------------------------------------------
-- Кнопки действий выбранного кейса
--------------------------------------------------------------------------------

local function buildActions(case)
	if case.free then
		refs.freeButton = Util.button(actionsHost, {
			Text = "Открыть бесплатно",
			Variant = "good",
			Size = UDim2.new(1, 0, 0, 44),
			TextSize = 15,
			OnClick = function()
				openCase(1)
			end,
		})
		refs.freeButton.Position = UDim2.fromOffset(0, 0)
		refs.freeTimer = Util.label(actionsHost, {
			Text = "Загружаем профиль…",
			Size = UDim2.new(1, 0, 0, 18),
			Position = UDim2.fromOffset(0, 50),
			Align = "Center",
			TextSize = 11,
			TextColor3 = Theme.Colors.muted,
			Wrapped = true,
		})
	else
		local holder = Util.create("Frame", {
			Name = "OpenButtons",
			Size = UDim2.new(1, 0, 0, 82),
			BackgroundTransparency = 1,
		})
		holder.Parent = actionsHost
		Util.grid(holder, {
			CellSize = UDim2.fromOffset(124, 38),
			CellPadding = UDim2.fromOffset(6, 6),
			MaxCells = 2,
			Align = Enum.HorizontalAlignment.Center,
		})
		for index, count in ipairs(COUNT_OPTIONS) do
			local cost = case.p * count
			local button = Util.button(holder, {
				Text = string.format("×%d · %s", count, Util.money(cost)),
				Variant = (count == 1) and "primary" or "dark",
				Size = UDim2.fromOffset(124, 38),
				TextSize = 12,
				LayoutOrder = index,
				OnClick = function()
					openCase(count)
				end,
			})
			table.insert(refs.buttons, { button = button, count = count, cost = cost })
		end
	end
end

--------------------------------------------------------------------------------
-- Правая панель: детали выбранного кейса
--------------------------------------------------------------------------------

buildDetails = function()
	local case = Cases.get(selectedId)
	if not case or not detailsBox then
		return
	end
	refs = { buttons = {} }
	Util.clear(detailsBox)
	Util.clear(actionsHost)

	-- Иконка кейса
	local iconHolder = Util.create("Frame", {
		Name = "IconHolder",
		Size = UDim2.new(1, 0, 0, 108),
		BackgroundTransparency = 1,
		LayoutOrder = 1,
	})
	iconHolder.Parent = detailsBox
	local icon = Art.caseIcon(case.id, 100)
	if icon then
		icon.AnchorPoint = Vector2.new(0.5, 0)
		icon.Position = UDim2.fromScale(0.5, 0)
		icon.Parent = iconHolder
	end

	-- Название и цена
	Util.label(detailsBox, {
		Text = case.n,
		Size = UDim2.new(1, 0, 0, 24),
		Align = "Center",
		TextSize = 19,
		Font = Theme.Font.display,
		LayoutOrder = 2,
	})
	local priceText = case.free and "Бесплатно / раз в 24 часа" or ("Цена: " .. Util.money(case.p))
	Util.label(detailsBox, {
		Text = priceText,
		Size = UDim2.new(1, 0, 0, 16),
		Align = "Center",
		TextSize = 12,
		Font = Theme.Font.bold,
		TextColor3 = case.free and Theme.Colors.good or Theme.Colors.gold,
		LayoutOrder = 3,
	})

	Util.separator(detailsBox, { LayoutOrder = 4 })
	Util.label(detailsBox, {
		Text = "Шансы по редкостям",
		Size = UDim2.new(1, 0, 0, 14),
		TextSize = 11,
		TextColor3 = Theme.Colors.muted,
		LayoutOrder = 5,
	})

	-- Полоска шансов и расшифровка
	refs.oddsHolder = Util.create("Frame", {
		Name = "OddsHolder",
		Size = UDim2.new(1, 0, 0, 12),
		BackgroundTransparency = 1,
		LayoutOrder = 6,
	})
	refs.oddsHolder.Parent = detailsBox
	local bar = Art.oddsBar(case.id, 260)
	if bar then
		bar.AnchorPoint = Vector2.new(0.5, 0)
		bar.Position = UDim2.fromScale(0.5, 0)
		bar.Parent = refs.oddsHolder
	end

	refs.legendHolder = Util.create("Frame", {
		Name = "Legend",
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		LayoutOrder = 7,
	})
	refs.legendHolder.Parent = detailsBox
	Util.list(refs.legendHolder, { Padding = 2 })

	local weights = Formulas.effectiveWeights(case)
	local total = 0
	local entries = {}
	for _, key in ipairs(Rarity.order) do
		local weight = weights[key]
		if weight and weight > 0 then
			table.insert(entries, { key = key, weight = weight })
			total = total + weight
		end
	end
	for index, entry in ipairs(entries) do
		local row = Util.create("Frame", {
			Name = "Odds_" .. entry.key,
			Size = UDim2.new(1, 0, 0, 16),
			BackgroundTransparency = 1,
			LayoutOrder = index,
		})
		row.Parent = refs.legendHolder
		local dot = Util.create("Frame", {
			Size = UDim2.fromOffset(8, 8),
			Position = UDim2.fromOffset(0, 4),
			BackgroundColor3 = Theme.rarityColor(entry.key),
			BorderSizePixel = 0,
			Corner = 4,
		})
		dot.Parent = row
		Util.label(row, {
			Text = Theme.rarityName(entry.key),
			Size = UDim2.new(1, -96, 1, 0),
			Position = UDim2.fromOffset(14, 0),
			TextSize = 12,
			TextColor3 = Theme.Colors.textDim,
		})
		local percent = 0
		if total > 0 then
			percent = entry.weight / total * 100
		end
		Util.label(row, {
			Text = fmtPercent(percent),
			Size = UDim2.new(0, 70, 1, 0),
			Position = UDim2.new(1, -70, 0, 0),
			Align = "Right",
			TextSize = 12,
			Font = Theme.Font.bold,
			TextColor3 = Theme.rarityColor(entry.key),
		})
	end

	Util.label(detailsBox, {
		Text = case.desc or "",
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		Wrapped = true,
		TextSize = 11,
		TextColor3 = Theme.Colors.textDim,
		LayoutOrder = 8,
	})

	-- Стоимость и баланс
	refs.costLabel = Util.label(detailsBox, {
		Text = "Стоимость: " .. Util.money(case.free and 0 or case.p),
		Size = UDim2.new(1, 0, 0, 16),
		TextSize = 11,
		TextColor3 = Theme.Colors.textDim,
		LayoutOrder = 10,
	})
	refs.balanceAfterLabel = Util.label(detailsBox, {
		Text = "Баланс после: 0 FC",
		Size = UDim2.new(1, 0, 0, 16),
		TextSize = 11,
		TextColor3 = Theme.Colors.muted,
		LayoutOrder = 11,
	})

	buildActions(case)
	updateDynamic(lastState)
end

--------------------------------------------------------------------------------
-- Модалка результата (Notice.modal + свой контент с плитками)
--------------------------------------------------------------------------------

showResultModal = function(case, result, count)
	local items = (result and result.items) or {}
	local uids = (result and result.uids) or {}
	local totalValue = 0
	for _, itemId in ipairs(items) do
		totalValue = totalValue + Items.price(itemId)
	end

	local content = Util.column(nil, { Gap = 10, Size = UDim2.new(1, 0, 0, 0) })
	content.Name = "DropContent"

	if #items == 0 then
		Util.label(content, {
			Text = "Сервер не вернул предметы",
			Size = UDim2.new(1, 0, 0, 30),
			Align = "Center",
			TextSize = 13,
			TextColor3 = Theme.Colors.bad,
			LayoutOrder = 1,
		})
	elseif #items == 1 then
		local holder = Util.create("Frame", {
			Name = "TileHolder",
			Size = UDim2.new(1, 0, 0, 176),
			BackgroundTransparency = 1,
			LayoutOrder = 1,
		})
		holder.Parent = content
		local tile = Art.itemTile(items[1], { Parent = holder, Width = 132, Height = 176, Big = true })
		if tile then
			tile.AnchorPoint = Vector2.new(0.5, 0)
			tile.Position = UDim2.fromScale(0.5, 0)
			tile.Parent = holder
		end
	else
		local columns = 4
		local cellWidth, cellHeight, gapX, gapY = 92, 120, 6, 6
		local rows = math.ceil(#items / columns)
		local holder = Util.create("Frame", {
			Name = "TileGrid",
			Size = UDim2.new(1, 0, 0, rows * cellHeight + (rows - 1) * gapY),
			BackgroundTransparency = 1,
			LayoutOrder = 1,
		})
		holder.Parent = content
		Util.grid(holder, {
			CellSize = UDim2.fromOffset(cellWidth, cellHeight),
			CellPadding = UDim2.fromOffset(gapX, gapY),
			MaxCells = columns,
			Align = Enum.HorizontalAlignment.Center,
		})
		for index, itemId in ipairs(items) do
			local tile = Art.itemTile(itemId, { Parent = holder, Width = cellWidth, Height = cellHeight })
			if tile then
				tile.LayoutOrder = index
				tile.Parent = holder
			end
		end
	end

	local buttonsRow = Util.row(content, { Gap = 10, LayoutOrder = 2 })
	local selling = false
	local sellButton = Util.button(buttonsRow, {
		Text = "Продать за " .. Util.money(totalValue),
		Variant = "gold",
		Size = UDim2.new(0.5, -5, 0, 44),
		TextSize = 13,
		OnClick = function()
			if selling or #uids == 0 then
				return
			end
			selling = true
			Util.setEnabled(sellButton, false)
			local ok, data = Store.request("sell", { uids = uids })
			if not ok then
				selling = false
				Util.setEnabled(sellButton, true)
				return
			end
			Notice.success("Продано за " .. Util.money(data and data.sold or totalValue))
			Notice.closeModal()
		end,
	})
	Util.button(buttonsRow, {
		Text = "Оставить в инвентаре",
		Variant = "ghost",
		Size = UDim2.new(0.5, 5, 0, 44),
		TextSize = 12,
		OnClick = function()
			Notice.closeModal()
		end,
	})

	Notice.modal({
		title = (#items > 1) and string.format("%s · %d шт.", case.n, #items) or case.n,
		text = string.format(
			"Стоимость открытия: %s\nСумма дропа: %s\nБаланс после: %s",
			Util.money(result and result.cost or 0),
			Util.money(totalValue),
			Util.money(result and result.balance or 0)
		),
		content = content,
		dismissible = true,
	})
end

--------------------------------------------------------------------------------
-- Открытие кейса
--------------------------------------------------------------------------------

openCase = function(count)
	local case = Cases.get(selectedId)
	if not case or busy then
		return
	end
	if case.free then
		count = 1
	end
	count = math.clamp(math.floor(count or 1), 1, 10)
	local cost = case.free and 0 or case.p * count

	if lastState and not case.free and (lastState.coins or 0) < cost then
		Notice.warn("Не хватает FC: нужно " .. Util.money(cost))
		return
	end
	if case.free and not Store.freeCaseReady() then
		Notice.warn("Бесплатный кейс ещё не готов")
		return
	end

	setBusy(true)
	if refs.costLabel then
		refs.costLabel.Text = string.format("Стоимость: %s (×%d)", Util.money(cost), count)
	end

	local ok, result = Store.request("openCase", { caseId = case.id, count = count })
	if not ok then
		setBusy(false)
		return
	end

	-- Прокрутка ленты/барабанов
	Util.clear(stripHost)
	stripTitle.Text = (count > 1) and string.format("Открываем %d кейса…", count) or "Открываем кейс…"
	overlay.Visible = true
	local animOk, animErr = pcall(function()
		if count > 1 then
			Anim.reels(stripHost, case.id, (result and result.items) or {})
		else
			Anim.caseStrip(stripHost, case.id, (result and result.items) or {})
		end
	end)
	if not animOk then
		warn("FortBattle: анимация кейса упала: " .. tostring(animErr))
	end
	overlay.Visible = false
	setBusy(false)

	showResultModal(case, result, count)
end

--------------------------------------------------------------------------------
-- Перерисовка значений
--------------------------------------------------------------------------------

updateDynamic = function(state)
	if not refs then
		return
	end
	local coins = state and state.coins or 0
	if balanceLabel then
		balanceLabel.Text = "Баланс: " .. Util.money(coins)
	end
	if refs.balanceAfterLabel then
		refs.balanceAfterLabel.Text = "Баланс после: " .. Util.money(coins)
	end
	for _, entry in ipairs(refs.buttons or {}) do
		Util.setEnabled(entry.button, not busy)
	end
	if refs.freeButton then
		if state then
			freeDeadlineSec = os.time() + math.ceil(math.max(0, tonumber(state.freeCaseReadyMs) or 0) / 1000)
		end
		updateFreeUI()
	end
end

--------------------------------------------------------------------------------
-- Сетка карточек кейсов
--------------------------------------------------------------------------------

buildGrid = function()
	if not gridHost then
		return
	end
	Util.clear(gridHost)
	for index, case in ipairs(Cases.active()) do
		local card = Art.caseCard(case.id, {
			Parent = gridHost,
			Active = (case.id == selectedId),
			OnClick = function()
				selectCase(case.id)
			end,
		})
		if card then
			card.Parent = gridHost
			card.LayoutOrder = index
			if case.free then
				local badge = Util.badge(card, {
					Text = "Бесплатно / раз в 24 часа",
					Color = Theme.Colors.good,
					TextColor = Theme.Colors.bgDeep,
					TextSize = 10,
				})
				badge.AnchorPoint = Vector2.new(1, 0)
				badge.Position = UDim2.new(1, -6, 0, 6)
				badge.ZIndex = 6
			end
		end
	end
	builtId = selectedId
end

selectCase = function(id)
	if busy or not id or id == selectedId then
		return
	end
	if not Cases.isActive(Cases.get(id)) then
		return
	end
	selectedId = id
	buildGrid()
	buildDetails()
	updateDynamic(lastState)
end

--------------------------------------------------------------------------------
-- Сборка страницы
--------------------------------------------------------------------------------

local function buildPage(parent)
	page = Util.create("Frame", {
		Name = "CasesPage",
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
		Text = "Кейсы",
		Size = UDim2.new(0, 260, 0, 26),
		TextSize = 22,
		Font = Theme.Font.display,
	})
	Util.label(header, {
		Text = "Открывай кейсы — собирай скины и кирки",
		Size = UDim2.new(0, 460, 0, 16),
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

	-- Слева: сетка кейсов (3 x 2 карточки 210x250)
	gridHost = Util.create("Frame", {
		Name = "CaseGrid",
		Size = UDim2.new(0, 660, 1, 0),
		BackgroundTransparency = 1,
	})
	gridHost.Parent = content
	Util.grid(gridHost, {
		CellSize = UDim2.fromOffset(210, 250),
		CellPadding = UDim2.fromOffset(10, 10),
		MaxCells = 3,
		Align = Enum.HorizontalAlignment.Center,
	})

	-- Справа: детали кейса
	local detailsPanel = Util.panel(content, {
		Name = "Details",
		Size = UDim2.new(1, -672, 1, 0),
		Position = UDim2.fromOffset(672, 0),
		Pad = 8,
		BackgroundColor3 = Theme.Colors.surface2,
	})
	detailsBox = Util.create("Frame", {
		Name = "DetailsBody",
		Size = UDim2.new(1, 0, 1, -94),
		BackgroundTransparency = 1,
	})
	detailsBox.Parent = detailsPanel
	Util.list(detailsBox, { Padding = 4 })
	actionsHost = Util.create("Frame", {
		Name = "Actions",
		Size = UDim2.new(1, 0, 0, 84),
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 0, 1, 0),
		BackgroundTransparency = 1,
	})
	actionsHost.Parent = detailsPanel

	-- Оверлей прокрутки
	overlay = Util.create("TextButton", {
		Name = "StripOverlay",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Theme.Colors.bgDeep,
		BackgroundTransparency = 0.2,
		Text = "",
		AutoButtonColor = false,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 30,
	})
	overlay.Parent = page
	stripHost = Util.create("Frame", {
		Name = "StripHost",
		Size = UDim2.fromOffset(620, 150),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundColor3 = Theme.Colors.surface,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		ZIndex = 31,
	})
	stripHost.Parent = overlay
	Theme.corner(stripHost, Theme.Radius.lg)
	Theme.stroke(stripHost, Theme.Colors.accentSoft, 1, 0.2)
	stripTitle = Util.label(overlay, {
		Text = "Открываем кейс…",
		Size = UDim2.new(0, 520, 0, 26),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 0.5, -86),
		Align = "Center",
		TextSize = 16,
		Font = Theme.Font.bold,
		ZIndex = 32,
	})
end

--------------------------------------------------------------------------------
-- Контракт экрана
--------------------------------------------------------------------------------

function Screen.create(parent, api)
	selectedId = defaultCaseId()
	builtId = nil
	buildPage(parent)
	if selectedId then
		buildGrid()
		buildDetails()
	end
	updateDynamic(Store.state())

	-- Тикаем таймером бесплатного кейса, пока экран открыт
	task.spawn(function()
		while true do
			task.wait(0.5)
			if page and page.Parent and page.Visible then
				updateFreeUI()
			end
		end
	end)

	return page
end

function Screen.render(state, feed)
	if not page then
		return
	end
	lastState = state
	if selectedId == nil or not Cases.isActive(Cases.get(selectedId)) then
		selectedId = defaultCaseId()
	end
	if selectedId and (builtId ~= selectedId) then
		buildGrid()
		buildDetails()
	end
	updateDynamic(state)
end

function Screen.onHide()
	if overlay then
		overlay.Visible = false
	end
	Notice.closeModal()
end

return Screen
