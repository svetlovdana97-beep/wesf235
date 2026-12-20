--!nonstrict
-- Экран «Профиль»: статистика, квесты дня, бонус, инвентарь с продажей,
-- история действий, честность (provably fair) и таблица лидеров.
-- Вся экономика — на сервере, здесь только отображение и запросы.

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
	id = "profile",
	title = "Профиль",
	order = 9,
	page = nil,
}

local HISTORY_ROWS = 25
local LB_KINDS = {
	{ key = "drops", label = "Дропы" },
	{ key = "cases", label = "Кейсы" },
	{ key = "up", label = "Апгрейды" },
	{ key = "lvl", label = "Уровни" },
}

local STATS = {
	{ key = "opened", label = "Открыто кейсов" },
	{ key = "spent", label = "Потрачено", kind = "money" },
	{ key = "best", label = "Лучший дроп", kind = "money" },
	{ key = "upW", label = "Апгрейды", kind = "up" },
	{ key = "battlesW", label = "Баттлы", kind = "battle" },
	{ key = "contracts", label = "Контракты" },
	{ key = "mines", label = "Игр в минёре" },
	{ key = "spins", label = "Вращений колеса" },
	{ key = "cards", label = "Раздач карточек" },
	{ key = "drops", label = "Дропов в ленту" },
	{ key = "inv", label = "Стоимость инвентаря", kind = "money" },
}

local S = {
	api = nil,
	ui = {},
	statRefs = {},
	questRefs = {},
	invSig = "",
	histSig = "",
	lbSig = "",
	lbKind = "drops",
	lbRows = {},
	lbRequested = false,
	busy = {},
	sellAllArmed = false,
}

-- Действия объявляем заранее: на них ссылаются обработчики кнопок
local claimQuest, sellOne, sellAll, claimDaily, resetSeeds, setLeaderKind
local buildInventoryGrid, rebuildHistory, rebuildLeaderTabs, refreshLeaderRows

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

local function inventorySignature(inv)
	local sum = 0
	for _, entry in ipairs(inv) do
		sum = sum + (Items.price(entry.id) or 0)
	end
	return string.format("%d|%d|%d", #inv, sum, inv[1] and inv[1].u or 0)
end

local function historySignature(history)
	return string.format("%d|%d", #history, (history[1] and history[1].ts) or 0)
end

local function claimedMap(claimed)
	local map = {}
	if type(claimed) == "table" then
		for key, value in pairs(claimed) do
			if type(key) == "number" then
				map[value] = true
			elseif value == true then
				map[key] = true
			end
		end
	end
	return map
end

local function navigate(api, screenId)
	if api and api.go then
		api.go(screenId)
		return
	end
	-- запасной путь: Navigation подключаем лениво, чтобы не было циклического require
	local ok, Navigation = pcall(require, script.Parent.Parent.Navigation)
	if ok and Navigation and Navigation.go then
		Navigation.go(screenId)
	end
end

local function timeOf(ts)
	local seconds = math.floor((tonumber(ts) or 0) / 1000)
	if seconds <= 0 then
		return "--:--"
	end
	local ok, text = pcall(os.date, "%H:%M", seconds)
	return ok and text or "--:--"
end

local function statValue(entry, stats, inventoryValue)
	local key = entry.key
	local kind = entry.kind or "count"
	if key == "inv" then
		return Util.money(inventoryValue)
	end
	if kind == "money" then
		return Util.money(tonumber(stats[key]) or 0)
	end
	if kind == "up" then
		local total = tonumber(stats.upT) or 0
		local wins = tonumber(stats.upW) or 0
		local percent = total > 0 and math.floor(wins / total * 100) or 0
		return string.format("%s / %s (%d%%)", Util.fmt(wins), Util.fmt(total), percent)
	end
	if kind == "battle" then
		local total = tonumber(stats.battles) or 0
		local wins = tonumber(stats.battlesW) or 0
		local percent = total > 0 and math.floor(wins / total * 100) or 0
		return string.format("%s / %s (%d%%)", Util.fmt(wins), Util.fmt(total), percent)
	end
	return Util.fmt(tonumber(stats[key]) or 0)
end

local function ldbValue(kind, value)
	value = tonumber(value) or 0
	if kind == "drops" then
		return Util.money(value)
	elseif kind == "lvl" then
		return "Ур. " .. Util.fmt(value)
	elseif kind == "cases" then
		return Util.fmt(value) .. " кейсов"
	end
	return Util.fmt(value)
end

--------------------------------------------------------------------------------
-- Вёрстка: левая колонка
--------------------------------------------------------------------------------

local function buildProfilePanel(scroll)
	local panel = Util.panel(scroll, {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = 1,
		Pad = 14,
		List = { Padding = 6 },
	})

	S.ui.name = Util.label(panel, {
		Text = "Игрок",
		Size = UDim2.new(1, 0, 0, 30),
		TextSize = 24,
		Font = Theme.Font.display,
		LayoutOrder = 1,
	})
	S.ui.user = Util.label(panel, {
		Text = "@",
		Size = UDim2.new(1, 0, 0, 16),
		TextSize = 12,
		TextColor3 = Theme.Colors.muted,
		LayoutOrder = 2,
	})

	local levelRow = Util.row(panel, { Gap = 8, LayoutOrder = 3 })
	S.ui.level = Util.label(levelRow, {
		Text = "Уровень 1",
		Size = UDim2.new(1, -150, 0, 20),
		TextSize = 14,
		Font = Theme.Font.bold,
		LayoutOrder = 1,
	})
	S.ui.xp = Util.label(levelRow, {
		Text = "0 / 0 XP",
		Size = UDim2.fromOffset(150, 20),
		Align = "Right",
		TextSize = 12,
		TextColor3 = Theme.Colors.textDim,
		LayoutOrder = 2,
	})

	S.ui.xpBar = Util.progressBar(panel, {
		Size = UDim2.new(1, 0, 0, 10),
		Height = 10,
		Color = Theme.Colors.accent,
		Color2 = Theme.Colors.accent2,
		LayoutOrder = 4,
	})
	S.ui.toNext = Util.label(panel, {
		Text = "До следующего уровня: 0 XP",
		Size = UDim2.new(1, 0, 0, 16),
		TextSize = 11,
		TextColor3 = Theme.Colors.muted,
		LayoutOrder = 5,
	})

	local balanceRow = Util.row(panel, { Gap = 8, LayoutOrder = 6 })
	Util.label(balanceRow, {
		Text = "Баланс",
		Size = UDim2.new(1, -150, 0, 24),
		TextSize = 13,
		TextColor3 = Theme.Colors.textDim,
		LayoutOrder = 1,
	})
	S.ui.balance = Util.label(balanceRow, {
		Text = "0 FC",
		Size = UDim2.fromOffset(150, 26),
		Align = "Right",
		TextSize = 18,
		Font = Theme.Font.bold,
		TextColor3 = Theme.Colors.gold,
		LayoutOrder = 2,
	})
end

local function buildStatsPanel(scroll)
	local panel = Util.panel(scroll, {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = 2,
		Pad = 14,
		List = { Padding = 6 },
	})

	Util.label(panel, {
		Text = "Статистика",
		Size = UDim2.new(1, 0, 0, 22),
		TextSize = 15,
		Font = Theme.Font.bold,
		LayoutOrder = 1,
	})

	S.statRefs = {}
	for index, entry in ipairs(STATS) do
		local row = Util.row(panel, { Gap = 8, LayoutOrder = index + 1 })
		Util.label(row, {
			Text = entry.label,
			Size = UDim2.new(1, -150, 0, 20),
			TextSize = 12,
			TextColor3 = Theme.Colors.textDim,
			LayoutOrder = 1,
		})
		S.statRefs[entry.key] = Util.label(row, {
			Text = "—",
			Size = UDim2.fromOffset(150, 20),
			Align = "Right",
			TextSize = 12,
			Font = Theme.Font.bold,
			LayoutOrder = 2,
		})
	end
end

local function buildQuestsPanel(scroll)
	local panel = Util.panel(scroll, {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = 3,
		Pad = 14,
		List = { Padding = 6 },
	})
	S.questPanel = panel

	Util.label(panel, {
		Text = "Квесты дня",
		Size = UDim2.new(1, 0, 0, 22),
		TextSize = 15,
		Font = Theme.Font.bold,
		LayoutOrder = 1,
	})

	S.questRefs = {}
	for index, quest in ipairs(Config.Quests or {}) do
		local row = Util.create("Frame", {
			Name = "Quest" .. tostring(quest.key),
			Size = UDim2.new(1, 0, 0, 48),
			BackgroundTransparency = 1,
			LayoutOrder = index + 1,
		})
		row.Parent = panel

		Util.label(row, {
			Text = quest.text,
			Size = UDim2.new(1, -130, 0, 18),
			TextSize = 12,
		})
		local progressLabel = Util.label(row, {
			Text = "0/" .. tostring(quest.goal),
			Size = UDim2.fromOffset(120, 18),
			Position = UDim2.new(1, -120, 0, 0),
			Align = "Right",
			TextSize = 12,
			TextColor3 = Theme.Colors.textDim,
		})
		local bar = Util.progressBar(row, {
			Size = UDim2.new(1, -130, 0, 6),
			Height = 6,
			Color = Theme.Colors.good,
		})
		bar.Track.Position = UDim2.fromOffset(0, 24)

		local button
		button = Util.button(row, {
			Text = string.format("+%d FC", quest.reward),
			Variant = "good",
			Size = UDim2.fromOffset(112, 26),
			TextSize = 12,
			Position = UDim2.new(1, -112, 0, 10),
			Enabled = false,
			OnClick = function()
				claimQuest(quest.key, button)
			end,
		})

		S.questRefs[quest.key] = {
			goal = quest.goal,
			reward = quest.reward,
			progress = progressLabel,
			bar = bar,
			button = button,
		}
	end
end

local function buildDailyPanel(scroll)
	local panel = Util.panel(scroll, {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = 4,
		Pad = 14,
		List = { Padding = 6 },
	})

	Util.label(panel, {
		Text = "Ежедневный бонус",
		Size = UDim2.new(1, 0, 0, 22),
		TextSize = 15,
		Font = Theme.Font.bold,
		LayoutOrder = 1,
	})
	S.ui.dailyStreak = Util.label(panel, {
		Text = "Серия: 0 дн.",
		Size = UDim2.new(1, 0, 0, 20),
		TextSize = 13,
		TextColor3 = Theme.Colors.textDim,
		LayoutOrder = 2,
	})
	S.ui.dailyReward = Util.label(panel, {
		Text = "Награда дня: 0 FC",
		Size = UDim2.new(1, 0, 0, 20),
		TextSize = 13,
		Font = Theme.Font.bold,
		TextColor3 = Theme.Colors.gold,
		LayoutOrder = 3,
	})
	local row = Util.row(panel, { Gap = 8, LayoutOrder = 4 })
	S.ui.dailyBtn = Util.button(row, {
		Text = "Забрать",
		Variant = "gold",
		Size = UDim2.fromOffset(150, 34),
		TextSize = 13,
		LayoutOrder = 1,
		Enabled = false,
		OnClick = function()
			claimDaily(S.ui.dailyBtn)
		end,
	})
	S.ui.dailyNote = Util.label(row, {
		Text = "Уже получено",
		Size = UDim2.new(1, -160, 0, 20),
		TextSize = 12,
		TextColor3 = Theme.Colors.muted,
		LayoutOrder = 2,
	})
end

local function buildFairPanel(scroll)
	local panel = Util.panel(scroll, {
		Size = UDim2.new(1, 0, 0, 214),
		LayoutOrder = 5,
		Pad = 14,
	})

	Util.label(panel, {
		Text = "Честность (provably fair)",
		Size = UDim2.new(1, 0, 0, 22),
		TextSize = 15,
		Font = Theme.Font.bold,
	})
	Util.label(panel, {
		Text = "Хеш серверного сида",
		Size = UDim2.new(1, 0, 0, 14),
		Position = UDim2.fromOffset(0, 26),
		TextSize = 10,
		TextColor3 = Theme.Colors.muted,
	})
	S.ui.seedHash = Util.label(panel, {
		Text = "—",
		Size = UDim2.new(1, 0, 0, 30),
		Position = UDim2.fromOffset(0, 40),
		TextSize = 10,
		Font = Theme.Font.mono,
		TextColor3 = Theme.Colors.textDim,
		Wrapped = true,
		VerticalAlign = "Top",
	})
	S.ui.seedClient = Util.label(panel, {
		Text = "Клиентский сид: —",
		Size = UDim2.new(1, 0, 0, 18),
		Position = UDim2.fromOffset(0, 74),
		TextSize = 11,
		Font = Theme.Font.mono,
		TextColor3 = Theme.Colors.textDim,
	})
	S.ui.seedNonce = Util.label(panel, {
		Text = "Nonce: 0",
		Size = UDim2.new(1, 0, 0, 18),
		Position = UDim2.fromOffset(0, 94),
		TextSize = 11,
		Font = Theme.Font.mono,
		TextColor3 = Theme.Colors.textDim,
	})
	Util.button(panel, {
		Text = "Ротация сидов",
		Variant = "ghost",
		Size = UDim2.fromOffset(180, 32),
		TextSize = 12,
		Position = UDim2.fromOffset(0, 118),
		OnClick = function(button)
			resetSeeds(button)
		end,
	})
	Util.label(panel, {
		Text = "Бросок = SHA-256(serverSeed:clientSeed:nonce). Ротация раскрывает старый сид и начинает новую цепочку.",
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		Position = UDim2.fromOffset(0, 158),
		TextSize = 10,
		TextColor3 = Theme.Colors.muted,
		Wrapped = true,
		VerticalAlign = "Top",
	})
end

local function buildAdminPanel(scroll)
	local panel = Util.panel(scroll, {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = 6,
		Pad = 14,
		List = { Padding = 6 },
		Visible = false,
	})
	S.ui.adminPanel = panel
	S.ui.adminBtn = Util.button(panel, {
		Text = "Админ-панель · веса шансов",
		Variant = "primary",
		Size = UDim2.new(1, 0, 0, 42),
		LayoutOrder = 1,
		OnClick = function()
			navigate(S.api, "admin")
		end,
	})
end

--------------------------------------------------------------------------------
-- Вёрстка: правая колонка
--------------------------------------------------------------------------------

local function buildInventoryPanel(scroll)
	local panel = Util.panel(scroll, {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = 1,
		Pad = 14,
		List = { Padding = 6 },
	})
	S.invPanel = panel

	Util.label(panel, {
		Text = "Инвентарь",
		Size = UDim2.new(1, 0, 0, 22),
		TextSize = 15,
		Font = Theme.Font.bold,
		LayoutOrder = 1,
	})
	S.ui.invInfo = Util.label(panel, {
		Text = "Предметов: 0 · 0 FC",
		Size = UDim2.new(1, 0, 0, 18),
		TextSize = 12,
		TextColor3 = Theme.Colors.textDim,
		LayoutOrder = 2,
	})

	local buttonRow = Util.create("Frame", {
		Size = UDim2.new(1, 0, 0, 34),
		BackgroundTransparency = 1,
		LayoutOrder = 3,
	})
	Util.list(buttonRow, { Direction = "Horizontal", Padding = 8 })
	buttonRow.Parent = panel
	local sellAllBtn
	sellAllBtn = Util.button(buttonRow, {
		Text = "Продать всё",
		Variant = "danger",
		Size = UDim2.fromOffset(160, 32),
		TextSize = 12,
		LayoutOrder = 1,
		OnClick = function()
			sellAll(sellAllBtn)
		end,
	})
	Util.label(buttonRow, {
		Text = "У каждого предмета есть своя кнопка продажи",
		Size = UDim2.new(1, -170, 0, 20),
		TextSize = 10,
		TextColor3 = Theme.Colors.muted,
		Wrapped = true,
		LayoutOrder = 2,
	})

	local invScroll = Util.scroll(panel, {
		Size = UDim2.new(1, 0, 0, 340),
		Padding = 6,
		LayoutOrder = 4,
	})
	S.ui.invScroll = invScroll
end

local function buildHistoryPanel(scroll)
	local panel = Util.panel(scroll, {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = 2,
		Pad = 14,
		List = { Padding = 6 },
	})
	S.histPanel = panel

	Util.label(panel, {
		Text = "История",
		Size = UDim2.new(1, 0, 0, 22),
		TextSize = 15,
		Font = Theme.Font.bold,
		LayoutOrder = 1,
	})
	S.ui.histRows = Util.create("Frame", {
		Name = "HistoryRows",
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		LayoutOrder = 2,
	})
	Util.list(S.ui.histRows, { Padding = 4 })
	S.ui.histRows.Parent = panel
end

local function buildLeaderboardPanel(scroll)
	local panel = Util.panel(scroll, {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = 3,
		Pad = 14,
		List = { Padding = 6 },
	})
	S.lbPanel = panel

	Util.label(panel, {
		Text = "Таблица лидеров",
		Size = UDim2.new(1, 0, 0, 22),
		TextSize = 15,
		Font = Theme.Font.bold,
		LayoutOrder = 1,
	})

	local tabs = Util.create("Frame", {
		Name = "Tabs",
		Size = UDim2.new(1, 0, 0, 30),
		BackgroundTransparency = 1,
		LayoutOrder = 2,
	})
	Util.list(tabs, { Direction = "Horizontal", Padding = 6 })
	tabs.Parent = panel
	S.ui.lbTabs = tabs

	S.ui.lbRowsBox = Util.create("Frame", {
		Name = "Rows",
		Size = UDim2.new(1, 0, 0, 22),
		BackgroundTransparency = 1,
		LayoutOrder = 3,
	})
	S.ui.lbRowsBox.Parent = panel

	local note = Util.label(panel, {
		Text = "Таблица обновляется вместе с лентой дропов",
		Size = UDim2.new(1, 0, 0, 16),
		TextSize = 10,
		TextColor3 = Theme.Colors.muted,
		LayoutOrder = 4,
	})
	S.ui.lbNote = note
end

--------------------------------------------------------------------------------
-- Динамические списки
--------------------------------------------------------------------------------

buildInventoryGrid = function(inv)
	local scroll = S.ui.invScroll
	if not scroll then
		return
	end
	Util.clear(scroll)
	if #inv == 0 then
		Util.empty(scroll, "Инвентарь пуст — открой кейс или выиграй баттл.")
		S.invSig = inventorySignature(inv)
		return
	end

	local rows = math.ceil(#inv / 3)
	local gridFrame = Util.create("Frame", {
		Name = "Grid",
		Size = UDim2.new(1, 0, 0, math.max(214, rows * 214)),
		BackgroundTransparency = 1,
		LayoutOrder = 1,
	})
	Util.grid(gridFrame, {
		CellSize = UDim2.fromOffset(132, 204),
		CellPadding = UDim2.fromOffset(10, 10),
		MaxCells = 3,
	})
	gridFrame.Parent = scroll

	for index, entry in ipairs(inv) do
		local holder = Util.create("Frame", {
			Name = "Item" .. tostring(entry.u),
			Size = UDim2.fromOffset(132, 204),
			BackgroundTransparency = 1,
			LayoutOrder = index,
		})
		holder.Parent = gridFrame

		local tile = Art.itemTile(entry.id, { Width = 132, Height = 176, LayoutOrder = 1 })
		if tile then
			tile.Parent = holder
		end

		local sellBtn
		sellBtn = Util.button(holder, {
			Text = "Продать",
			Variant = "ghost",
			Size = UDim2.new(1, 0, 0, 24),
			TextSize = 11,
			Position = UDim2.fromOffset(0, 178),
			OnClick = function()
				sellOne(entry.u, sellBtn)
			end,
		})
	end

	S.invSig = inventorySignature(inv)
end

rebuildHistory = function(history)
	local box = S.ui.histRows
	if not box then
		return
	end
	Util.clear(box)
	local list = history or {}
	if #list == 0 then
		Util.label(box, {
			Text = "Пока пусто — сделай первое действие.",
			Size = UDim2.new(1, 0, 0, 30),
			TextSize = 12,
			TextColor3 = Theme.Colors.muted,
		})
		S.histSig = historySignature(list)
		return
	end
	local count = math.min(#list, HISTORY_ROWS)
	for index = 1, count do
		local entry = list[index]
		local row = Util.create("Frame", {
			Name = "HistoryRow",
			Size = UDim2.new(1, 0, 0, 20),
			BackgroundTransparency = 1,
			LayoutOrder = index,
		})
		row.Parent = box
		Util.label(row, {
			Text = timeOf(entry.ts),
			Size = UDim2.fromOffset(48, 20),
			TextSize = 10,
			TextColor3 = Theme.Colors.muted,
			Font = Theme.Font.mono,
		})
		Util.label(row, {
			Text = entry.t or "—",
			Size = UDim2.new(1, -156, 0, 20),
			Position = UDim2.fromOffset(52, 0),
			TextSize = 11,
			TextColor3 = Theme.Colors.textDim,
		})
		local delta = tonumber(entry.d) or 0
		local color = Theme.Colors.muted
		if delta > 0 then
			color = Theme.Colors.good
		elseif delta < 0 then
			color = Theme.Colors.bad
		end
		local deltaText = delta > 0 and ("+" .. Util.fmt(delta)) or Util.fmt(delta)
		Util.label(row, {
			Text = deltaText .. " FC",
			Size = UDim2.fromOffset(96, 20),
			Position = UDim2.new(1, -96, 0, 0),
			Align = "Right",
			TextSize = 11,
			Font = Theme.Font.bold,
			TextColor3 = color,
		})
	end
	S.histSig = historySignature(list)
end

setLeaderKind = function(kind)
	S.lbKind = kind
	rebuildLeaderTabs()
	refreshLeaderRows()
	Screen.render(Store.state(), Store.feed())
	task.spawn(function()
		local ok, result = Store.request("leaderboard", { kind = kind }, { silent = true })
		if ok and result and result.rows then
			S.lbRows[kind] = result.rows
			refreshLeaderRows()
		end
	end)
end

rebuildLeaderTabs = function()
	local box = S.ui.lbTabs
	if not box then
		return
	end
	Util.clear(box)
	for index, kind in ipairs(LB_KINDS) do
		Util.chip(box, {
			Text = kind.label,
			Active = (S.lbKind == kind.key),
			TextSize = 11,
			Size = UDim2.fromOffset(0, 28),
			LayoutOrder = index,
			OnClick = function()
				setLeaderKind(kind.key)
			end,
		})
	end
end

refreshLeaderRows = function()
	local box = S.ui.lbRowsBox
	if not box then
		return
	end
	local rows = S.lbRows[S.lbKind] or {}
	local first = rows[1]
	local signature = string.format(
		"%s|%d|%s|%s",
		S.lbKind,
		#rows,
		first and tostring(first.name) or "",
		first and tostring(first.value) or ""
	)
	if signature == S.lbSig then
		return
	end
	S.lbSig = signature
	Util.clear(box)
	if #rows == 0 then
		Util.label(box, {
			Text = "Пока нет данных — займи первое место.",
			Size = UDim2.new(1, 0, 0, 24),
			TextSize = 12,
			TextColor3 = Theme.Colors.muted,
		})
		return
	end
	local myName = Store.name()
	for index = 1, math.min(#rows, 10) do
		local entry = rows[index]
		local isMe = myName and entry.name == myName
		local row = Util.create("Frame", {
			Name = "LeaderRow",
			Size = UDim2.new(1, 0, 0, 22),
			Position = UDim2.fromOffset(0, (index - 1) * 22),
			BackgroundColor3 = isMe and Theme.Colors.accentSoft or Theme.Colors.surface2,
			BackgroundTransparency = isMe and 0.35 or 1,
			BorderSizePixel = 0,
		})
		Theme.corner(row, Theme.Radius.xs)
		row.Parent = box
		Util.label(row, {
			Text = "#" .. tostring(index),
			Size = UDim2.fromOffset(30, 22),
			Position = UDim2.fromOffset(4, 0),
			TextSize = 11,
			Font = Theme.Font.bold,
			TextColor3 = isMe and Theme.Colors.accent or Theme.Colors.muted,
		})
		Util.label(row, {
			Text = entry.name or "—",
			Size = UDim2.new(1, -180, 0, 22),
			Position = UDim2.fromOffset(36, 0),
			TextSize = 11,
			TextColor3 = isMe and Theme.Colors.text or Theme.Colors.textDim,
		})
		Util.label(row, {
			Text = ldbValue(S.lbKind, entry.value),
			Size = UDim2.fromOffset(140, 22),
			Position = UDim2.new(1, -144, 0, 0),
			Align = "Right",
			TextSize = 11,
			Font = Theme.Font.bold,
			TextColor3 = isMe and Theme.Colors.gold or Theme.Colors.textDim,
		})
	end
	local height = math.min(#rows, 10) * 22
	if box.Size.Y.Offset ~= height then
		box.Size = UDim2.new(1, 0, 0, height)
	end
end

--------------------------------------------------------------------------------
-- Действия
--------------------------------------------------------------------------------

claimQuest = function(key, button)
	if S.busy[key] then
		return
	end
	S.busy[key] = true
	setEnabled(button, false)
	local ok, result = Store.request("quest", { key = key })
	S.busy[key] = false
	if ok then
		Notice.success("Квест сдан: +" .. Util.money((result and result.reward) or 0))
		if S.page then
			Anim.burst(S.page, Theme.Colors.good, 10)
		end
	end
	Screen.render(Store.state(), Store.feed())
end

sellOne = function(uid, button)
	if S.busy.sell then
		return
	end
	S.busy.sell = true
	setEnabled(button, false)
	local ok, result = Store.request("sell", { uids = { uid } })
	S.busy.sell = false
	if ok then
		Notice.success("Продано: " .. Util.money((result and result.sold) or 0))
	end
	Screen.render(Store.state(), Store.feed())
end

sellAll = function(button)
	if S.busy.sell then
		return
	end
	if not S.sellAllArmed then
		S.sellAllArmed = true
		setText(button, "Точно продать всё?")
		task.delay(3, function()
			if S.sellAllArmed then
				S.sellAllArmed = false
				if button and button.Parent then
					setText(button, "Продать всё")
				end
			end
		end)
		return
	end
	S.sellAllArmed = false
	setText(button, "Продать всё")
	S.busy.sell = true
	local ok, result = Store.request("sellAll", {})
	S.busy.sell = false
	if ok then
		Notice.success("Продано всё: " .. Util.money((result and result.sold) or 0))
	end
	Screen.render(Store.state(), Store.feed())
end

claimDaily = function(button)
	if S.busy.daily then
		return
	end
	S.busy.daily = true
	setEnabled(button, false)
	local ok, result = Store.request("daily", {})
	S.busy.daily = false
	if ok then
		Notice.success(string.format(
			"Бонус: %s · серия %d",
			Util.money((result and result.reward) or 0),
			tonumber(result and result.streak) or 0
		))
		if S.page then
			Anim.burst(S.page, Theme.Colors.gold, 14)
		end
	end
	Screen.render(Store.state(), Store.feed())
end

resetSeeds = function(button)
	if S.busy.seeds then
		return
	end
	S.busy.seeds = true
	setEnabled(button, false)
	local ok = Store.request("resetSeeds", {})
	S.busy.seeds = false
	setEnabled(button, true)
	if ok then
		Notice.success("Сиды ротированы: новая цепочка бросков")
	end
	Screen.render(Store.state(), Store.feed())
end

--------------------------------------------------------------------------------
-- Контракт экрана
--------------------------------------------------------------------------------

function Screen.create(parent, api)
	S.api = api
	S.ui = {}
	S.statRefs = {}
	S.questRefs = {}
	S.invSig = ""
	S.histSig = ""
	S.lbSig = ""
	S.busy = {}
	S.sellAllArmed = false

	local page = Util.create("Frame", {
		Name = "ProfilePage",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
	})
	S.page = page

	local left = Util.scroll(page, {
		Size = UDim2.fromOffset(464, 586),
		Position = UDim2.fromOffset(0, 0),
		Padding = 10,
	})
	local right = Util.scroll(page, {
		Size = UDim2.fromOffset(472, 586),
		Position = UDim2.fromOffset(476, 0),
		Padding = 10,
	})

	buildProfilePanel(left)
	buildStatsPanel(left)
	buildQuestsPanel(left)
	buildDailyPanel(left)
	buildFairPanel(left)
	buildAdminPanel(left)

	buildInventoryPanel(right)
	buildHistoryPanel(right)
	buildLeaderboardPanel(right)

	rebuildLeaderTabs()
	refreshLeaderRows()

	page.Parent = parent
	return page
end

function Screen.render(state, feed)
	if not S.page then
		return
	end
	if state == nil then
		setText(S.ui.name, "Загрузка профиля…")
		setText(S.ui.user, "Сервер готовит данные")
		return
	end

	-- Профиль
	setText(S.ui.name, state.name or "Игрок")
	setText(S.ui.user, state.userName or "")
	local level = tonumber(state.level) or 1
	local xp = tonumber(state.xp) or 0
	local startXp = tonumber(state.levelStart) or 0
	local nextXp = tonumber(state.levelNext) or 0
	local progress = tonumber(state.levelProgress) or 0
	setText(S.ui.level, "Уровень " .. tostring(level))
	setText(S.ui.xp, string.format(
		"%s / %s XP",
		Util.fmt(math.max(0, xp - startXp)),
		Util.fmt(math.max(0, nextXp - startXp))
	))
	S.ui.xpBar.SetProgress(progress)
	setText(S.ui.toNext, "До следующего уровня: " .. Util.fmt(math.max(0, tonumber(state.toNext) or 0)) .. " XP")
	setText(S.ui.balance, Util.money(state.coins or 0))

	-- Статистика
	local stats = state.stats or {}
	local invValue = Store.invValue()
	for _, entry in ipairs(STATS) do
		local label = S.statRefs[entry.key]
		if label then
			setText(label, statValue(entry, stats, invValue))
		end
	end

	-- Квесты
	local quests = state.quests or {}
	local progressTable = quests.progress or {}
	local claimed = claimedMap(quests.claimed)
	for key, refs in pairs(S.questRefs) do
		local value = tonumber(progressTable[key]) or 0
		local goal = refs.goal or 1
		local done = value >= goal
		refs.bar.SetProgress(math.min(1, value / goal))
		setText(refs.progress, string.format("%d/%d", math.min(value, goal), goal))
		if claimed[key] then
			setText(refs.button, "Забрано")
			setEnabled(refs.button, false)
		elseif done then
			setText(refs.button, string.format("+%d FC", refs.reward or 0))
			setEnabled(refs.button, true)
		else
			setText(refs.button, "В процессе")
			setEnabled(refs.button, false)
		end
	end

	-- Ежедневный бонус
	local daily = state.daily or {}
	local streak = tonumber(daily.streak) or 0
	local claimable = daily.claimable == true
	local nextReward = tonumber(daily.nextReward) or 0
	setText(S.ui.dailyStreak, string.format("Серия: %d дн.", streak))
	setText(S.ui.dailyReward, "Награда дня: " .. Util.money(nextReward))
	if claimable then
		setVisible(S.ui.dailyBtn, true)
		setText(S.ui.dailyBtn, "Забрать")
		setEnabled(S.ui.dailyBtn, true)
		setVisible(S.ui.dailyNote, false)
	else
		setVisible(S.ui.dailyBtn, false)
		setVisible(S.ui.dailyNote, true)
		setText(S.ui.dailyNote, "Уже получено")
	end

	-- Честность
	local seeds = state.seeds or {}
	local hash = seeds.serverSeedHash or "—"
	setText(S.ui.seedHash, string.sub(tostring(hash), 1, 64))
	setText(S.ui.seedClient, "Клиентский сид: " .. tostring(seeds.clientSeed or "—"))
	setText(S.ui.seedNonce, "Nonce: " .. tostring(seeds.nonce or 0))

	-- Админка
	setVisible(S.ui.adminPanel, state.admin == true)

	-- Инвентарь
	local inv = Store.inventory() or {}
	local signature = inventorySignature(inv)
	if signature ~= S.invSig then
		buildInventoryGrid(inv)
	end
	setText(S.ui.invInfo, string.format("Предметов: %d · %s", #inv, Util.money(invValue)))

	-- История
	local history = state.history or {}
	local histSig = historySignature(history)
	if histSig ~= S.histSig then
		rebuildHistory(history)
	end

	-- Лидерборд: свежие данные из ленты
	if feed and feed.tops then
		for _, kind in ipairs(LB_KINDS) do
			if feed.tops[kind.key] then
				S.lbRows[kind.key] = feed.tops[kind.key]
			end
		end
		refreshLeaderRows()
	end

	-- Один раз подтягиваем таблицу запросом (если лента ещё не пришла)
	if not S.lbRequested then
		S.lbRequested = true
		task.spawn(function()
			local ok, result = Store.request("leaderboard", { kind = S.lbKind }, { silent = true })
			if ok and result and result.rows then
				S.lbRows[S.lbKind] = result.rows
				refreshLeaderRows()
			end
		end)
	end
end

return Screen
