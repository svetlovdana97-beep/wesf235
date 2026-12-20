--!nonstrict
-- Экран «Баттлы»: дуэль с ботом по выбранному кейсу.
-- Клиент только рисует: результат раундов и экономику считает сервер.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("FortBattle")
local Config = require(Shared:WaitForChild("Config"))
local Cases = require(Shared:WaitForChild("Cases"))
local Formulas = require(Shared:WaitForChild("Formulas"))

local Theme = require(script.Parent.Parent.Ui.Theme)
local Util = require(script.Parent.Parent.Ui.Util)
local Art = require(script.Parent.Parent.Ui.Art)
local Anim = require(script.Parent.Parent.Anim)
local Store = require(script.Parent.Parent.Store)
local Notice = require(script.Parent.Parent.Ui.Notice)

local Screen = {
	id = "battles",
	title = "Баттлы",
	order = 5,
	page = nil,
}

-- Внутреннее состояние экрана (не экономика: только выбор и визуал)
local S = {
	api = nil,
	caseId = nil,
	rounds = 1,
	busy = false,
	last = nil,
	ui = {},
}

--------------------------------------------------------------------------------
-- Мелкие помощники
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

local function activeCases()
	return Cases.activePaid()
end

local function caseDef(caseId)
	return Cases.get(caseId)
end

local function firstCaseId()
	local list = activeCases()
	return list[1] and list[1].id or nil
end

local function cost()
	local case = caseDef(S.caseId)
	if not case then
		return 0
	end
	return (case.p or 0) * S.rounds
end

local function sumPrices(ids)
	local sum = 0
	for _, itemId in ipairs(ids or {}) do
		sum = sum + (Store.itemPrice(itemId) or 0)
	end
	return sum
end

-- Плитки предметов в ленте арены. Внутренний ряд изолирует нашу вёрстку
-- от разметки, которую мог оставить Anim внутри контейнера.
local function fillStrip(container, itemIds)
	if not container then
		return
	end
	Util.clear(container)
	local ids = itemIds or {}
	if #ids == 0 then
		Util.label(container, {
			Text = "—",
			Size = UDim2.fromScale(1, 1),
			Align = "Center",
			TextColor3 = Theme.Colors.muted,
			TextSize = 18,
			LayoutOrder = 1,
		})
		return
	end
	local row = Util.create("Frame", {
		Name = "Tiles",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
	})
	Util.list(row, {
		Direction = "Horizontal",
		Padding = 6,
		Align = Enum.HorizontalAlignment.Center,
		VerticalAlign = Enum.VerticalAlignment.Center,
	})
	row.Parent = container
	for index, itemId in ipairs(ids) do
		local tile = Art.itemTile(itemId, {
			Width = 80,
			Height = 110,
			ShowName = false,
			ShowPrice = false,
			LayoutOrder = index,
		})
		if tile then
			tile.Parent = row
		end
	end
end

local function clearStrip(container)
	if container then
		Util.clear(container)
	end
end

--------------------------------------------------------------------------------
-- Вёрстка
--------------------------------------------------------------------------------

local function rebuildCaseChips()
	local box = S.ui.caseBox
	if not box then
		return
	end
	Util.clear(box)
	local list = activeCases()
	local row = nil
	for index, case in ipairs(list) do
		-- по два чипа в ряд, чтобы влезло в левую колонку
		if (index - 1) % 2 == 0 then
			row = Util.create("Frame", {
				Name = "CaseRow",
				Size = UDim2.new(1, 0, 0, 32),
				AutomaticSize = Enum.AutomaticSize.Y,
				BackgroundTransparency = 1,
				LayoutOrder = index,
			})
			Util.list(row, { Direction = "Horizontal", Padding = 6 })
			row.Parent = box
		end
		local chip = Util.chip(row, {
			Text = string.format("%s · %s", case.n, Util.money(case.p)),
			Active = (S.caseId == case.id),
			TextSize = 11,
			LayoutOrder = index,
			OnClick = function()
				if S.busy then
					return
				end
				S.caseId = case.id
				rebuildCaseChips()
				Screen.render(Store.state(), Store.feed())
			end,
		})
		if chip then
			chip.Size = UDim2.new(0, 0, 0, 28)
		end
	end
end

local function rebuildRoundChips()
	local box = S.ui.roundsBox
	if not box then
		return
	end
	Util.clear(box)
	for rounds = 1, math.max(1, Config.Limits.BattleRoundsMax or 3) do
		Util.chip(box, {
			Text = tostring(rounds),
			Active = (S.rounds == rounds),
			Size = UDim2.fromOffset(46, 30),
			LayoutOrder = rounds,
			OnClick = function()
				if S.busy then
					return
				end
				S.rounds = rounds
				rebuildRoundChips()
				Screen.render(Store.state(), Store.feed())
			end,
		})
	end
end

local function buildControls(page)
	local panel = Util.panel(page, {
		Size = UDim2.fromOffset(300, 526),
		Position = UDim2.fromOffset(0, 60),
		List = { Padding = 10 },
		Pad = 14,
	})
	S.ui.controls = panel

	Util.label(panel, {
		Text = "Кейс",
		Size = UDim2.new(1, 0, 0, 18),
		TextSize = 12,
		Font = Theme.Font.bold,
		TextColor3 = Theme.Colors.muted,
		LayoutOrder = 1,
	})

	local caseBox = Util.create("Frame", {
		Name = "CaseChips",
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		LayoutOrder = 2,
	})
	Util.list(caseBox, { Padding = 6 })
	caseBox.Parent = panel
	S.ui.caseBox = caseBox

	Util.label(panel, {
		Text = "Раундов",
		Size = UDim2.new(1, 0, 0, 18),
		TextSize = 12,
		Font = Theme.Font.bold,
		TextColor3 = Theme.Colors.muted,
		LayoutOrder = 3,
	})

	local roundsBox = Util.create("Frame", {
		Name = "RoundChips",
		Size = UDim2.new(1, 0, 0, 30),
		BackgroundTransparency = 1,
		LayoutOrder = 4,
	})
	Util.list(roundsBox, { Direction = "Horizontal", Padding = 6 })
	roundsBox.Parent = panel
	S.ui.roundsBox = roundsBox

	Util.separator(panel, { LayoutOrder = 5 })

	S.ui.costLabel = Util.label(panel, {
		Text = "Стоимость: 0 FC",
		Size = UDim2.new(1, 0, 0, 22),
		TextSize = 15,
		Font = Theme.Font.bold,
		LayoutOrder = 6,
	})

	S.ui.startBtn = Util.button(panel, {
		Text = "Начать баттл",
		Size = UDim2.new(1, 0, 0, 46),
		LayoutOrder = 7,
		OnClick = function()
			Screen.startBattle()
		end,
	})

	S.ui.avgLabel = Util.label(panel, {
		Text = "Средний дроп: —",
		Size = UDim2.new(1, 0, 0, 18),
		TextSize = 12,
		TextColor3 = Theme.Colors.textDim,
		LayoutOrder = 8,
	})

	Util.label(panel, {
		Text = "Побеждает тот, у кого сумма предметов дороже. Победитель забирает все предметы раунда, ничья — каждый остаётся при своём.",
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		TextSize = 11,
		TextColor3 = Theme.Colors.muted,
		Wrapped = true,
		LayoutOrder = 9,
	})
end

local function buildArena(page)
	local arena = Util.panel(page, {
		Size = UDim2.fromOffset(636, 526),
		Position = UDim2.fromOffset(312, 60),
	})
	S.ui.arena = arena

	Util.label(arena, {
		Text = "Арена",
		Size = UDim2.new(1, 0, 0, 22),
		Position = UDim2.fromOffset(14, 10),
		TextSize = 15,
		Font = Theme.Font.bold,
	})

	-- Панель игрока
	local minePanel = Util.panel(arena, {
		Size = UDim2.new(1, -28, 0, 166),
		Position = UDim2.fromOffset(14, 36),
		BackgroundColor3 = Theme.Colors.surface2,
		Pad = 8,
	})
	Util.label(minePanel, {
		Text = "Вы",
		Size = UDim2.fromOffset(120, 20),
		Font = Theme.Font.bold,
		TextSize = 14,
	})
	S.ui.mineSum = Util.label(minePanel, {
		Text = "0 FC",
		Size = UDim2.new(1, 0, 0, 20),
		Align = "Right",
		Font = Theme.Font.bold,
		TextSize = 14,
		TextColor3 = Theme.Colors.gold,
	})
	local mineStrip = Util.create("Frame", {
		Name = "MineStrip",
		Size = UDim2.new(1, 0, 0, 122),
		Position = UDim2.fromOffset(0, 24),
		BackgroundColor3 = Theme.Colors.surface,
		BackgroundTransparency = 0.35,
		BorderSizePixel = 0,
		ClipsDescendants = true,
	})
	Theme.corner(mineStrip, Theme.Radius.md)
	mineStrip.Parent = minePanel
	S.ui.mineStrip = mineStrip

	-- Панель бота
	local theirsPanel = Util.panel(arena, {
		Size = UDim2.new(1, -28, 0, 166),
		Position = UDim2.fromOffset(14, 208),
		BackgroundColor3 = Theme.Colors.surface2,
		Pad = 8,
	})
	Util.label(theirsPanel, {
		Text = "Бот",
		Size = UDim2.fromOffset(120, 20),
		Font = Theme.Font.bold,
		TextSize = 14,
		TextColor3 = Theme.Colors.bad,
	})
	S.ui.theirsSum = Util.label(theirsPanel, {
		Text = "0 FC",
		Size = UDim2.new(1, 0, 0, 20),
		Align = "Right",
		Font = Theme.Font.bold,
		TextSize = 14,
		TextColor3 = Theme.Colors.gold,
	})
	local theirsStrip = Util.create("Frame", {
		Name = "TheirsStrip",
		Size = UDim2.new(1, 0, 0, 122),
		Position = UDim2.fromOffset(0, 24),
		BackgroundColor3 = Theme.Colors.surface,
		BackgroundTransparency = 0.35,
		BorderSizePixel = 0,
		ClipsDescendants = true,
	})
	Theme.corner(theirsStrip, Theme.Radius.md)
	theirsStrip.Parent = theirsPanel
	S.ui.theirsStrip = theirsStrip

	-- Итог
	local resultPanel = Util.panel(arena, {
		Size = UDim2.new(1, -28, 0, 112),
		Position = UDim2.fromOffset(14, 378),
		BackgroundColor3 = Theme.Colors.surface2,
		Pad = 10,
	})
	S.ui.resultPanel = resultPanel

	S.ui.resultTitle = Util.label(resultPanel, {
		Text = "Готов к бою",
		Size = UDim2.new(1, -150, 0, 22),
		Font = Theme.Font.display,
		TextSize = 16,
	})
	S.ui.resultText = Util.label(resultPanel, {
		Text = "Выбери кейс и число раундов, затем начни баттл.",
		Size = UDim2.new(1, -150, 0, 64),
		Position = UDim2.fromOffset(0, 24),
		TextSize = 12,
		TextColor3 = Theme.Colors.textDim,
		Wrapped = true,
		VerticalAlign = "Top",
	})
	S.ui.retryBtn = Util.button(resultPanel, {
		Text = "Ещё раз",
		Variant = "ghost",
		Size = UDim2.fromOffset(128, 40),
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 12),
		Visible = false,
		OnClick = function()
			local last = S.last
			Screen.startBattle(last and last.caseId or S.caseId, last and last.rounds or S.rounds)
		end,
	})
end

--------------------------------------------------------------------------------
-- Логика боя
--------------------------------------------------------------------------------

local function showResult(result)
	if not result then
		return
	end
	local win = tonumber(result.win) or 0
	local mineSum = tonumber(result.mineSum) or sumPrices(result.mine)
	local theirsSum = tonumber(result.theirsSum) or sumPrices(result.theirs)
	setText(S.ui.mineSum, Util.money(mineSum))
	setText(S.ui.theirsSum, Util.money(theirsSum))

	if win > 0 then
		setText(S.ui.resultTitle, "Победа: забираешь всё")
		S.ui.resultTitle.TextColor3 = Theme.Colors.good
		setText(S.ui.resultText, string.format(
			"Твоя сумма %s против %s у бота. Все предметы раунда ушли в инвентарь.",
			Util.money(mineSum), Util.money(theirsSum)
		))
		Anim.pulse(S.ui.resultPanel, Theme.Colors.good)
	elseif win == 0 then
		setText(S.ui.resultTitle, "Ничья")
		S.ui.resultTitle.TextColor3 = Theme.Colors.warn
		setText(S.ui.resultText, string.format(
			"Суммы равны: %s против %s. Каждый остаётся при своих предметах.",
			Util.money(mineSum), Util.money(theirsSum)
		))
	else
		setText(S.ui.resultTitle, "Проигрыш")
		S.ui.resultTitle.TextColor3 = Theme.Colors.bad
		setText(S.ui.resultText, string.format(
			"Бот собрал %s против твоих %s. Твои предметы ушли боту.",
			Util.money(theirsSum), Util.money(mineSum)
		))
		Anim.shake(S.ui.resultPanel)
	end
	setVisible(S.ui.retryBtn, true)
	setEnabled(S.ui.retryBtn, true)
end

local function playRound(result)
	local caseId = result.caseId or S.caseId
	local mine = result.mine or {}
	local theirs = result.theirs or {}

	-- Обе ленты крутим параллельно
	local doneMine, doneTheirs = false, false
	task.spawn(function()
		pcall(Anim.caseStrip, S.ui.mineStrip, caseId, mine)
		doneMine = true
	end)
	task.spawn(function()
		pcall(Anim.caseStrip, S.ui.theirsStrip, caseId, theirs)
		doneTheirs = true
	end)

	local started = os.clock()
	while (not doneMine or not doneTheirs) and os.clock() - started < 10 do
		task.wait(0.05)
	end

	fillStrip(S.ui.mineStrip, mine)
	fillStrip(S.ui.theirsStrip, theirs)
	showResult(result)

	S.busy = false
	setEnabled(S.ui.startBtn, true)
end

function Screen.startBattle(caseId, rounds)
	if S.busy then
		return
	end
	local selectedCase = caseId or S.caseId
	local selectedRounds = rounds or S.rounds
	local case = caseDef(selectedCase)
	if not case then
		Notice.error("Выбери кейс")
		return
	end
	if Store.state() == nil then
		Notice.error("Профиль ещё загружается")
		return
	end
	local price = (case.p or 0) * selectedRounds
	if (Store.coins() or 0) < price then
		Notice.error("Не хватает FC")
		return
	end

	S.busy = true
	S.last = nil
	setEnabled(S.ui.startBtn, false)
	setEnabled(S.ui.retryBtn, false)
	setVisible(S.ui.retryBtn, false)
	setText(S.ui.resultTitle, "Открываем кейсы…")
	S.ui.resultTitle.TextColor3 = Theme.Colors.text
	setText(S.ui.resultText, "Бот открывает свои кейсы, подожди немного.")
	setText(S.ui.mineSum, "—")
	setText(S.ui.theirsSum, "—")
	clearStrip(S.ui.mineStrip)
	clearStrip(S.ui.theirsStrip)

	local ok, result = Store.request("battle", { caseId = selectedCase, rounds = selectedRounds })
	if not ok then
		S.busy = false
		setEnabled(S.ui.startBtn, true)
		setText(S.ui.resultTitle, "Не получилось")
		setText(S.ui.resultText, "Попробуй ещё раз.")
		return
	end

	S.last = result
	if result.rounds then
		S.rounds = math.clamp(result.rounds, 1, Config.Limits.BattleRoundsMax or 3)
		rebuildRoundChips()
	end
	task.spawn(function()
		playRound(result)
	end)
end

--------------------------------------------------------------------------------
-- Контракт экрана
--------------------------------------------------------------------------------

function Screen.create(parent, api)
	S.api = api
	S.ui = {}
	if not S.caseId or not caseDef(S.caseId) then
		S.caseId = firstCaseId()
	end

	local page = Util.create("Frame", {
		Name = "BattlesPage",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
	})
	S.page = page

	local head = Util.heading(page, {
		Title = "Баттлы кейсов",
		Subtitle = "Дуэль с ботом: чей набор дороже — тот и забирает предметы",
	})
	head.Position = UDim2.fromOffset(0, 0)
	head.Size = UDim2.new(1, 0, 0, 54)

	buildControls(page)
	buildArena(page)
	rebuildCaseChips()
	rebuildRoundChips()

	page.Parent = parent
	return page
end

function Screen.render(state, feed)
	if not S.page then
		return
	end
	if state and (not S.caseId or not caseDef(S.caseId)) then
		S.caseId = firstCaseId()
		rebuildCaseChips()
	end

	local coins = state and state.coins or 0
	local price = cost()
	local case = caseDef(S.caseId)

	setText(S.ui.costLabel, string.format("Стоимость: %s · баланс: %s", Util.money(price), Util.money(coins)))
	setText(S.ui.startBtn, string.format("Начать баттл · %s", Util.money(price)))
	setEnabled(S.ui.startBtn, not S.busy and price > 0 and coins >= price)

	if case then
		setText(S.ui.avgLabel, string.format("Средний дроп кейса: %s", Util.money(math.floor(Formulas.caseRtp(case)))))
	else
		setText(S.ui.avgLabel, "Средний дроп: —")
	end

	if S.busy and S.last == nil then
		-- идёт бой или запрос: не трогаем арену
		return
	end
	if not S.last then
		setText(S.ui.resultTitle, state and "Готов к бою" or "Загрузка профиля…")
		if state then
			setText(S.ui.resultText, "Выбери кейс и число раундов, затем начни баттл.")
		end
	end
end

function Screen.onHide()
	S.busy = false
end

return Screen
