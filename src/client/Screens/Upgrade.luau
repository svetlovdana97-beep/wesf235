--!nonstrict
--------------------------------------------------------------------------------
-- Экран «Апгрейд»: выбираем предметы-источники, видим шанс на кольце,
-- выбираем цель и жмём «Улучшить». Бросок делает сервер, кольцо — декорация.
--------------------------------------------------------------------------------

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("FortBattle")
local Config = require(Shared:WaitForChild("Config"))
local Items = require(Shared:WaitForChild("Items"))
local Formulas = require(Shared:WaitForChild("Formulas"))

local Theme = require(script.Parent.Parent.Ui.Theme)
local Util = require(script.Parent.Parent.Ui.Util)
local Art = require(script.Parent.Parent.Ui.Art)
local Notice = require(script.Parent.Parent.Ui.Notice)
local Anim = require(script.Parent.Parent.Anim)
local Store = require(script.Parent.Parent.Store)

local Screen = {
	id = "upgrade",
	title = "Апгрейд",
	order = 3,
	page = nil,
}

local MAX_SOURCES = Config.Limits.UpgradeMaxSources
local INVENTORY_CAP = 240

-- Живые элементы страницы
local page, balanceLabel
local invScroll, invGridHost, invCountLabel, invSummary, emptyInvLabel
local ring, ringStroke, ringPercent, chanceName
local wantInput
local targetInfo, sourcesInfo, statsInfo
local upgradeButton, resetButton
local targetScroll, targetEmptyLabel

-- Состояние экрана (только UI, без экономики)
local want = 50
local selected = {}
local selectedSet = {}
local targetId = nil
local busy = false
local lastState = nil
local invSignature = nil
local invNodes = {}
local wantChips = {}
local suppressWant = false

-- Взаимные ссылки между функциями
local refreshChanceUI, rebuildTargets, rebuildInventory, updateSelectionVisuals
local toggleSelection, selectTarget, autoPickTarget, setWant, setBusy
local doUpgrade, showResultModal, updateControls

--------------------------------------------------------------------------------
-- Производные значения
--------------------------------------------------------------------------------

local function srcValue()
	local sum = 0
	for _, entry in ipairs(selected) do
		sum = sum + Items.price(entry.id)
	end
	return sum
end

local function chanceOf()
	local src = srcValue()
	if src <= 0 or targetId == nil then
		return 0
	end
	return Formulas.upgradeChance(src, Items.price(targetId))
end

local function chanceColor(value)
	if value <= 0 then
		return Theme.Colors.muted
	elseif value < 0.25 then
		return Theme.Colors.bad
	elseif value < 0.55 then
		return Theme.Colors.warn
	end
	return Theme.Colors.good
end

local function chanceWord(value)
	if value <= 0 then
		return "Цель не выбрана"
	elseif value < 0.25 then
		return "Низкий шанс"
	elseif value < 0.55 then
		return "Средний шанс"
	end
	return "Высокий шанс"
end

local function inventorySignature(state)
	if not state or not state.inventory then
		return "none"
	end
	local parts = {}
	for _, entry in ipairs(state.inventory) do
		parts[#parts + 1] = tostring(entry.u) .. ":" .. tostring(entry.id)
	end
	table.sort(parts)
	return table.concat(parts, ",")
end

--------------------------------------------------------------------------------
-- Базовые переключения
--------------------------------------------------------------------------------

setBusy = function(value)
	busy = value
	updateControls(lastState)
end

--------------------------------------------------------------------------------
-- Кольцо шанса и подписи
--------------------------------------------------------------------------------

refreshChanceUI = function()
	local value = chanceOf()
	local src = srcValue()
	local color = chanceColor(value)
	if ringStroke then
		ringStroke.Color = color
		ringStroke.Transparency = 0.05
	end
	if ringPercent then
		ringPercent.Text = tostring(math.floor(value * 100 + 0.5)) .. "%"
		ringPercent.TextColor3 = color
	end
	if chanceName then
		chanceName.Text = chanceWord(value)
		chanceName.TextColor3 = color
	end
	if sourcesInfo then
		sourcesInfo.Text = string.format("Источники: %d · %s", #selected, Util.money(src))
	end
	if targetInfo then
		if targetId ~= nil then
			local item = Items.get(targetId)
			targetInfo.Text = string.format("Цель: %s · %s", item and item.n or "?", Util.money(item and item.p or 0))
			targetInfo.TextColor3 = Theme.Colors.textDim
		elseif src > 0 then
			targetInfo.Text = "Нет подходящей цели — возьми предметы подешевле"
			targetInfo.TextColor3 = Theme.Colors.warn
		else
			targetInfo.Text = "Выбери предметы-источники слева"
			targetInfo.TextColor3 = Theme.Colors.muted
		end
	end
	if invSummary then
		invSummary.Text = string.format("Выбрано: %d · Сумма: %s", #selected, Util.money(src))
	end
	for _, chip in ipairs(wantChips) do
		local active = tonumber(chip.Text) == want
		chip.BackgroundColor3 = active and Theme.Colors.accent or Theme.Colors.surface2
		chip.TextColor3 = active and Color3.fromRGB(255, 255, 255) or Theme.Colors.textDim
		local stroke = chip:FindFirstChildOfClass("UIStroke")
		if stroke then
			stroke.Color = active and Theme.Colors.accent or Theme.Colors.line
			stroke.Transparency = active and 0.1 or 0.35
		end
	end
	if upgradeButton then
		Util.setEnabled(upgradeButton, (not busy) and #selected > 0 and targetId ~= nil)
	end
end

--------------------------------------------------------------------------------
-- Инвентарь слева
--------------------------------------------------------------------------------

updateSelectionVisuals = function()
	for uid, node in pairs(invNodes) do
		local order = selectedSet[uid]
		if node.frame then
			node.frame.BackgroundTransparency = order and 0.82 or 1
		end
		if node.stroke then
			node.stroke.Transparency = order and 0 or 1
			node.stroke.Thickness = order and 2 or 1
		end
		if node.badge then
			node.badge.Visible = order ~= nil
		end
		if node.badgeLabel then
			node.badgeLabel.Text = order and tostring(order) or ""
		end
	end
	if invSummary then
		invSummary.Text = string.format("Выбрано: %d · Сумма: %s", #selected, Util.money(srcValue()))
	end
end

rebuildInventory = function()
	if not invGridHost then
		return
	end
	Util.clear(invGridHost)
	invNodes = {}

	local items = Store.inventory()
	local owned = {}
	for _, entry in ipairs(items) do
		owned[entry.u] = entry.id
	end

	-- Убираем из выбора предметы, которых больше нет в инвентаре
	local filtered = {}
	local seen = {}
	for _, entry in ipairs(selected) do
		if owned[entry.u] and not seen[entry.u] then
			table.insert(filtered, { u = entry.u, id = owned[entry.u] })
			seen[entry.u] = true
		end
	end
	selected = filtered
	selectedSet = {}
	for index, entry in ipairs(selected) do
		selectedSet[entry.u] = index
	end

	local shown = 0
	for index, entry in ipairs(items) do
		if index > INVENTORY_CAP then
			break
		end
		shown = shown + 1

		local wrapper = Util.create("Frame", {
			Name = "Inv" .. tostring(entry.u),
			Size = UDim2.fromOffset(104, 140),
			BackgroundTransparency = 1,
			LayoutOrder = index,
		})
		wrapper.Parent = invGridHost

		local tile = Art.itemTile(entry.id, { Parent = wrapper, Width = 104, Height = 140 })
		if tile then
			tile.Parent = wrapper
			tile.Position = UDim2.fromOffset(0, 0)
		end

		-- Рамка выбора поверх плитки: у самой плитки свой UIStroke редкости
		local selection = Util.create("Frame", {
			Name = "Selection",
			Size = UDim2.fromScale(1, 1),
			BackgroundColor3 = Theme.Colors.accent,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ZIndex = 3,
		})
		selection.Parent = wrapper
		Theme.corner(selection, Theme.Radius.md)
		local selectionStroke = Theme.stroke(selection, Theme.Colors.accent, 2, 1)

		local pick = Util.create("TextButton", {
			Name = "Pick",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			Text = "",
			AutoButtonColor = false,
			BorderSizePixel = 0,
			ZIndex = 2,
		})
		pick.Parent = wrapper
		pick.MouseButton1Click:Connect(function()
			toggleSelection(entry.u, entry.id)
		end)

		local badge = Util.create("Frame", {
			Name = "Order",
			Size = UDim2.fromOffset(26, 18),
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.new(0.5, 0, 1, -4),
			BackgroundColor3 = Theme.Colors.accent,
			BorderSizePixel = 0,
			Visible = false,
			ZIndex = 4,
		})
		badge.Parent = wrapper
		Theme.corner(badge, Theme.Radius.sm)
		local badgeLabel = Util.label(badge, {
			Text = "",
			Size = UDim2.fromScale(1, 1),
			Align = "Center",
			TextSize = 11,
			Font = Theme.Font.bold,
			ZIndex = 5,
		})

		invNodes[entry.u] = {
			frame = selection,
			stroke = selectionStroke,
			badge = badge,
			badgeLabel = badgeLabel,
		}
	end

	-- Высота сетки считается вручную: плитка 104x140, отступы 6x8, 3 колонки
	local gridRows = math.ceil(shown / 3)
	invGridHost.Size = UDim2.new(1, 0, 0, math.max(0, gridRows * 148 - 8))

	if invCountLabel then
		if #items > INVENTORY_CAP then
			invCountLabel.Text = string.format("%d шт (первые %d)", #items, INVENTORY_CAP)
		else
			invCountLabel.Text = tostring(#items) .. " шт"
		end
	end
	if emptyInvLabel then
		emptyInvLabel.Visible = (#items == 0)
	end
	updateSelectionVisuals()
end

toggleSelection = function(uid, itemId)
	if busy then
		return
	end
	if selectedSet[uid] then
		for index, entry in ipairs(selected) do
			if entry.u == uid then
				table.remove(selected, index)
				break
			end
		end
		selectedSet = {}
		for index, entry in ipairs(selected) do
			selectedSet[entry.u] = index
		end
	else
		if #selected >= MAX_SOURCES then
			Notice.warn("Максимум " .. tostring(MAX_SOURCES) .. " предметов за апгрейд")
			return
		end
		table.insert(selected, { u = uid, id = itemId })
		selectedSet[uid] = #selected
	end
	updateSelectionVisuals()
	autoPickTarget()
	refreshChanceUI()
	rebuildTargets()
end

--------------------------------------------------------------------------------
-- Шанс: автоподбор цели, кнопки, чипы
--------------------------------------------------------------------------------

autoPickTarget = function()
	local src = srcValue()
	if src <= 0 then
		targetId = nil
		return
	end
	local item = Formulas.nearestUpgradeTarget(src, want)
	targetId = item and item.id or nil
end

setWant = function(value, syncInput)
	if busy then
		return
	end
	value = math.clamp(math.floor((tonumber(value) or 1) + 0.5), 1, 90)
	want = value
	if syncInput and wantInput then
		suppressWant = true
		wantInput.Text = tostring(value)
		suppressWant = false
	end
	autoPickTarget()
	refreshChanceUI()
	rebuildTargets()
end

selectTarget = function(itemId)
	if busy or itemId == nil then
		return
	end
	local src = srcValue()
	if not Formulas.upgradeEligible(src, Items.price(itemId)) then
		return
	end
	targetId = itemId
	local value = chanceOf()
	want = math.clamp(math.floor(value * 100 + 0.5), 1, 90)
	if wantInput then
		suppressWant = true
		wantInput.Text = tostring(want)
		suppressWant = false
	end
	refreshChanceUI()
	rebuildTargets()
end

--------------------------------------------------------------------------------
-- Список целей справа
--------------------------------------------------------------------------------

rebuildTargets = function()
	if not targetScroll then
		return
	end
	Util.clear(targetScroll)
	local src = srcValue()
	local shown = 0
	for _, item in ipairs(Items.list) do
		if Formulas.upgradeEligible(src, item.p) then
			shown = shown + 1
			local isTarget = (targetId == item.id)
			local row = Util.create("TextButton", {
				Name = "Target" .. tostring(item.id),
				Size = UDim2.new(1, 0, 0, 38),
				BackgroundColor3 = isTarget and Theme.Colors.surface3 or Theme.Colors.surface2,
				BorderSizePixel = 0,
				AutoButtonColor = false,
				Text = "",
				LayoutOrder = shown,
			})
			row.Parent = targetScroll
			Theme.corner(row, Theme.Radius.sm)
			Theme.stroke(row, isTarget and Theme.Colors.accent or Theme.Colors.lineSoft, isTarget and 2 or 1, isTarget and 0.05 or 0.4)

			local stripe = Util.create("Frame", {
				Size = UDim2.new(0, 3, 1, 0),
				BackgroundColor3 = Theme.rarityColor(item.r),
				BackgroundTransparency = 0.1,
				BorderSizePixel = 0,
			})
			stripe.Parent = row

			local art = Art.itemArt(item.id, UDim2.fromOffset(26, 26), row)
			if art then
				art.Position = UDim2.fromOffset(10, 6)
			end
			Util.label(row, {
				Text = item.n,
				Size = UDim2.new(1, -112, 0, 16),
				Position = UDim2.fromOffset(42, 3),
				TextSize = 12,
				TextColor3 = Theme.Colors.text,
			})
			Util.label(row, {
				Text = Util.money(item.p),
				Size = UDim2.new(1, -112, 0, 14),
				Position = UDim2.fromOffset(42, 20),
				TextSize = 10,
				TextColor3 = Theme.Colors.muted,
			})
			local rowChance = Formulas.upgradeChance(src, item.p)
			Util.label(row, {
				Text = tostring(math.floor(rowChance * 100 + 0.5)) .. "%",
				Size = UDim2.fromOffset(52, 20),
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.new(1, -8, 0.5, 0),
				Align = "Right",
				TextSize = 12,
				Font = Theme.Font.bold,
				TextColor3 = chanceColor(rowChance),
			})
			row.MouseButton1Click:Connect(function()
				selectTarget(item.id)
			end)
		end
	end

	if targetEmptyLabel then
		targetEmptyLabel.Visible = (shown == 0)
		if shown == 0 then
			if src <= 0 then
				targetEmptyLabel.Text = "Сначала выбери предметы-источники слева"
			else
				targetEmptyLabel.Text = "Для этой суммы нет подходящей цели — сумма источников слишком велика"
			end
		end
	end
end

--------------------------------------------------------------------------------
-- Баланс, статистика, кнопка
--------------------------------------------------------------------------------

updateControls = function(state)
	if balanceLabel then
		balanceLabel.Text = "Баланс: " .. Util.money(state and state.coins or 0)
	end
	local stats = (state and state.stats) or {}
	if statsInfo then
		statsInfo.Text = string.format("Апгрейдов: %d · Побед: %d", tonumber(stats.upT) or 0, tonumber(stats.upW) or 0)
	end
	if upgradeButton then
		Util.setEnabled(upgradeButton, (not busy) and #selected > 0 and targetId ~= nil)
	end
end

--------------------------------------------------------------------------------
-- Модалка результата (Notice.modal + свой контент)
--------------------------------------------------------------------------------

showResultModal = function(result)
	local win = result and result.win == true
	local chanceValue = (result and result.chance) or 0
	local rollValue = (result and result.roll) or 0
	local target = nil
	if result and result.targetId then
		target = Items.get(result.targetId)
	end

	local content = Util.column(nil, { Gap = 10, Size = UDim2.new(1, 0, 0, 0) })
	content.Name = "UpgradeContent"

	if win and target then
		local holder = Util.create("Frame", {
			Name = "WinTile",
			Size = UDim2.new(1, 0, 0, 176),
			BackgroundTransparency = 1,
			LayoutOrder = 1,
		})
		holder.Parent = content
		local tile = Art.itemTile(target.id, { Parent = holder, Width = 132, Height = 176, Big = true })
		if tile then
			tile.AnchorPoint = Vector2.new(0.5, 0)
			tile.Position = UDim2.fromScale(0.5, 0)
			tile.Parent = holder
		end
	else
		local burned = (result and result.burned) or {}
		if #burned > 0 then
			local height = math.min(150, math.max(20, #burned * 20))
			local holder = Util.create("Frame", {
				Name = "Burned",
				Size = UDim2.new(1, 0, 0, height),
				BackgroundTransparency = 1,
				LayoutOrder = 1,
			})
			holder.Parent = content
			local burnScroll = Util.scroll(holder, { Size = UDim2.fromScale(1, 1), Padding = 2 })
			for index, itemId in ipairs(burned) do
				local row = Util.create("Frame", {
					Name = "Burned" .. tostring(index),
					Size = UDim2.new(1, 0, 0, 18),
					BackgroundTransparency = 1,
					LayoutOrder = index,
				})
				row.Parent = burnScroll
				Util.label(row, {
					Text = Items.nameOf(itemId),
					Size = UDim2.new(1, -92, 1, 0),
					TextSize = 11,
					TextColor3 = Theme.Colors.textDim,
				})
				Util.label(row, {
					Text = Util.money(Items.price(itemId)),
					Size = UDim2.new(0, 88, 1, 0),
					Position = UDim2.new(1, -88, 0, 0),
					Align = "Right",
					TextSize = 11,
					TextColor3 = Theme.Colors.muted,
				})
			end
		end
	end

	local buttonsRow = Util.row(content, { Gap = 10, LayoutOrder = 2 })
	Util.button(buttonsRow, {
		Text = win and "Забрать" or "Понятно",
		Variant = win and "good" or "ghost",
		Size = UDim2.new(1, 0, 0, 44),
		TextSize = 15,
		OnClick = function()
			Notice.closeModal()
		end,
	})

	local panel = Notice.modal({
		title = win and "Апгрейд удался" or "Не повезло",
		text = string.format(
			"Бросок %d%% · нужно меньше %d%%\nЦель: %s · %s\nИсточники: %s",
			math.floor(rollValue * 100 + 0.5),
			math.floor(chanceValue * 100 + 0.5),
			target and target.n or "?",
			Util.money(result and result.tgtValue or (target and target.p) or 0),
			Util.money(result and result.srcValue or 0)
		),
		content = content,
		dismissible = true,
	})
	-- Заголовок модалки красим по результату
	if panel then
		local title = panel:FindFirstChild("Title")
		if title then
			title.TextColor3 = win and Theme.Colors.good or Theme.Colors.bad
		end
	end
end

--------------------------------------------------------------------------------
-- Апгрейд
--------------------------------------------------------------------------------

doUpgrade = function()
	if busy then
		return
	end
	if #selected == 0 then
		Notice.warn("Выбери хотя бы один предмет-источник")
		return
	end
	if targetId == nil then
		Notice.warn("Выбери цель апгрейда")
		return
	end
	local src = srcValue()
	if src <= 0 then
		Notice.warn("Источники ничего не стоят")
		return
	end
	local uids = {}
	for _, entry in ipairs(selected) do
		table.insert(uids, entry.u)
	end
	local usedChance = chanceOf()

	setBusy(true)
	local ok, result = Store.request("upgrade", { uids = uids, targetId = targetId })
	if not ok then
		setBusy(false)
		return
	end

	-- Бросок уже известен: крутим стрелку от результата (анимация декоративная)
	local animOk, animErr = pcall(function()
		Anim.upgradeArrow(ring, (result and result.roll) or 0, (result and result.chance) or usedChance)
	end)
	if not animOk then
		warn("FortBattle: анимация стрелки апгрейда упала: " .. tostring(animErr))
	end

	selected = {}
	selectedSet = {}
	rebuildInventory()
	autoPickTarget()
	refreshChanceUI()
	rebuildTargets()
	setBusy(false)

	showResultModal(result)
end

--------------------------------------------------------------------------------
-- Сборка страницы
--------------------------------------------------------------------------------

local function buildPage(parent)
	page = Util.create("Frame", {
		Name = "UpgradePage",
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
		Text = "Апгрейд",
		Size = UDim2.new(0, 260, 0, 26),
		TextSize = 22,
		Font = Theme.Font.display,
	})
	Util.label(header, {
		Text = "Объедини предметы и попробуй получить предмет дороже",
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
	Util.list(content, { Padding = 10, Direction = "Horizontal" })

	-- ЛЕВО: инвентарь
	local leftPanel = Util.panel(content, {
		Name = "Inventory",
		Size = UDim2.new(0, 356, 1, 0),
		LayoutOrder = 1,
		Pad = 10,
		BackgroundColor3 = Theme.Colors.surface,
	})
	Util.label(leftPanel, {
		Text = "Инвентарь",
		Size = UDim2.new(1, 0, 0, 22),
		TextSize = 15,
		Font = Theme.Font.bold,
	})
	invCountLabel = Util.label(leftPanel, {
		Text = "0 шт",
		Size = UDim2.new(0, 160, 0, 22),
		Position = UDim2.new(1, -160, 0, 0),
		Align = "Right",
		TextSize = 10,
		TextColor3 = Theme.Colors.muted,
	})

	invScroll = Util.scroll(leftPanel, { Size = UDim2.new(1, 0, 1, -80) })
	invScroll.Position = UDim2.fromOffset(0, 28)
	invGridHost = Util.create("Frame", {
		Name = "InventoryGrid",
		Size = UDim2.new(1, 0, 0, 0),
		BackgroundTransparency = 1,
		LayoutOrder = 1,
	})
	invGridHost.Parent = invScroll
	Util.grid(invGridHost, {
		CellSize = UDim2.fromOffset(104, 140),
		CellPadding = UDim2.fromOffset(6, 8),
		MaxCells = 3,
	})

	emptyInvLabel = Util.label(leftPanel, {
		Text = "Инвентарь пуст — открой кейсы, чтобы получить предметы",
		Size = UDim2.new(1, 0, 0, 70),
		Position = UDim2.fromOffset(0, 44),
		Align = "Center",
		TextSize = 11,
		TextColor3 = Theme.Colors.muted,
		Wrapped = true,
		Visible = false,
	})

	invSummary = Util.label(leftPanel, {
		Text = "Выбрано: 0 · Сумма: 0 FC",
		Size = UDim2.new(1, -120, 0, 26),
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 0, 1, 0),
		TextSize = 11,
		TextColor3 = Theme.Colors.textDim,
	})
	resetButton = Util.button(leftPanel, {
		Text = "Сбросить",
		Variant = "ghost",
		Size = UDim2.fromOffset(110, 26),
		TextSize = 11,
		OnClick = function()
			if busy then
				return
			end
			selected = {}
			selectedSet = {}
			rebuildInventory()
			autoPickTarget()
			refreshChanceUI()
			rebuildTargets()
		end,
	})
	resetButton.AnchorPoint = Vector2.new(1, 1)
	resetButton.Position = UDim2.new(1, 0, 1, 0)

	-- ЦЕНТР: кольцо шанса
	local centerPanel = Util.panel(content, {
		Name = "Chance",
		Size = UDim2.new(0, 300, 1, 0),
		LayoutOrder = 2,
		Pad = 12,
		BackgroundColor3 = Theme.Colors.surface,
	})
	local ringHolder = Util.create("Frame", {
		Name = "RingHolder",
		Size = UDim2.new(1, 0, 0, 244),
		BackgroundTransparency = 1,
	})
	ringHolder.Parent = centerPanel
	ring = Util.create("Frame", {
		Name = "Ring",
		Size = UDim2.fromOffset(208, 208),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundColor3 = Theme.Colors.surface2,
		BorderSizePixel = 0,
	})
	ring.Parent = ringHolder
	Theme.corner(ring, 999)
	ringStroke = Theme.stroke(ring, Theme.Colors.accent, 8, 0.05)

	local glow = Util.create("Frame", {
		Name = "Glow",
		Size = UDim2.fromOffset(230, 230),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundTransparency = 1,
	})
	glow.Parent = ring
	Theme.corner(glow, 999)
	Theme.stroke(glow, Theme.Colors.accent, 2, 0.7)

	-- Стрелка: её крутит Anim.upgradeArrow (ищет ребёнка с именем "Pointer")
	local pointer = Util.create("Frame", {
		Name = "Pointer",
		Size = UDim2.fromOffset(4, 88),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundColor3 = Theme.Colors.text,
		BackgroundTransparency = 0.15,
		BorderSizePixel = 0,
		ZIndex = 3,
	})
	pointer.Parent = ring
	Theme.corner(pointer, 2)

	local knob = Util.create("Frame", {
		Name = "Knob",
		Size = UDim2.fromOffset(18, 18),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundColor3 = Theme.Colors.accent,
		BorderSizePixel = 0,
		ZIndex = 4,
	})
	knob.Parent = ring
	Theme.corner(knob, 999)

	ringPercent = Util.label(ring, {
		Text = "0%",
		Size = UDim2.new(0, 180, 0, 44),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, 46),
		Align = "Center",
		TextSize = 40,
		Font = Theme.Font.display,
		TextColor3 = Theme.Colors.muted,
		ZIndex = 5,
	})
	chanceName = Util.label(ring, {
		Text = "Цель не выбрана",
		Size = UDim2.new(0, 196, 0, 18),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, 82),
		Align = "Center",
		TextSize = 11,
		TextColor3 = Theme.Colors.muted,
		ZIndex = 5,
	})

	Util.label(centerPanel, {
		Text = "Нужный шанс",
		Size = UDim2.new(1, 0, 0, 16),
		Position = UDim2.fromOffset(0, 250),
		TextSize = 11,
		TextColor3 = Theme.Colors.muted,
	})
	wantInput = Util.textInput(centerPanel, {
		Numeric = true,
		Text = tostring(want),
		Size = UDim2.fromOffset(64, 32),
		TextSize = 13,
		OnChanged = function(text)
			if suppressWant then
				return
			end
			local parsed = tonumber(text)
			if not parsed then
				return
			end
			want = math.clamp(math.floor(parsed), 1, 90)
			autoPickTarget()
			refreshChanceUI()
			rebuildTargets()
		end,
	})
	wantInput.Position = UDim2.fromOffset(0, 268)
	Util.button(centerPanel, {
		Text = "−",
		Variant = "dark",
		Size = UDim2.fromOffset(32, 32),
		TextSize = 18,
		OnClick = function()
			setWant(want - 1, true)
		end,
	}).Position = UDim2.fromOffset(72, 268)
	Util.button(centerPanel, {
		Text = "+",
		Variant = "dark",
		Size = UDim2.fromOffset(32, 32),
		TextSize = 16,
		OnClick = function()
			setWant(want + 1, true)
		end,
	}).Position = UDim2.fromOffset(110, 268)
	Util.label(centerPanel, {
		Text = "1…90%",
		Size = UDim2.new(0, 120, 0, 32),
		Position = UDim2.fromOffset(150, 268),
		TextSize = 10,
		TextColor3 = Theme.Colors.muted,
	})

	local chipsRow = Util.create("Frame", {
		Name = "Chips",
		Size = UDim2.new(1, 0, 0, 30),
		Position = UDim2.fromOffset(0, 306),
		BackgroundTransparency = 1,
	})
	chipsRow.Parent = centerPanel
	Util.list(chipsRow, { Padding = 5, Direction = "Horizontal" })
	for index, value in ipairs({ 1, 5, 10, 25, 50, 75 }) do
		local chip = Util.chip(chipsRow, {
			Text = tostring(value),
			LayoutOrder = index,
			OnClick = function()
				setWant(value, true)
			end,
		})
		table.insert(wantChips, chip)
	end

	targetInfo = Util.label(centerPanel, {
		Text = "Выбери предметы-источники слева",
		Size = UDim2.new(1, 0, 0, 34),
		Position = UDim2.fromOffset(0, 344),
		TextSize = 11,
		TextColor3 = Theme.Colors.muted,
		Wrapped = true,
	})
	sourcesInfo = Util.label(centerPanel, {
		Text = "Источники: 0 · 0 FC",
		Size = UDim2.new(1, 0, 0, 16),
		Position = UDim2.fromOffset(0, 382),
		TextSize = 11,
		TextColor3 = Theme.Colors.muted,
	})
	statsInfo = Util.label(centerPanel, {
		Text = "Апгрейдов: 0 · Побед: 0",
		Size = UDim2.new(1, 0, 0, 16),
		Position = UDim2.fromOffset(0, 400),
		TextSize = 10,
		TextColor3 = Theme.Colors.muted,
	})

	upgradeButton = Util.button(centerPanel, {
		Text = "Улучшить",
		Variant = "primary",
		Size = UDim2.new(1, 0, 0, 50),
		TextSize = 17,
		Font = Theme.Font.display,
		OnClick = function()
			doUpgrade()
		end,
	})
	upgradeButton.AnchorPoint = Vector2.new(0, 1)
	upgradeButton.Position = UDim2.new(0, 0, 1, 0)

	-- ПРАВО: список целей
	local rightPanel = Util.panel(content, {
		Name = "Targets",
		Size = UDim2.new(1, -676, 1, 0),
		LayoutOrder = 3,
		Pad = 10,
		BackgroundColor3 = Theme.Colors.surface,
	})
	Util.label(rightPanel, {
		Text = "Цель",
		Size = UDim2.new(1, 0, 0, 20),
		TextSize = 15,
		Font = Theme.Font.bold,
	})
	Util.label(rightPanel, {
		Text = "Только предметы дороже источников",
		Size = UDim2.new(1, 0, 0, 16),
		Position = UDim2.fromOffset(0, 21),
		TextSize = 10,
		TextColor3 = Theme.Colors.muted,
	})
	targetScroll = Util.scroll(rightPanel, { Size = UDim2.new(1, 0, 1, -44), Padding = 6 })
	targetScroll.Position = UDim2.fromOffset(0, 42)
	targetEmptyLabel = Util.label(rightPanel, {
		Text = "Сначала выбери предметы-источники слева",
		Size = UDim2.new(1, 0, 0, 60),
		Position = UDim2.fromOffset(0, 56),
		Align = "Center",
		TextSize = 11,
		TextColor3 = Theme.Colors.muted,
		Wrapped = true,
		Visible = false,
	})
end

--------------------------------------------------------------------------------
-- Контракт экрана
--------------------------------------------------------------------------------

function Screen.create(parent, api)
	buildPage(parent)
	local state = Store.state()
	lastState = state
	invSignature = inventorySignature(state)
	rebuildInventory()
	autoPickTarget()
	refreshChanceUI()
	rebuildTargets()
	updateControls(state)
	return page
end

function Screen.render(state, feed)
	if not page then
		return
	end
	lastState = state
	local signature = inventorySignature(state)
	if signature ~= invSignature then
		invSignature = signature
		rebuildInventory()
		autoPickTarget()
		refreshChanceUI()
		rebuildTargets()
	end
	updateControls(state)
end

function Screen.onHide()
	Notice.closeModal()
end

return Screen
