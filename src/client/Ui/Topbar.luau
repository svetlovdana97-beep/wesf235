--!nonstrict
-- Верхняя панель: логотип, ник, уровень с XP-баром, баланс, онлайн, бонус, админ.
-- Создаётся один раз из Navigation; Topbar.refresh только обновляет значения.

local TweenService = game:GetService("TweenService")

local Theme = require(script.Parent.Theme)
local Util = require(script.Parent.Util)
local Art = require(script.Parent.Art)

local Topbar = {}

local refs = {}
local dailyHandler = nil
local lastCoins = nil

local function makeDivider(parent, x)
	local line = Util.create("Frame", {
		Name = "Divider",
		Size = UDim2.fromOffset(1, 30),
		Position = UDim2.fromOffset(x, 17),
		BackgroundColor3 = Theme.Colors.line,
		BackgroundTransparency = 0.35,
		BorderSizePixel = 0,
	})
	line.Parent = parent
	return line
end

local function pulseBalance()
	if not refs.balanceGroup then
		return
	end
	local scale = refs.balanceGroup:FindFirstChildOfClass("UIScale")
	if not scale then
		scale = Instance.new("UIScale")
		scale.Parent = refs.balanceGroup
	end
	scale.Scale = 1.08
	local tween = TweenService:Create(
		scale,
		TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Scale = 1 }
	)
	tween:Play()
end

function Topbar.create(parent)
	refs = {}

	local bar = Util.create("Frame", {
		Name = "Topbar",
		Size = UDim2.new(1, 0, 0, 64),
		BackgroundColor3 = Theme.Colors.surface,
		BorderSizePixel = 0,
	})
	bar.Parent = parent
	Theme.gradient(bar, Theme.Colors.surface2, Theme.Colors.surface, 90)
	refs.bar = bar

	-- Нижняя неоновая линия.
	local line = Util.create("Frame", {
		Name = "BottomLine",
		Size = UDim2.new(1, 0, 0, 1),
		Position = UDim2.new(0, 0, 1, -1),
		BackgroundColor3 = Theme.Colors.accent,
		BackgroundTransparency = 0.6,
		BorderSizePixel = 0,
	})
	Theme.gradient(line, Theme.Colors.accent, Theme.Colors.accent2, 0)
	line.Parent = bar

	-- Логотип: ромб с градиентом + вордмарк.
	local mark = Util.create("Frame", {
		Name = "LogoMark",
		Size = UDim2.fromOffset(36, 36),
		Position = UDim2.fromOffset(20, 14),
		BackgroundColor3 = Theme.Colors.accent,
		BorderSizePixel = 0,
	})
	Theme.corner(mark, Theme.Radius.md)
	Theme.gradient(mark, Theme.Colors.accent, Theme.Colors.accent2, 45)
	Theme.stroke(mark, Theme.Colors.accent2, 1.5, 0.2)
	Util.label(mark, {
		Text = "◆",
		Size = UDim2.fromScale(1, 1),
		Align = "Center",
		TextSize = 18,
		Font = Theme.Font.display,
		TextColor3 = Color3.fromRGB(255, 255, 255),
	})
	mark.Parent = bar

	Util.label(bar, {
		Name = "Wordmark",
		Text = "FORTBATTLE",
		Size = UDim2.fromOffset(210, 36),
		Position = UDim2.fromOffset(66, 14),
		TextSize = 24,
		Font = Theme.Font.display,
		TextColor3 = Theme.Colors.text,
		Align = "Left",
		Stroke = { Theme.Colors.accent, 1.5, 0.35 },
	})

	makeDivider(bar, 258)

	-- Ник и уровень.
	refs.nameLabel = Util.label(bar, {
		Name = "Nick",
		Text = "@игрок",
		Size = UDim2.fromOffset(230, 20),
		Position = UDim2.fromOffset(276, 10),
		TextSize = 13,
		TextColor3 = Theme.Colors.textDim,
		Align = "Left",
		Truncate = Enum.TextTruncate.AtEnd,
	})
	refs.levelLabel = Util.label(bar, {
		Name = "Level",
		Text = "УР. 1",
		Size = UDim2.fromOffset(58, 18),
		Position = UDim2.fromOffset(276, 32),
		TextSize = 12,
		Font = Theme.Font.bold,
		TextColor3 = Theme.Colors.accent,
		Align = "Left",
	})
	local xp = Util.progressBar(bar, {
		Size = UDim2.fromOffset(134, 6),
		Height = 6,
		Color = Theme.Colors.accent,
		Color2 = Theme.Colors.accent2,
	})
	xp.Track.Position = UDim2.fromOffset(338, 38)
	refs.xpBar = xp

	-- Админ-бейдж (виден только админу).
	refs.adminBadge = Util.badge(bar, {
		Text = "АДМИН",
		Color = Theme.Colors.gold,
		TextColor = Theme.Colors.bgDeep,
	})
	refs.adminBadge.AnchorPoint = Vector2.new(1, 0.5)
	refs.adminBadge.Position = UDim2.new(1, -504, 0.5, 0)
	refs.adminBadge.Visible = false

	-- Онлайн.
	local online = Util.create("Frame", {
		Name = "Online",
		Size = UDim2.fromOffset(130, 24),
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -366, 0.5, 0),
		BackgroundTransparency = 1,
	})
	online.Parent = bar
	refs.onlineDot = Util.create("Frame", {
		Name = "Dot",
		Size = UDim2.fromOffset(8, 8),
		Position = UDim2.new(0, 0, 0.5, 0),
		AnchorPoint = Vector2.new(0, 0.5),
		BackgroundColor3 = Theme.Colors.good,
		BorderSizePixel = 0,
	})
	Theme.corner(refs.onlineDot, Theme.Radius.pill)
	refs.onlineDot.Parent = online
	refs.onlineLabel = Util.label(online, {
		Text = "— онлайн",
		Size = UDim2.new(1, -16, 1, 0),
		Position = UDim2.fromOffset(16, 0),
		TextSize = 12,
		TextColor3 = Theme.Colors.muted,
		Align = "Left",
	})

	-- Баланс.
	local balanceGroup = Util.create("Frame", {
		Name = "Balance",
		Size = UDim2.fromOffset(200, 32),
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -148, 0.5, 0),
		BackgroundTransparency = 1,
	})
	balanceGroup.Parent = bar
	refs.balanceGroup = balanceGroup
	local coin = Art.coin(20)
	coin.Parent = balanceGroup
	coin.AnchorPoint = Vector2.new(0, 0.5)
	coin.Position = UDim2.new(1, -20, 0.5, 0)
	refs.balanceLabel = Util.label(balanceGroup, {
		Text = "0 FC",
		Size = UDim2.new(1, -30, 1, 0),
		TextSize = 17,
		Font = Theme.Font.display,
		TextColor3 = Theme.Colors.gold,
		Align = "Right",
	})

	-- Кнопка ежедневного бонуса с индикатором.
	refs.dailyButton = Util.button(bar, {
		Name = "DailyButton",
		Text = "Бонус",
		Variant = "gold",
		Size = UDim2.fromOffset(112, 34),
		TextSize = 13,
		Position = UDim2.new(1, -20, 0.5, 0),
		AnchorPoint = Vector2.new(1, 0.5),
		OnClick = function()
			if dailyHandler then
				task.spawn(dailyHandler)
			end
		end,
	})
	refs.dailyDot = Util.create("Frame", {
		Name = "DailyDot",
		Size = UDim2.fromOffset(10, 10),
		Position = UDim2.new(1, -2, 0, 2),
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = Theme.Colors.bad,
		BorderSizePixel = 0,
		Visible = false,
	})
	Theme.corner(refs.dailyDot, Theme.Radius.pill)
	Theme.stroke(refs.dailyDot, Theme.Colors.surface, 1.5, 0)
	refs.dailyDot.Parent = refs.dailyButton

	lastCoins = nil
	Topbar.refresh(nil, nil)
	return bar
end

function Topbar.refresh(state, feed)
	if not refs.bar and not refs.balanceLabel then
		return
	end
	state = state or {}
	feed = feed or {}

	local userName = state.userName
	if type(userName) ~= "string" or userName == "" then
		userName = "@игрок"
	elseif string.sub(userName, 1, 1) ~= "@" then
		userName = "@" .. userName
	end
	refs.nameLabel.Text = userName

	local level = tonumber(state.level) or 1
	refs.levelLabel.Text = "УР. " .. tostring(level)

	local xp = tonumber(state.xp) or 0
	local levelStart = tonumber(state.levelStart) or 0
	local levelNext = tonumber(state.levelNext) or 0
	local progress = 0
	if levelNext > levelStart then
		progress = math.clamp((xp - levelStart) / (levelNext - levelStart), 0, 1)
	end
	refs.xpBar.SetProgress(progress)

	local coins = tonumber(state.coins) or 0
	refs.balanceLabel.Text = Util.money(coins)
	if lastCoins ~= nil and coins > lastCoins then
		pulseBalance()
	end
	lastCoins = coins

	local online = tonumber(feed.online)
	if online then
		refs.onlineLabel.Text = tostring(online) .. " онлайн"
		refs.onlineDot.BackgroundColor3 = online > 0 and Theme.Colors.good or Theme.Colors.muted
	else
		refs.onlineLabel.Text = "— онлайн"
		refs.onlineDot.BackgroundColor3 = Theme.Colors.muted
	end

	local daily = state.daily
	refs.dailyDot.Visible = type(daily) == "table" and daily.claimable == true
	refs.adminBadge.Visible = state.admin == true
end

function Topbar.setDailyHandler(handler)
	dailyHandler = handler
end

return Topbar
