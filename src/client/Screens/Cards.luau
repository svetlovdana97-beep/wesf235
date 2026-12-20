--!nonstrict
-- Экран «Карточки»: 5 карточек рубашкой вверх, приз сразу на баланс.
-- Выбор и приз считает сервер, клиент только показывает раздачу.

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
	id = "cards",
	title = "Карточки",
	order = 8,
	page = nil,
}

local CARD_W, CARD_H = 150, 210
local CARDS = 5

local S = {
	api = nil,
	phase = "idle", -- idle | running | result
	result = nil,
	cards = {},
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

local function setVisible(inst, visible)
	if inst and inst.Visible ~= visible then
		inst.Visible = visible
	end
end

local function updateAction()
	if not S.ui.actionBtn then
		return
	end
	if S.phase == "result" then
		setText(S.ui.actionBtn, "Новая раздача")
		setEnabled(S.ui.actionBtn, true)
	else
		setText(S.ui.actionBtn, "Выбери карточку")
		setEnabled(S.ui.actionBtn, false)
	end
end

local function setCardsEnabled(value)
	for _, card in ipairs(S.cards) do
		Util.setEnabled(card.instance, value)
	end
end

local function resetBoard()
	S.phase = "idle"
	S.result = nil
	setCardsEnabled(true)
	for _, card in ipairs(S.cards) do
		setVisible(card.back, true)
		setVisible(card.front, false)
		Util.clear(card.front)
		card.stroke.Color = Theme.Colors.line
		card.stroke.Thickness = 2
		card.stroke.Transparency = 0.2
		card.instance.BackgroundColor3 = Theme.Colors.surface2
	end
	setText(S.ui.resultLabel, "Нажми на любую карточку")
	S.ui.resultLabel.TextColor3 = Theme.Colors.textDim
	setText(S.ui.resultSub, "")
	updateAction()
end

local function showFace(index, itemId, picked, prize)
	local card = S.cards[index]
	if not card then
		return
	end
	Util.clear(card.front)

	local tile = Art.itemTile(itemId, { Width = CARD_W - 16, Height = CARD_H - 16, ShowName = false, ShowPrice = false })
	if tile then
		tile.Position = UDim2.fromOffset(8, 8)
		tile.Parent = card.front
	end

	if picked then
		card.stroke.Color = Theme.Colors.accent
		card.stroke.Thickness = 3
		card.stroke.Transparency = 0
		card.instance.BackgroundColor3 = Theme.Colors.surface3
		local badge = Util.badge(card.front, { Text = "Твой выбор", Color = Theme.Colors.accent })
		badge.Position = UDim2.fromOffset(6, 6)
		badge.ZIndex = 5
		local priceLabel = Util.label(card.front, {
			Text = prize and prize > 0 and ("+" .. Util.money(prize)) or "пусто",
			Size = UDim2.new(1, -16, 0, 24),
			Position = UDim2.fromOffset(8, CARD_H - 34),
			Align = "Center",
			TextSize = 14,
			Font = Theme.Font.bold,
			TextColor3 = (prize and prize > 0) and Theme.Colors.good or Theme.Colors.bad,
			ZIndex = 5,
		})
		priceLabel.BackgroundColor3 = Theme.Colors.bgDeep
		priceLabel.BackgroundTransparency = 0.15
		Theme.corner(priceLabel, Theme.Radius.sm)
	end

	setVisible(card.back, false)
	setVisible(card.front, true)
	Anim.pop(card.instance)
end

local function showResult(result)
	local prize = tonumber(result.prize) or 0
	local picked = tonumber(result.picked) or 1
	local items = result.items or {}
	local pickedItem = items[picked]
	local pickedName = pickedItem and Items.nameOf(pickedItem) or "?"

	if prize > 0 then
		setText(S.ui.resultLabel, "Приз: +" .. Util.money(prize))
		S.ui.resultLabel.TextColor3 = Theme.Colors.good
		setText(S.ui.resultSub, string.format("Карточка %d: %s", picked, pickedName))
		Anim.burst(S.page, Theme.Colors.gold, 16)
	else
		setText(S.ui.resultLabel, "Пусто / не повезло")
		S.ui.resultLabel.TextColor3 = Theme.Colors.bad
		setText(S.ui.resultSub, string.format("Карточка %d была без приза", picked))
		Anim.shake(S.ui.resultLabel)
	end
	S.phase = "result"
	updateAction()
end

local function reveal(result)
	local items = result.items or {}
	local picked = tonumber(result.picked) or 1
	for index = 1, CARDS do
		task.delay((index - 1) * 0.09, function()
			if S.phase ~= "running" then
				return
			end
			showFace(index, items[index] or 0, index == picked, result.prize)
		end)
	end
	task.delay(CARDS * 0.09 + 0.12, function()
		if S.phase ~= "running" then
			return
		end
		showResult(result)
	end)
end

local function deal(pick)
	if S.phase ~= "idle" then
		return
	end
	if Store.state() == nil then
		Notice.error("Профиль ещё загружается")
		return
	end
	local price = Config.CardPrice or 30
	if (Store.coins() or 0) < price then
		Notice.error("Не хватает FC")
		return
	end

	S.phase = "running"
	updateAction()
	setCardsEnabled(false)
	setText(S.ui.resultLabel, "Раздача…")
	S.ui.resultLabel.TextColor3 = Theme.Colors.textDim
	setText(S.ui.resultSub, "")

	local ok, result = Store.request("cardDeal", { pick = pick })
	setCardsEnabled(true)
	if not ok then
		S.phase = "idle"
		setText(S.ui.resultLabel, "Нажми на любую карточку")
		updateAction()
		return
	end
	S.result = result
	reveal(result)
end

--------------------------------------------------------------------------------
-- Вёрстка
--------------------------------------------------------------------------------

local function buildCards(page)
	local row = Util.create("Frame", {
		Name = "CardsRow",
		Size = UDim2.fromOffset(CARDS * CARD_W + (CARDS - 1) * 14, CARD_H),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 96),
		BackgroundTransparency = 1,
	})
	Util.list(row, { Direction = "Horizontal", Padding = 14 })
	row.Parent = page

	S.cards = {}
	for index = 1, CARDS do
		local card = Util.create("TextButton", {
			Name = "Card" .. tostring(index),
			Size = UDim2.fromOffset(CARD_W, CARD_H),
			BackgroundColor3 = Theme.Colors.surface2,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Text = "",
			LayoutOrder = index,
		})
		Theme.corner(card, Theme.Radius.lg)
		local stroke = Theme.stroke(card, Theme.Colors.line, 2, 0.2)
		card.Parent = row

		local back = Util.create("Frame", {
			Name = "Back",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			ZIndex = 1,
		})
		Theme.gradient(back, Theme.Colors.surface3, Theme.Colors.surface)
		Theme.corner(back, Theme.Radius.lg)
		back.Parent = card
		Util.label(back, {
			Text = "?",
			Size = UDim2.new(1, 0, 0, 80),
			Position = UDim2.new(0, 0, 0.5, -58),
			Align = "Center",
			TextSize = 62,
			Font = Theme.Font.display,
			TextColor3 = Theme.Colors.accent,
		})
		Util.label(back, {
			Text = "FortBattle",
			Size = UDim2.new(1, 0, 0, 22),
			Position = UDim2.new(0, 0, 0.5, 34),
			Align = "Center",
			TextSize = 13,
			Font = Theme.Font.bold,
			TextColor3 = Theme.Colors.textDim,
		})

		local front = Util.create("Frame", {
			Name = "Front",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			Visible = false,
			ZIndex = 2,
		})
		front.Parent = card

		S.cards[index] = {
			instance = card,
			back = back,
			front = front,
			stroke = stroke,
		}

		card.MouseButton1Click:Connect(function()
			if S.phase == "idle" then
				deal(index)
			end
		end)
	end
end

--------------------------------------------------------------------------------
-- Контракт экрана
--------------------------------------------------------------------------------

function Screen.create(parent, api)
	S.api = api
	S.ui = {}
	S.phase = "idle"
	S.result = nil
	S.cards = {}

	local page = Util.create("Frame", {
		Name = "CardsPage",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
	})
	S.page = page

	local head = Util.heading(page, {
		Title = "Карточки",
		Subtitle = "Пять карточек: за раздачу платишь фиксированно, приз сразу на баланс",
	})
	head.Position = UDim2.fromOffset(0, 0)
	head.Size = UDim2.new(1, 0, 0, 54)

	S.ui.infoLabel = Util.label(page, {
		Text = string.format("Раздача стоит %s", Util.money(Config.CardPrice or 30)),
		Size = UDim2.new(1, 0, 0, 24),
		Position = UDim2.fromOffset(0, 60),
		Align = "Center",
		TextSize = 14,
		Font = Theme.Font.bold,
		TextColor3 = Theme.Colors.gold,
	})

	buildCards(page)

	S.ui.resultLabel = Util.label(page, {
		Text = "Нажми на любую карточку",
		Size = UDim2.new(1, 0, 0, 36),
		Position = UDim2.fromOffset(0, 340),
		Align = "Center",
		TextSize = 24,
		Font = Theme.Font.display,
		TextColor3 = Theme.Colors.textDim,
	})
	S.ui.resultSub = Util.label(page, {
		Text = "",
		Size = UDim2.new(1, 0, 0, 22),
		Position = UDim2.fromOffset(0, 378),
		Align = "Center",
		TextSize = 13,
		TextColor3 = Theme.Colors.textDim,
	})
	S.ui.actionBtn = Util.button(page, {
		Text = "Выбери карточку",
		Size = UDim2.fromOffset(280, 48),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 418),
		Enabled = false,
		OnClick = function()
			if S.phase == "result" then
				resetBoard()
			end
		end,
	})

	Util.label(page, {
		Text = "Приз начисляется сразу в FC, предмет в инвентарь не попадает. Цена раздачи списывается сервером.",
		Size = UDim2.new(1, 0, 0, 36),
		Position = UDim2.fromOffset(0, 480),
		Align = "Center",
		TextSize = 12,
		TextColor3 = Theme.Colors.muted,
		Wrapped = true,
	})

	page.Parent = parent
	resetBoard()
	return page
end

function Screen.render(state, feed)
	if not S.page then
		return
	end
	local coins = state and state.coins or 0
	setText(S.ui.infoLabel, string.format(
		"Раздача стоит %s · баланс: %s",
		Util.money(Config.CardPrice or 30),
		Util.money(coins)
	))
	if state == nil then
		setText(S.ui.resultSub, "Загрузка профиля…")
		return
	end
	updateAction()
end

return Screen
