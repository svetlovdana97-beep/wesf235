--!nonstrict
-- Экран «Контракты»: сдаём 3–10 предметов и получаем один предмет
-- с ценой около суммы × коэффициент. Всё считает сервер.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("FortBattle")
local Config = require(Shared:WaitForChild("Config"))
local Items = require(Shared:WaitForChild("Items"))

local Theme = require(script.Parent.Parent.Ui.Theme)
local Util = require(script.Parent.Parent.Ui.Util)
local Art = require(script.Parent.Parent.Ui.Art)
local Anim = require(script.Parent.Parent.Anim)
local Store = require(script.Parent.Parent.Store)
local Notice = require(script.Parent.Parent.Ui.Notice)

local Screen = {
	id = "contracts",
	title = "Контракты",
	order = 6,
	page = nil,
}

local MIN_ITEMS = Config.Limits.ContractMin or 3
local MAX_ITEMS = Config.Limits.ContractMax or 10

local S = {
	api = nil,
	selected = {}, -- uid -> true
	selectedCount = 0,
	tiles = {}, -- uid -> {holder, stroke, badge}
	invSig = "",
	busy = false,
	ui = {},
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

local function selectedUids()
	local uids = {}
	for uid in pairs(S.selected) do
		table.insert(uids, uid)
	end
	table.sort(uids)
	return uids
end

local function selectedSum()
	local sum = 0
	for uid in pairs(S.selected) do
		local entry = S.byUid and S.byUid[uid]
		if entry then
			sum = sum + (Items.price(entry.id) or 0)
		end
	end
	return sum
end

local function inventorySignature(inv)
	local sum = 0
	for _, entry in ipairs(inv) do
		sum = sum + (Items.price(entry.id) or 0)
	end
	return string.format("%d|%d|%d|%d", #inv, sum, inv[1] and inv[1].u or 0, inv[#inv] and inv[#inv].u or 0)
end

local function pruneSelection()
	for uid in pairs(S.selected) do
		if not S.byUid or not S.byUid[uid] then
			S.selected[uid] = nil
		end
	end
	S.selectedCount = 0
	for _ in pairs(S.selected) do
		S.selectedCount = S.selectedCount + 1
	end
end

local function updateSummary()
	local count = S.selectedCount
	local sum = selectedSum()
	setText(S.ui.countLabel, string.format("Выбрано: %d из %d…%d", count, MIN_ITEMS, MAX_ITEMS))
	setText(S.ui.sumLabel, "Сумма: " .. Util.money(sum))
	setText(S.ui.rangeLabel, string.format(
		"Ожидаемая цена: %s – %s",
		Util.money(math.floor(sum * 0.45)),
		Util.money(math.ceil(sum * 1.45))
	))
	setText(S.ui.signBtn, string.format("Подписать контракт (%d/%d)", count, MIN_ITEMS))
	setEnabled(S.ui.signBtn, not S.busy and count >= MIN_ITEMS and count <= MAX_ITEMS)
	local hintColor = (count >= MIN_ITEMS) and Theme.Colors.good or Theme.Colors.muted
	setText(S.ui.countLabel, string.format("Выбрано: %d из %d…%d", count, MIN_ITEMS, MAX_ITEMS))
	S.ui.countLabel.TextColor3 = hintColor
end

local function updateTile(uid)
	local refs = S.tiles[uid]
	if not refs then
		return
	end
	local picked = S.selected[uid] == true
	if refs.stroke then
		refs.stroke.Color = picked and Theme.Colors.accent or Theme.Colors.lineSoft
		refs.stroke.Thickness = picked and 2 or 1
		refs.stroke.Transparency = picked and 0 or 0.3
	end
	if refs.badge then
		refs.badge.Visible = picked
	end
	if refs.holder then
		refs.holder.BackgroundTransparency = picked and 0.75 or 1
		refs.holder.BackgroundColor3 = Theme.Colors.accentSoft
	end
end

local function updateAllTiles()
	for uid in pairs(S.tiles) do
		updateTile(uid)
	end
end

local function toggle(uid)
	if S.busy then
		return
	end
	if S.selected[uid] then
		S.selected[uid] = nil
		S.selectedCount = math.max(0, S.selectedCount - 1)
	else
		if S.selectedCount >= MAX_ITEMS then
			Notice.error(string.format("Не больше %d предметов", MAX_ITEMS))
			return
		end
		S.selected[uid] = true
		S.selectedCount = S.selectedCount + 1
	end
	updateTile(uid)
	updateSummary()
end

--------------------------------------------------------------------------------
-- Инвентарь
--------------------------------------------------------------------------------

local function buildInventory(inv)
	local scroll = S.ui.invScroll
	if not scroll then
		return
	end
	Util.clear(scroll)
	S.tiles = {}
	S.byUid = {}

	local rows = math.ceil(#inv / 4)
	local holderHeight = rows * 186
	if #inv == 0 then
		Util.empty(scroll, "Инвентарь пуст. Открой кейс, чтобы было что сдавать в контракт.")
		S.invSig = inventorySignature(inv)
		updateSummary()
		return
	end

	local gridFrame = Util.create("Frame", {
		Name = "Grid",
		Size = UDim2.new(1, 0, 0, math.max(186, holderHeight)),
		BackgroundTransparency = 1,
		LayoutOrder = 1,
	})
	Util.grid(gridFrame, {
		CellSize = UDim2.fromOffset(132, 176),
		CellPadding = UDim2.fromOffset(10, 10),
		MaxCells = 4,
	})
	gridFrame.Parent = scroll

	for index, entry in ipairs(inv) do
		S.byUid[entry.u] = entry
		local holder = Util.create("Frame", {
			Name = "Item" .. tostring(entry.u),
			Size = UDim2.fromOffset(132, 176),
			BackgroundColor3 = Theme.Colors.accentSoft,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ClipsDescendants = false,
			LayoutOrder = index,
		})
		Theme.corner(holder, Theme.Radius.lg)
		holder.Parent = gridFrame

		local tile = Art.itemTile(entry.id, { Width = 132, Height = 176, LayoutOrder = 1 })
		if tile then
			tile.Parent = holder
		end

		local overlay = Util.create("TextButton", {
			Name = "Pick",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Text = "",
			AutoButtonColor = false,
			ZIndex = 2,
		})
		overlay.Parent = holder
		overlay.MouseButton1Click:Connect(function()
			toggle(entry.u)
		end)

		local badge = Util.create("TextLabel", {
			Name = "Check",
			Size = UDim2.fromOffset(24, 24),
			Position = UDim2.new(1, -28, 0, 4),
			BackgroundColor3 = Theme.Colors.accent,
			Text = "✓",
			TextColor3 = Color3.fromRGB(255, 255, 255),
			TextSize = 14,
			Font = Theme.Font.bold,
			BorderSizePixel = 0,
			Visible = false,
			ZIndex = 3,
		})
		Theme.corner(badge, Theme.Radius.pill)
		badge.Parent = holder

		S.tiles[entry.u] = {
			holder = holder,
			stroke = tile and tile:FindFirstChildOfClass("UIStroke") or nil,
			badge = badge,
		}
	end

	S.invSig = inventorySignature(inv)
	updateAllTiles()
	updateSummary()
end

--------------------------------------------------------------------------------
-- Модалка результата
--------------------------------------------------------------------------------

local function hideModal()
	if S.ui.modal then
		S.ui.modal.Visible = false
	end
end

local function showResult(result)
	result = result or {}
	local factor = tonumber(result.factor) or 1
	local rewardId = tonumber(result.rewardId)
	local item = rewardId and Items.get(rewardId) or nil
	local value = tonumber(result.value) or (item and item.p or 0)

	setText(S.ui.modalFactor, string.format("×%.2f", factor))
	setText(S.ui.modalTarget, "Цель: " .. Util.money(result.targetValue or 0))
	setText(S.ui.modalValue, string.format(
		"Награда: %s · %s",
		item and item.n or "неизвестно",
		Util.money(value)
	))
	-- Сервер присылает burned как список id сгоревших предметов
	local burnedValue = 0
	local burnedCount = tonumber(result.count) or 0
	if type(result.burned) == "table" then
		burnedCount = #result.burned
		for _, itemId in ipairs(result.burned) do
			burnedValue = burnedValue + (Items.price(itemId) or 0)
		end
	else
		burnedValue = tonumber(result.burned) or 0
	end
	setText(S.ui.modalBurned, string.format(
		"Сгорело предметов: %d · сумма %s",
		burnedCount,
		Util.money(burnedValue)
	))

	local holder = S.ui.modalItem
	if holder then
		Util.clear(holder)
		if item then
			local tile = Art.itemTile(item.id, { Width = 150, Height = 200, Big = true, Parent = holder })
			if tile then
				tile.Position = UDim2.fromOffset(0, 0)
				tile.Parent = holder
			end
			local rarity = Theme.rarityColor(item.r)
			local stroke = holder:FindFirstChildOfClass("UIStroke")
			if stroke then
				stroke.Color = rarity
			end
		else
			Util.label(holder, { Text = "?", Size = UDim2.fromScale(1, 1), Align = "Center", TextSize = 48 })
		end
	end

	S.ui.modal.Visible = true
	Anim.pop(S.ui.modalBox)
	Anim.burst(S.ui.modalBox, Theme.Colors.accent, 12)
end

--------------------------------------------------------------------------------
-- Вёрстка
--------------------------------------------------------------------------------

local function buildInventoryPanel(page)
	local panel = Util.panel(page, {
		Size = UDim2.fromOffset(636, 526),
		Position = UDim2.fromOffset(0, 62),
	})
	S.ui.invPanel = panel

	Util.label(panel, {
		Text = "Инвентарь",
		Size = UDim2.new(1, -180, 0, 24),
		Position = UDim2.fromOffset(14, 12),
		TextSize = 16,
		Font = Theme.Font.bold,
	})
	S.ui.invCount = Util.label(panel, {
		Text = "",
		Size = UDim2.fromOffset(180, 24),
		Position = UDim2.new(1, -194, 0, 12),
		Align = "Right",
		TextSize = 12,
		TextColor3 = Theme.Colors.muted,
	})

	local scroll = Util.scroll(panel, {
		Size = UDim2.new(1, -28, 1, -52),
		Position = UDim2.fromOffset(14, 40),
		Padding = 6,
	})
	S.ui.invScroll = scroll
end

local function buildSummaryPanel(page)
	local panel = Util.panel(page, {
		Size = UDim2.fromOffset(302, 526),
		Position = UDim2.fromOffset(646, 62),
		List = { Padding = 10 },
		Pad = 16,
	})
	S.ui.summary = panel

	Util.label(panel, {
		Text = "Контракт",
		Size = UDim2.new(1, 0, 0, 26),
		TextSize = 18,
		Font = Theme.Font.display,
		LayoutOrder = 1,
	})
	Util.separator(panel, { LayoutOrder = 2 })

	S.ui.countLabel = Util.label(panel, {
		Text = string.format("Выбрано: 0 из %d…%d", MIN_ITEMS, MAX_ITEMS),
		Size = UDim2.new(1, 0, 0, 20),
		TextSize = 13,
		Font = Theme.Font.bold,
		LayoutOrder = 3,
	})
	S.ui.sumLabel = Util.label(panel, {
		Text = "Сумма: 0 FC",
		Size = UDim2.new(1, 0, 0, 22),
		TextSize = 15,
		Font = Theme.Font.bold,
		TextColor3 = Theme.Colors.gold,
		LayoutOrder = 4,
	})
	S.ui.rangeLabel = Util.label(panel, {
		Text = "Ожидаемая цена: 0 – 0 FC",
		Size = UDim2.new(1, 0, 0, 20),
		TextSize = 12,
		TextColor3 = Theme.Colors.textDim,
		Wrapped = true,
		LayoutOrder = 5,
	})
	Util.label(panel, {
		Text = "Сервер подберёт предмет с ценой около суммы × коэффициент 0.45…1.45. Все сданные предметы сгорают.",
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		TextSize = 11,
		TextColor3 = Theme.Colors.muted,
		Wrapped = true,
		LayoutOrder = 6,
	})
	Util.separator(panel, { LayoutOrder = 7 })

	S.ui.signBtn = Util.button(panel, {
		Text = "Подписать контракт",
		Size = UDim2.new(1, 0, 0, 46),
		LayoutOrder = 8,
		Enabled = false,
		OnClick = function()
			Screen.sign()
		end,
	})
	S.ui.resetBtn = Util.button(panel, {
		Text = "Сбросить выбор",
		Variant = "ghost",
		Size = UDim2.new(1, 0, 0, 34),
		LayoutOrder = 9,
		OnClick = function()
			S.selected = {}
			S.selectedCount = 0
			updateAllTiles()
			updateSummary()
		end,
	})
end

local function buildModal(page)
	local modal = Util.create("Frame", {
		Name = "ContractModal",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromRGB(4, 3, 12),
		BackgroundTransparency = 0.35,
		BorderSizePixel = 0,
		Visible = false,
		Active = true,
		ZIndex = 20,
	})
	modal.Parent = page
	S.ui.modal = modal

	local box = Util.panel(modal, {
		Size = UDim2.fromOffset(430, 430),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundColor3 = Theme.Colors.surface2,
		Pad = 16,
	})
	S.ui.modalBox = box

	Util.label(box, {
		Text = "Контракт подписан",
		Size = UDim2.new(1, 0, 0, 26),
		Align = "Center",
		TextSize = 18,
		Font = Theme.Font.display,
	})
	S.ui.modalFactor = Util.label(box, {
		Text = "×1.00",
		Size = UDim2.new(1, 0, 0, 34),
		Position = UDim2.fromOffset(0, 30),
		Align = "Center",
		TextSize = 26,
		Font = Theme.Font.display,
		TextColor3 = Theme.Colors.gold,
	})
	S.ui.modalTarget = Util.label(box, {
		Text = "Цель: 0 FC",
		Size = UDim2.new(1, 0, 0, 18),
		Position = UDim2.fromOffset(0, 66),
		Align = "Center",
		TextSize = 12,
		TextColor3 = Theme.Colors.muted,
	})

	local itemHolder = Util.create("Frame", {
		Name = "Reward",
		Size = UDim2.fromOffset(150, 200),
		Position = UDim2.fromOffset(140, 92),
		BackgroundTransparency = 1,
	})
	itemHolder.Parent = box
	S.ui.modalItem = itemHolder

	S.ui.modalValue = Util.label(box, {
		Text = "",
		Size = UDim2.new(1, 0, 0, 20),
		Position = UDim2.fromOffset(0, 300),
		Align = "Center",
		TextSize = 13,
		Font = Theme.Font.bold,
	})
	S.ui.modalBurned = Util.label(box, {
		Text = "",
		Size = UDim2.new(1, 0, 0, 18),
		Position = UDim2.fromOffset(0, 322),
		Align = "Center",
		TextSize = 11,
		TextColor3 = Theme.Colors.muted,
	})
	Util.button(box, {
		Text = "Забрать",
		Variant = "good",
		Size = UDim2.new(1, 0, 0, 44),
		Position = UDim2.fromOffset(0, 352),
		OnClick = function()
			hideModal()
		end,
	})
end

--------------------------------------------------------------------------------
-- Действие
--------------------------------------------------------------------------------

function Screen.sign()
	if S.busy then
		return
	end
	local uids = selectedUids()
	if #uids < MIN_ITEMS then
		Notice.error(string.format("Нужно выбрать минимум %d предмета", MIN_ITEMS))
		return
	end
	if #uids > MAX_ITEMS then
		Notice.error(string.format("Не больше %d предметов", MAX_ITEMS))
		return
	end
	if Store.state() == nil then
		Notice.error("Профиль ещё загружается")
		return
	end

	S.busy = true
	setEnabled(S.ui.signBtn, false)
	setEnabled(S.ui.resetBtn, false)
	local ok, result = Store.request("contract", { uids = uids })
	S.busy = false
	setEnabled(S.ui.resetBtn, true)

	if not ok then
		updateSummary()
		return
	end

	S.selected = {}
	S.selectedCount = 0
	updateAllTiles()
	updateSummary()
	showResult(result)
	task.delay(0.1, function()
		Screen.render(Store.state(), Store.feed())
	end)
end

--------------------------------------------------------------------------------
-- Контракт экрана
--------------------------------------------------------------------------------

function Screen.create(parent, api)
	S.api = api
	S.selected = {}
	S.selectedCount = 0
	S.tiles = {}
	S.busy = false
	S.ui = {}

	local page = Util.create("Frame", {
		Name = "ContractsPage",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
	})
	S.page = page

	local head = Util.heading(page, {
		Title = "Контракты",
		Subtitle = "Сдай 3–10 предметов и получи один, но дороже за счёт коэффициента",
	})
	head.Position = UDim2.fromOffset(0, 0)
	head.Size = UDim2.new(1, 0, 0, 54)

	buildInventoryPanel(page)
	buildSummaryPanel(page)
	buildModal(page)

	page.Parent = parent
	return page
end

function Screen.render(state, feed)
	if not S.page then
		return
	end
	if state == nil then
		setText(S.ui.invCount, "Загрузка…")
		return
	end

	local inv = Store.inventory() or {}
	local signature = inventorySignature(inv)
	if signature ~= S.invSig then
		buildInventory(inv)
		pruneSelection()
		updateAllTiles()
	end
	-- снапшот мог измениться без смены сигнатуры (например, продажа и дроп)
	if next(S.byUid or {}) == nil and #inv > 0 then
		buildInventory(inv)
	end

	local totalValue = 0
	for _, entry in ipairs(inv) do
		totalValue = totalValue + (Items.price(entry.id) or 0)
	end
	setText(S.ui.invCount, string.format("Предметов: %d · %s", #inv, Util.money(totalValue)))
	updateSummary()
end

return Screen
