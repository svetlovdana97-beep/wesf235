--!nonstrict
-- Экран «Главная»: герой-баннер, карточки режимов, статистика, ежедневный бонус
-- и лента последних дропов. Контракт экрана — docs/ARCHITECTURE.md §7.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("FortBattle")
local Config = require(Shared:WaitForChild("Config"))
local Items = require(Shared:WaitForChild("Items"))

local Util = require(script.Parent.Parent.Ui.Util)
local Theme = require(script.Parent.Parent.Ui.Theme)
local Art = require(script.Parent.Parent.Ui.Art)
local Anim = require(script.Parent.Parent.Anim)
local Notice = require(script.Parent.Parent.Ui.Notice)
local Store = require(script.Parent.Parent.Store)

local Screen = {
	id = "home",
	title = "Главная",
	order = 1,
	page = nil,
}

local refs = {}
local busy = false

-- Режимы для сетки карточек.
local MODES = {
	{ id = "cases", title = "Кейсы", glyph = "▣", desc = "Открывай кейсы и ловь редкие дропы", color = Theme.Colors.accent },
	{ id = "upgrade", title = "Апгрейд", glyph = "▲", desc = "Рискни предметом ради цели дороже", color = Theme.Colors.accent2 },
	{ id = "wheel", title = "Колесо", glyph = "◎", desc = "20 секторов, шанс поймать ×8", color = Theme.Colors.gold },
	{ id = "battles", title = "Баттлы", glyph = "◈", desc = "Дуэль с ботом: забери все дропы", color = Theme.Colors.bad },
	{ id = "contracts", title = "Контракты", glyph = "▤", desc = "Сдай 3-10 предметов и получи один", color = Theme.Colors.good },
	{ id = "miner", title = "Минёр", glyph = "◇", desc = "Сетка 5×5: открывай и забирай", color = Theme.Colors.halloween },
}

-------------------------------------------------------------------------------
-- Мелкие помощники
-------------------------------------------------------------------------------

local function pluralDays(value)
	local n = math.abs(value) % 100
	local last = n % 10
	if n > 10 and n < 20 then
		return "дней"
	elseif last == 1 then
		return "день"
	elseif last >= 2 and last <= 4 then
		return "дня"
	end
	return "дней"
end

local function dropAgeText(ts)
	if type(ts) ~= "number" or ts <= 0 then
		return ""
	end
	local seconds = ts
	if seconds > 1e11 then
		seconds = seconds / 1000
	end
	local age = os.time() - seconds
	if age < 0 then
		age = 0
	end
	if age < 60 then
		return "сейчас"
	elseif age < 3600 then
		return string.format("%d мин", math.floor(age / 60))
	elseif age < 86400 then
		return string.format("%d ч", math.floor(age / 3600))
	end
	return string.format("%d дн", math.floor(age / 86400))
end

local function makeModeCard(parent, mode, index, api)
	local card = Util.panel(parent, {
		Name = "Mode_" .. mode.id,
		Size = UDim2.fromOffset(180, 118),
		BackgroundColor3 = Theme.Colors.surface2,
		Corner = Theme.Radius.lg,
		StrokeColor = Theme.Colors.lineSoft,
		StrokeTransparency = 0.35,
		LayoutOrder = index,
	})
	Theme.gradient(card, Theme.Colors.surface2, Theme.mix(Theme.Colors.surface2, mode.color, 0.16), 100)

	local iconBox = Util.create("Frame", {
		Name = "Icon",
		Size = UDim2.fromOffset(32, 32),
		Position = UDim2.fromOffset(12, 12),
		BackgroundColor3 = mode.color,
		BackgroundTransparency = 0.78,
		BorderSizePixel = 0,
	})
	Theme.corner(iconBox, Theme.Radius.md)
	Theme.stroke(iconBox, mode.color, 1, 0.35)
	Util.label(iconBox, {
		Text = mode.glyph,
		Size = UDim2.fromScale(1, 1),
		Align = "Center",
		TextSize = 15,
		Font = Theme.Font.bold,
		TextColor3 = mode.color,
	})
	iconBox.Parent = card

	Util.label(card, {
		Text = mode.title,
		Size = UDim2.fromOffset(116, 20),
		Position = UDim2.fromOffset(52, 18),
		TextSize = 14,
		Font = Theme.Font.bold,
		TextColor3 = Theme.Colors.text,
		Align = "Left",
	})
	Util.label(card, {
		Text = mode.desc,
		Size = UDim2.fromOffset(156, 34),
		Position = UDim2.fromOffset(12, 48),
		TextSize = 10,
		TextColor3 = Theme.Colors.muted,
		Wrapped = true,
		VerticalAlign = "Top",
	})
	Util.button(card, {
		Text = "Открыть",
		Variant = "ghost",
		Size = UDim2.fromOffset(156, 28),
		Position = UDim2.fromOffset(12, 80),
		TextSize = 11,
		OnClick = function()
			api.go(mode.id)
		end,
	})
	return card
end

-------------------------------------------------------------------------------
-- Ежедневный бонус
-------------------------------------------------------------------------------

local function claimDaily()
	if busy then
		return
	end
	busy = true
	if refs.claimButton then
		Util.setEnabled(refs.claimButton, false)
		refs.claimButton.Text = "Получаем..."
	end
	local ok, data = Store.request("daily", {})
	busy = false
	if ok then
		local reward = tonumber(data and data.reward) or 0
		Notice.success("Бонус получен: " .. Util.money(reward))
		if refs.dailyPanel then
			task.spawn(function()
				Anim.flash(refs.dailyPanel, Theme.Colors.gold)
			end)
			task.spawn(function()
				Anim.pop(refs.dailyPanel, 1.02)
			end)
		end
	elseif refs.claimButton then
		Util.setEnabled(refs.claimButton, Store.daily().claimable == true)
		refs.claimButton.Text = "Забрать бонус"
	end
end

-------------------------------------------------------------------------------
-- Создание экрана
-------------------------------------------------------------------------------

function Screen.create(parent, api)
	refs = {}
	api = api or {
		go = function()
			-- без навигации кнопки просто ничего не делают
		end,
	}

	local page = Util.create("Frame", {
		Name = "HomePage",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
	})
	page.Parent = parent
	refs.page = page

	----------------------------------------------------------------------------
	-- Левая колонка
	----------------------------------------------------------------------------
	local left = Util.create("Frame", {
		Name = "Left",
		Size = UDim2.fromOffset(560, 586),
		Position = UDim2.fromOffset(0, 0),
		BackgroundTransparency = 1,
	})
	left.Parent = page

	-- Герой-баннер.
	local hero = Util.panel(left, {
		Name = "Hero",
		Size = UDim2.fromOffset(560, 190),
		BackgroundColor3 = Theme.Colors.surface2,
		Corner = Theme.Radius.xl,
		StrokeColor = Theme.Colors.accent,
		StrokeTransparency = 0.35,
		ClipsDescendants = true,
	})
	Theme.gradient(hero, Theme.fade(Theme.Colors.accent, 0.62), Theme.Colors.surface2, 115)

	local heroBlob = Util.create("Frame", {
		Name = "HeroBlob",
		Size = UDim2.fromOffset(240, 240),
		Position = UDim2.fromOffset(392, 84),
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = Theme.Colors.halloween,
		BackgroundTransparency = 0.9,
		BorderSizePixel = 0,
	})
	Theme.corner(heroBlob, Theme.Radius.pill)
	heroBlob.Parent = hero

	local heroGlow = Util.create("Frame", {
		Name = "HeroGlow",
		Size = UDim2.fromOffset(170, 170),
		Position = UDim2.fromOffset(452, 100),
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = Theme.Colors.accent,
		BackgroundTransparency = 0.88,
		BorderSizePixel = 0,
	})
	Theme.corner(heroGlow, Theme.Radius.pill)
	heroGlow.Parent = hero

	local heroTop = Util.create("Frame", {
		Name = "HeroTopLine",
		Size = UDim2.new(1, -40, 0, 2),
		Position = UDim2.fromOffset(20, 6),
		BackgroundColor3 = Theme.Colors.accent,
		BackgroundTransparency = 0.2,
		BorderSizePixel = 0,
	})
	Theme.gradient(heroTop, Theme.Colors.accent, Theme.Colors.halloween, 0)
	Theme.corner(heroTop, 2)
	heroTop.Parent = hero

	Util.badge(hero, {
		Text = "ХЭЛЛОУИН · СЕЗОН",
		Color = Theme.Colors.halloween,
		TextColor = Theme.Colors.bgDeep,
	}).Position = UDim2.fromOffset(20, 18)

	Util.label(hero, {
		Name = "HeroTitle",
		Text = "FORTBATTLE",
		Size = UDim2.fromOffset(430, 54),
		Position = UDim2.fromOffset(18, 44),
		TextSize = 44,
		Font = Theme.Font.display,
		TextColor3 = Theme.Colors.text,
		Align = "Left",
		Stroke = { Theme.Colors.accent2, 2, 0.25 },
	})
	Util.label(hero, {
		Name = "HeroSubtitle",
		Text = "Тёмный неоновый портал: кейсы, апгрейды и дуэли с ботом. Собирай скины и кирки, прокачивай уровень и забирай FC.",
		Size = UDim2.fromOffset(340, 40),
		Position = UDim2.fromOffset(20, 100),
		TextSize = 12,
		TextColor3 = Theme.Colors.textDim,
		Wrapped = true,
		VerticalAlign = "Top",
	})
	Util.button(hero, {
		Text = "Перейти к кейсам",
		Variant = "primary",
		Size = UDim2.fromOffset(186, 38),
		Position = UDim2.fromOffset(20, 144),
		TextSize = 14,
		OnClick = function()
			api.go("cases")
		end,
	})
	Util.button(hero, {
		Text = "Профиль",
		Variant = "ghost",
		Size = UDim2.fromOffset(116, 38),
		Position = UDim2.fromOffset(216, 144),
		TextSize = 13,
		OnClick = function()
			api.go("profile")
		end,
	})

	local heroIcon = Art.caseIcon("hall", 128)
	heroIcon.AnchorPoint = Vector2.new(1, 0)
	heroIcon.Position = UDim2.new(1, -24, 0, 32)
	heroIcon.Parent = hero

	-- Сетка режимов.
	local grid = Util.create("Frame", {
		Name = "Modes",
		Size = UDim2.fromOffset(560, 246),
		Position = UDim2.fromOffset(0, 204),
		BackgroundTransparency = 1,
	})
	Util.grid(grid, {
		CellSize = UDim2.fromOffset(180, 118),
		CellPadding = UDim2.fromOffset(10, 10),
		MaxCells = 3,
	})
	grid.Parent = left
	for index, mode in ipairs(MODES) do
		makeModeCard(grid, mode, index, api)
	end

	-- Лента дропов.
	refs.feedPanel = Util.panel(left, {
		Name = "Feed",
		Size = UDim2.fromOffset(560, 122),
		Position = UDim2.fromOffset(0, 464),
		BackgroundColor3 = Theme.Colors.surface,
		BackgroundTransparency = 0.3,
		Corner = Theme.Radius.lg,
		StrokeColor = Theme.Colors.lineSoft,
		StrokeTransparency = 0.5,
	})
	Util.label(refs.feedPanel, {
		Text = "Последние дропы",
		Size = UDim2.fromOffset(280, 20),
		Position = UDim2.fromOffset(14, 10),
		TextSize = 14,
		Font = Theme.Font.bold,
		TextColor3 = Theme.Colors.text,
		Align = "Left",
	})
	refs.feedOnline = Util.label(refs.feedPanel, {
		Text = "— онлайн",
		Size = UDim2.fromOffset(220, 18),
		Position = UDim2.new(1, -14, 0, 12),
		AnchorPoint = Vector2.new(1, 0),
		TextSize = 10,
		TextColor3 = Theme.Colors.muted,
		Align = "Right",
	})
	refs.feedList = Util.scroll(refs.feedPanel, {
		Name = "FeedScroll",
		Size = UDim2.new(1, -16, 1, -42),
		Padding = 2,
	})
	refs.feedList.Position = UDim2.fromOffset(8, 34)

	----------------------------------------------------------------------------
	-- Правая колонка
	----------------------------------------------------------------------------
	local right = Util.create("Frame", {
		Name = "Right",
		Size = UDim2.fromOffset(372, 586),
		Position = UDim2.fromOffset(576, 0),
		BackgroundTransparency = 1,
	})
	right.Parent = page

	-- Статистика.
	local statsPanel = Util.panel(right, {
		Name = "Stats",
		Size = UDim2.fromOffset(372, 262),
		BackgroundColor3 = Theme.Colors.surface,
		Corner = Theme.Radius.lg,
		StrokeColor = Theme.Colors.lineSoft,
		StrokeTransparency = 0.45,
	})
	Util.label(statsPanel, {
		Text = "Статистика",
		Size = UDim2.fromOffset(240, 22),
		Position = UDim2.fromOffset(16, 14),
		TextSize = 17,
		Font = Theme.Font.display,
		TextColor3 = Theme.Colors.text,
		Align = "Left",
	})

	local function statTitle(text, y)
		Util.label(statsPanel, {
			Text = text,
			Size = UDim2.fromOffset(160, 20),
			Position = UDim2.fromOffset(16, y),
			TextSize = 12,
			TextColor3 = Theme.Colors.muted,
			Align = "Left",
		})
	end

	local function statValue(y, color, size)
		return Util.label(statsPanel, {
			Text = "—",
			Size = UDim2.fromOffset(196, 20),
			Position = UDim2.new(1, -16, 0, y),
			AnchorPoint = Vector2.new(1, 0),
			TextSize = size or 13,
			Font = Theme.Font.bold,
			TextColor3 = color or Theme.Colors.text,
			Align = "Right",
		})
	end

	statTitle("Баланс", 48)
	refs.statBalance = statValue(48, Theme.Colors.gold, 15)

	statTitle("Уровень", 78)
	refs.statLevel = statValue(78, Theme.Colors.accent, 13)

	refs.xpBar = Util.progressBar(statsPanel, {
		Size = UDim2.fromOffset(240, 6),
		Height = 6,
		Color = Theme.Colors.accent,
		Color2 = Theme.Colors.accent2,
	})
	refs.xpBar.Track.Position = UDim2.fromOffset(16, 106)
	refs.xpText = Util.label(statsPanel, {
		Text = "0%",
		Size = UDim2.fromOffset(88, 16),
		Position = UDim2.new(1, -16, 0, 100),
		AnchorPoint = Vector2.new(1, 0),
		TextSize = 10,
		TextColor3 = Theme.Colors.muted,
		Align = "Right",
	})

	statTitle("Инвентарь", 124)
	refs.statInventory = statValue(124, Theme.Colors.textDim, 12)

	statTitle("Открыто кейсов", 152)
	refs.statOpened = statValue(152, Theme.Colors.text, 13)

	statTitle("Лучший дроп", 180)
	refs.bestName = statValue(180, Theme.Colors.text, 12)
	refs.bestPrice = Util.label(statsPanel, {
		Text = "",
		Size = UDim2.fromOffset(196, 16),
		Position = UDim2.new(1, -16, 0, 200),
		AnchorPoint = Vector2.new(1, 0),
		TextSize = 10,
		TextColor3 = Theme.Colors.gold,
		Align = "Right",
	})

	statTitle("Онлайн", 228)
	refs.statOnline = statValue(228, Theme.Colors.good, 13)

	-- Ежедневный бонус.
	refs.dailyPanel = Util.panel(right, {
		Name = "Daily",
		Size = UDim2.fromOffset(372, 196),
		Position = UDim2.fromOffset(0, 276),
		BackgroundColor3 = Theme.Colors.surface,
		Corner = Theme.Radius.lg,
		StrokeColor = Theme.Colors.gold,
		StrokeTransparency = 0.55,
	})
	Util.label(refs.dailyPanel, {
		Text = "Ежедневный бонус",
		Size = UDim2.fromOffset(240, 22),
		Position = UDim2.fromOffset(14, 14),
		TextSize = 17,
		Font = Theme.Font.display,
		TextColor3 = Theme.Colors.text,
		Align = "Left",
	})
	refs.streak = Util.label(refs.dailyPanel, {
		Text = "Серия: 0",
		Size = UDim2.fromOffset(220, 18),
		Position = UDim2.fromOffset(14, 42),
		TextSize = 12,
		TextColor3 = Theme.Colors.textDim,
		Align = "Left",
	})
	refs.reward = Util.label(refs.dailyPanel, {
		Text = "Награда: —",
		Size = UDim2.fromOffset(150, 18),
		Position = UDim2.new(1, -14, 0, 42),
		AnchorPoint = Vector2.new(1, 0),
		TextSize = 13,
		Font = Theme.Font.bold,
		TextColor3 = Theme.Colors.gold,
		Align = "Right",
	})

	refs.dayPills = {}
	for day = 1, 7 do
		local pill = Util.create("Frame", {
			Name = "Day" .. tostring(day),
			Size = UDim2.fromOffset(40, 22),
			Position = UDim2.fromOffset(14 + (day - 1) * 46, 68),
			BackgroundColor3 = Theme.Colors.surface3,
			BorderSizePixel = 0,
		})
		Theme.corner(pill, Theme.Radius.sm)
		local label = Util.label(pill, {
			Text = tostring(day),
			Size = UDim2.fromScale(1, 1),
			Align = "Center",
			TextSize = 10,
			Font = Theme.Font.bold,
			TextColor3 = Theme.Colors.muted,
		})
		pill.Parent = refs.dailyPanel
		refs.dayPills[day] = { pill = pill, label = label }
	end

	refs.claimButton = Util.button(refs.dailyPanel, {
		Text = "Получаем...",
		Variant = "gold",
		Size = UDim2.fromOffset(344, 40),
		Position = UDim2.fromOffset(14, 104),
		TextSize = 15,
		OnClick = function()
			claimDaily()
		end,
	})
	refs.hint = Util.label(refs.dailyPanel, {
		Text = "Забери бонус, пока серия не сбросилась",
		Size = UDim2.fromOffset(344, 18),
		Position = UDim2.fromOffset(14, 152),
		TextSize = 11,
		TextColor3 = Theme.Colors.muted,
		Align = "Center",
	})

	-- Сервер и честность.
	local serverPanel = Util.panel(right, {
		Name = "Server",
		Size = UDim2.fromOffset(372, 100),
		Position = UDim2.fromOffset(0, 486),
		BackgroundColor3 = Theme.Colors.surface,
		BackgroundTransparency = 0.3,
		Corner = Theme.Radius.lg,
		StrokeColor = Theme.Colors.lineSoft,
		StrokeTransparency = 0.55,
	})
	Util.label(serverPanel, {
		Text = "СЕРВЕР",
		Size = UDim2.fromOffset(200, 14),
		Position = UDim2.fromOffset(14, 12),
		TextSize = 10,
		Font = Theme.Font.bold,
		TextColor3 = Theme.Colors.muted,
		Align = "Left",
	})
	refs.serverOnline = Util.label(serverPanel, {
		Text = "Онлайн: —",
		Size = UDim2.fromOffset(344, 20),
		Position = UDim2.fromOffset(14, 32),
		TextSize = 13,
		Font = Theme.Font.bold,
		TextColor3 = Theme.Colors.text,
		Align = "Left",
	})
	Util.label(serverPanel, {
		Text = "Все броски считаются на сервере · SHA-256 provably fair · v" .. tostring(Config.Version),
		Size = UDim2.fromOffset(344, 28),
		Position = UDim2.fromOffset(14, 56),
		TextSize = 10,
		TextColor3 = Theme.Colors.muted,
		Wrapped = true,
		VerticalAlign = "Top",
	})

	Screen.render(Store.state(), Store.feed())
	return page
end

-------------------------------------------------------------------------------
-- Обновление значений
-------------------------------------------------------------------------------

function Screen.render(state, feed)
	if not refs.page then
		return
	end
	state = state or {}
	feed = feed or {}
	local stats = type(state.stats) == "table" and state.stats or {}

	-- Верхние числа.
	refs.statBalance.Text = Util.money(tonumber(state.coins) or 0)

	local level = tonumber(state.level) or 1
	refs.statLevel.Text = "Ур. " .. tostring(level)

	local xp = tonumber(state.xp) or 0
	local levelStart = tonumber(state.levelStart) or 0
	local levelNext = tonumber(state.levelNext) or 0
	local progress = 0
	if levelNext > levelStart then
		progress = math.clamp((xp - levelStart) / (levelNext - levelStart), 0, 1)
	end
	refs.xpBar.SetProgress(progress)
	refs.xpText.Text = string.format("%d%%", math.floor(progress * 100))

	local inventory = state.inventory
	local count = (type(inventory) == "table") and #inventory or 0
	refs.statInventory.Text = string.format("%d шт · %s", count, Util.money(Store.invValue()))

	refs.statOpened.Text = Util.fmt(tonumber(stats.opened) or 0)

	local best = tonumber(stats.best) or 0
	local bestItem = nil
	if best > 0 then
		for _, item in ipairs(Items.list) do
			if item.p == best then
				bestItem = item
				break
			end
		end
	end
	if bestItem then
		refs.bestName.Text = bestItem.n
		refs.bestName.TextColor3 = Theme.rarityColor(bestItem.r)
		refs.bestPrice.Text = Util.money(best)
	elseif best > 0 then
		refs.bestName.Text = "Дроп за " .. Util.money(best)
		refs.bestName.TextColor3 = Theme.Colors.textDim
		refs.bestPrice.Text = ""
	else
		refs.bestName.Text = "—"
		refs.bestName.TextColor3 = Theme.Colors.muted
		refs.bestPrice.Text = ""
	end

	-- Онлайн.
	local online = tonumber(feed.online)
	local onlineText = online and tostring(online) or "—"
	refs.statOnline.Text = onlineText
	refs.feedOnline.Text = onlineText .. " онлайн"
	refs.serverOnline.Text = "Онлайн: " .. onlineText .. " игроков"

	-- Ежедневный бонус.
	local daily = type(state.daily) == "table" and state.daily or {}
	local streak = tonumber(daily.streak) or 0
	local claimable = daily.claimable == true
	local reward = tonumber(daily.nextReward) or 0
	refs.streak.Text = "Серия: " .. tostring(streak) .. " " .. pluralDays(streak)
	refs.reward.Text = claimable and ("Награда: " .. Util.money(reward)) or "Награда получена"
	Util.setEnabled(refs.claimButton, claimable)
	refs.claimButton.Text = claimable and "Забрать бонус" or "Бонус получен"
	refs.hint.Text = claimable
			and "Забери бонус, чтобы продлить серию"
		or "Возвращайся завтра, чтобы не потерять серию"

	local activeDay = math.clamp(tonumber(daily.dayIndex) or ((streak % 7) + 1), 1, 7)
	for day, ref in pairs(refs.dayPills) do
		local active = (day == activeDay)
		local passed = not claimable and day <= activeDay
		if active then
			ref.pill.BackgroundColor3 = Theme.Colors.gold
			ref.label.TextColor3 = Theme.Colors.bgDeep
		elseif passed then
			ref.pill.BackgroundColor3 = Theme.mix(Theme.Colors.gold, Theme.Colors.surface3, 0.55)
			ref.label.TextColor3 = Theme.Colors.textDim
		else
			ref.pill.BackgroundColor3 = Theme.Colors.surface3
			ref.label.TextColor3 = Theme.Colors.muted
		end
	end

	-- Лента дропов.
	local drops = type(feed.drops) == "table" and feed.drops or {}
	Util.clear(refs.feedList)
	if #drops == 0 then
		Util.label(refs.feedList, {
			Name = "Empty",
			Text = "Пока тихо. Открой первый кейс и попади в ленту!",
			Size = UDim2.new(1, 0, 0, 24),
			TextSize = 11,
			TextColor3 = Theme.Colors.muted,
			Align = "Left",
			LayoutOrder = 1,
		})
	else
		local shown = math.min(8, #drops)
		for index = 1, shown do
			local drop = drops[index]
			local itemId = drop and drop.itemId
			local item = itemId and Items.get(itemId) or nil
			local row = Util.create("Frame", {
				Name = "Drop" .. tostring(index),
				Size = UDim2.new(1, 0, 0, 22),
				BackgroundTransparency = 1,
				LayoutOrder = index,
			})
			row.Parent = refs.feedList

			Util.label(row, {
				Text = tostring(drop and drop.name or "Игрок"),
				Size = UDim2.fromOffset(124, 22),
				Position = UDim2.fromOffset(4, 0),
				TextSize = 10,
				TextColor3 = Theme.Colors.muted,
				Align = "Left",
				Truncate = Enum.TextTruncate.AtEnd,
			})
			Util.label(row, {
				Text = item and item.n or "—",
				Size = UDim2.new(1, -280, 1, 0),
				Position = UDim2.fromOffset(132, 0),
				TextSize = 11,
				Font = Theme.Font.bold,
				TextColor3 = item and Theme.rarityColor(item.r) or Theme.Colors.textDim,
				Align = "Left",
				Truncate = Enum.TextTruncate.AtEnd,
			})
			Util.label(row, {
				Text = dropAgeText(drop and drop.ts),
				Size = UDim2.fromOffset(46, 22),
				Position = UDim2.new(1, -100, 0, 0),
				AnchorPoint = Vector2.new(1, 0),
				TextSize = 9,
				TextColor3 = Theme.Colors.muted,
				Align = "Right",
			})
			Util.label(row, {
				Text = Util.money(item and item.p or 0),
				Size = UDim2.fromOffset(92, 22),
				Position = UDim2.new(1, -4, 0, 0),
				AnchorPoint = Vector2.new(1, 0),
				TextSize = 10,
				Font = Theme.Font.bold,
				TextColor3 = Theme.Colors.gold,
				Align = "Right",
			})
		end
	end
end

return Screen
