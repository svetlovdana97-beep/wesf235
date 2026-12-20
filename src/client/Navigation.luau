--!nonstrict
-- Навигация клиента: фоновая подложка, канвас 1180x680 с UIScale, верхняя панель,
-- левая рельса вкладок и лениво создаваемые экраны.
-- Публичный API: Navigation.init(gui), go(id), refresh(kind), current().

local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("FortBattle")
local Config = require(Shared:WaitForChild("Config"))

-- Navigation.luau лежит ВНУТРИ LocalScript FortBattle (src/client/init.client.luau),
-- поэтому Ui/Screens/Store — это дети script.Parent, а не script.
-- (Заглушка использовала script.Ui — это дало бы attempt to index nil.)
local ClientRoot = script.Parent
if not ClientRoot then
	ClientRoot = script
else
	-- Обычно дети уже на месте; ждём на случай порядка репликации.
	ClientRoot:WaitForChild("Ui", 10)
	ClientRoot:WaitForChild("Screens", 10)
	ClientRoot:WaitForChild("Store", 10)
end

local Theme = require(ClientRoot.Ui.Theme)
local Util = require(ClientRoot.Ui.Util)
local Topbar = require(ClientRoot.Ui.Topbar)
local Store = require(ClientRoot.Store)

local Navigation = {}

-- Порядок и подписи вкладок. Сами модули подключаются в init (с защитой от ошибок).
local SCREEN_MODULES = {
	{ id = "home", module = ClientRoot.Screens.Home, title = "Главная", order = 1, glyph = "◈" },
	{ id = "cases", module = ClientRoot.Screens.Cases, title = "Кейсы", order = 2, glyph = "▣" },
	{ id = "upgrade", module = ClientRoot.Screens.Upgrade, title = "Апгрейд", order = 3, glyph = "▲" },
	{ id = "wheel", module = ClientRoot.Screens.Wheel, title = "Колесо", order = 4, glyph = "◎" },
	{ id = "battles", module = ClientRoot.Screens.Battles, title = "Баттлы", order = 5, glyph = "◆" },
	{ id = "contracts", module = ClientRoot.Screens.Contracts, title = "Контракты", order = 6, glyph = "▤" },
	{ id = "miner", module = ClientRoot.Screens.Miner, title = "Минёр", order = 7, glyph = "◇" },
	{ id = "cards", module = ClientRoot.Screens.Cards, title = "Карточки", order = 8, glyph = "▦" },
	{ id = "profile", module = ClientRoot.Screens.Profile, title = "Профиль", order = 9, glyph = "≡" },
	{ id = "admin", module = ClientRoot.Screens.Admin, title = "Админ", order = 99, glyph = "★" },
}

-- Геометрия канваса (в пикселях канваса, UIScale масштабирует целиком).
local BODY_X = 16
local BODY_Y = 78
local BODY_W = Theme.Canvas.w - 32
local BODY_H = Theme.Canvas.h - BODY_Y - 16
local RAIL_W = 188
local GAP = 12
local CONTENT_X = RAIL_W + GAP
local CONTENT_W = BODY_W - RAIL_W - GAP

local initialized = false
local root, canvas, canvasScale, body, rail, tabList, content, overlay
local entries = {}
local tabWidgets = {}
local currentId = nil
local adminShown = false
local viewportConnection = nil

local api = {
	go = function(id)
		Navigation.go(id)
	end,
}

-------------------------------------------------------------------------------
-- Фон и канвас
-------------------------------------------------------------------------------

local function makeBlob(parent, color, pixels, position, transparency)
	local blob = Util.create("Frame", {
		Name = "Blob",
		Size = UDim2.fromOffset(pixels, pixels),
		Position = position,
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = color,
		BackgroundTransparency = transparency or 0.9,
		BorderSizePixel = 0,
	})
	Theme.corner(blob, Theme.Radius.pill)
	blob.Parent = parent
	return blob
end

local function fitCanvas()
	if not canvasScale then
		return
	end
	local viewport = Vector2.new(1920, 1080)
	local camera = workspace.CurrentCamera
	if camera then
		viewport = camera.ViewportSize
	end
	if viewport.X <= 0 or viewport.Y <= 0 then
		viewport = Vector2.new(1920, 1080)
	end
	local value = math.min(viewport.X / Theme.Canvas.w, viewport.Y / Theme.Canvas.h) * 0.96
	canvasScale.Scale = math.max(0.3, value)
end

local function watchCamera()
	if viewportConnection then
		viewportConnection:Disconnect()
		viewportConnection = nil
	end
	local camera = workspace.CurrentCamera
	if camera then
		viewportConnection = camera:GetPropertyChangedSignal("ViewportSize"):Connect(fitCanvas)
	end
	fitCanvas()
end

-------------------------------------------------------------------------------
-- Рельса вкладок
-------------------------------------------------------------------------------

local function makeTab(entry)
	local tab = Util.create("TextButton", {
		Name = "Tab_" .. entry.id,
		Size = UDim2.new(1, 0, 0, 44),
		BackgroundColor3 = Theme.Colors.surface2,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
	})
	Theme.corner(tab, Theme.Radius.md)
	Theme.stroke(tab, Theme.Colors.lineSoft, 1, 0.5)
	local gradient = Theme.gradient(tab, Theme.Colors.accent, Theme.Colors.accent2, 90)
	gradient.Enabled = false

	local glyph = Util.label(tab, {
		Name = "Glyph",
		Text = entry.glyph,
		Size = UDim2.fromOffset(26, 26),
		Position = UDim2.fromOffset(12, 9),
		Align = "Center",
		TextSize = 16,
		Font = Theme.Font.bold,
		TextColor3 = Theme.Colors.accent2,
	})
	local title = Util.label(tab, {
		Name = "Title",
		Text = entry.title,
		Size = UDim2.new(1, -52, 1, 0),
		Position = UDim2.fromOffset(44, 0),
		TextSize = 14,
		Font = Theme.Font.bold,
		TextColor3 = Theme.Colors.textDim,
		Align = "Left",
		Truncate = Enum.TextTruncate.AtEnd,
	})
	local bar = Util.create("Frame", {
		Name = "ActiveBar",
		Size = UDim2.fromOffset(3, 22),
		Position = UDim2.fromOffset(0, 11),
		BackgroundColor3 = Theme.Colors.text,
		BorderSizePixel = 0,
		Visible = false,
	})
	Theme.corner(bar, 2)
	bar.Parent = tab

	tabWidgets[entry.id] = {
		tab = tab,
		gradient = gradient,
		glyph = glyph,
		title = title,
		bar = bar,
		stroke = tab:FindFirstChildOfClass("UIStroke"),
		active = false,
	}

	tab.MouseButton1Click:Connect(function()
		Navigation.go(entry.id)
	end)
	tab.MouseEnter:Connect(function()
		local widget = tabWidgets[entry.id]
		if widget and not widget.active then
			tab.BackgroundTransparency = 0.72
		end
	end)
	tab.MouseLeave:Connect(function()
		local widget = tabWidgets[entry.id]
		if widget and not widget.active then
			tab.BackgroundTransparency = 1
		end
	end)
	tab.Parent = tabList
end

local function updateTabs()
	for id, widget in pairs(tabWidgets) do
		local active = (id == currentId)
		widget.active = active
		widget.tab.BackgroundTransparency = active and 0 or 1
		widget.gradient.Enabled = active
		widget.bar.Visible = active
		widget.title.TextColor3 = active and Theme.Colors.text or Theme.Colors.textDim
		widget.glyph.TextColor3 = active and Theme.Colors.text or Theme.Colors.accent2
		if widget.stroke then
			widget.stroke.Color = active and Theme.Colors.accent or Theme.Colors.lineSoft
			widget.stroke.Transparency = active and 0.1 or 0.5
		end
	end
end

local function rebuildTabs()
	if not tabList then
		return
	end
	for _, child in ipairs(tabList:GetChildren()) do
		child:Destroy()
	end
	tabWidgets = {}

	local list = {}
	for id, entry in pairs(entries) do
		if id ~= "admin" or Store.isAdmin() then
			table.insert(list, entry)
		end
	end
	table.sort(list, function(a, b)
		return a.order < b.order
	end)
	for _, entry in ipairs(list) do
		makeTab(entry)
	end
	adminShown = Store.isAdmin()
	updateTabs()
end

-------------------------------------------------------------------------------
-- Экраны
-------------------------------------------------------------------------------

local function fallbackPage(title, message)
	local page = Util.create("Frame", {
		Name = "FallbackPage",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
	})
	Util.label(page, {
		Text = title,
		Size = UDim2.new(1, 0, 0, 34),
		TextSize = 24,
		Font = Theme.Font.display,
		TextColor3 = Theme.Colors.text,
	})
	Util.label(page, {
		Text = message or "Экран в разработке",
		Size = UDim2.new(1, 0, 0, 0),
		Position = UDim2.fromOffset(0, 44),
		TextSize = 13,
		TextColor3 = Theme.Colors.muted,
		Wrapped = true,
	})
	page.Parent = content
	return page
end

local function ensurePage(id)
	local entry = entries[id]
	if not entry then
		return nil
	end
	if entry.page then
		return entry.page
	end
	local page = nil
	local module = entry.module
	if module and type(module.create) == "function" then
		local ok, result = pcall(module.create, content, api)
		if ok and typeof(result) == "Instance" then
			page = result
		else
			warn("FortBattle: экран " .. tostring(id) .. " не создался: " .. tostring(result))
		end
	end
	if not page then
		page = fallbackPage(entry.title, "Экран временно недоступен")
	end
	if page.Parent == nil then
		page.Parent = content
	end
	page.Visible = false
	entry.page = page
	return page
end

local function playTransition()
	if not overlay or not content then
		return
	end
	overlay.Visible = true
	overlay.BackgroundTransparency = 0.06
	content.Position = UDim2.fromOffset(CONTENT_X, 12)

	TweenService:Create(
		overlay,
		TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ BackgroundTransparency = 1 }
	):Play()
	TweenService:Create(
		content,
		TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Position = UDim2.fromOffset(CONTENT_X, 0) }
	):Play()
	task.delay(0.2, function()
		if overlay then
			overlay.Visible = false
		end
	end)
end

function Navigation.go(id)
	if not initialized then
		return
	end
	local entry = entries[id]
	if not entry then
		return
	end
	if id == "admin" and not Store.isAdmin() then
		return
	end
	local page = ensurePage(id)
	if not page then
		return
	end
	if currentId == id then
		page.Visible = true
		updateTabs()
		Navigation.refresh()
		return
	end

	-- Необязательный хук onHide у покидаемого экрана.
	local previous = entries[currentId]
	if previous and previous.module and type(previous.module.onHide) == "function" then
		local ok, err = pcall(previous.module.onHide)
		if not ok then
			warn("FortBattle: onHide экрана " .. tostring(currentId) .. " упал: " .. tostring(err))
		end
	end

	currentId = id
	for otherId, other in pairs(entries) do
		if other.page then
			other.page.Visible = (otherId == id)
		end
	end
	page.Visible = true
	updateTabs()
	playTransition()
	Navigation.refresh()
end

function Navigation.current()
	return currentId
end

function Navigation.refresh(kind)
	if not initialized then
		return
	end
	Topbar.refresh(Store.state(), Store.feed())

	local isAdmin = Store.isAdmin()
	if isAdmin ~= adminShown then
		rebuildTabs()
	end
	if currentId == "admin" and not isAdmin then
		Navigation.go("home")
		return
	end

	local entry = entries[currentId]
	if entry and entry.page and entry.module and type(entry.module.render) == "function" then
		local ok, err = pcall(entry.module.render, Store.state(), Store.feed())
		if not ok then
			warn("FortBattle: экран " .. tostring(currentId) .. " упал при отрисовке: " .. tostring(err))
		end
	end
end

-------------------------------------------------------------------------------
-- Инициализация
-------------------------------------------------------------------------------

function Navigation.init(gui)
	if initialized then
		return
	end
	initialized = true

	root = Util.create("Frame", {
		Name = "FortBattleRoot",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Theme.Colors.bg,
		BorderSizePixel = 0,
	})
	root.Parent = gui

	-- Фон: глубокий градиент и мягкие цветные пятна.
	local backdrop = Util.create("Frame", {
		Name = "Backdrop",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Theme.Colors.bgDeep,
		BorderSizePixel = 0,
	})
	backdrop.Parent = root
	Theme.gradient(backdrop, Theme.Colors.bgDeep, Theme.Colors.bg, 125)
	makeBlob(root, Theme.Colors.accent, 820, UDim2.fromScale(0.08, 0.16), 0.93)
	makeBlob(root, Theme.Colors.accent2, 680, UDim2.fromScale(0.94, 0.82), 0.93)
	makeBlob(root, Theme.Colors.halloween, 520, UDim2.fromScale(0.8, 0.08), 0.95)

	-- Канвас с масштабом.
	canvas = Util.create("Frame", {
		Name = "Canvas",
		Size = UDim2.fromOffset(Theme.Canvas.w, Theme.Canvas.h),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundColor3 = Theme.Colors.bg,
		BorderSizePixel = 0,
		ClipsDescendants = true,
	})
	Theme.corner(canvas, 22)
	Theme.stroke(canvas, Theme.Colors.line, 1, 0.5)
	canvas.Parent = root

	local canvasBackground = Util.create("Frame", {
		Name = "CanvasBackground",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Theme.Colors.bg,
		BorderSizePixel = 0,
	})
	canvasBackground.Parent = canvas
	Theme.gradient(canvasBackground, Theme.Colors.bgDeep, Theme.fade(Theme.Colors.bgGlow, 0.35), 135)

	canvasScale = Instance.new("UIScale")
	canvasScale.Parent = canvas
	canvasScale.Scale = 1
	watchCamera()
	workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(watchCamera)

	-- Верхняя панель.
	local topbar = Topbar.create(canvas)
	topbar.Position = UDim2.fromOffset(0, 0)
	topbar.Size = UDim2.new(1, 0, 0, 64)
	Topbar.setDailyHandler(function()
		Store.request("daily", {})
	end)

	-- Тело интерфейса: рельса + контент.
	body = Util.create("Frame", {
		Name = "Body",
		Size = UDim2.fromOffset(BODY_W, BODY_H),
		Position = UDim2.fromOffset(BODY_X, BODY_Y),
		BackgroundTransparency = 1,
	})
	body.Parent = canvas

	rail = Util.panel(body, {
		Name = "Rail",
		Size = UDim2.fromOffset(RAIL_W, BODY_H),
		BackgroundColor3 = Theme.Colors.surface,
		BackgroundTransparency = 0.35,
		Corner = Theme.Radius.lg,
		StrokeColor = Theme.Colors.lineSoft,
		StrokeTransparency = 0.4,
	})
	Util.label(rail, {
		Name = "RailTitle",
		Text = "РАЗДЕЛЫ",
		Size = UDim2.new(1, -24, 0, 16),
		Position = UDim2.fromOffset(14, 12),
		TextSize = 10,
		Font = Theme.Font.bold,
		TextColor3 = Theme.Colors.muted,
	})
	Util.label(rail, {
		Name = "RailVersion",
		Text = "v" .. tostring(Config.Version) .. " · FortBattle",
		Size = UDim2.new(1, -20, 0, 16),
		Position = UDim2.new(0, 12, 1, -24),
		TextSize = 10,
		TextColor3 = Theme.Colors.muted,
		Align = "Left",
	})

	tabList = Util.create("Frame", {
		Name = "Tabs",
		Size = UDim2.new(1, -16, 1, -52),
		Position = UDim2.fromOffset(8, 34),
		BackgroundTransparency = 1,
	})
	Util.list(tabList, { Padding = 6, Direction = "Vertical" })
	tabList.Parent = rail

	content = Util.create("Frame", {
		Name = "Content",
		Size = UDim2.fromOffset(CONTENT_W, BODY_H),
		Position = UDim2.fromOffset(CONTENT_X, 0),
		BackgroundTransparency = 1,
		ClipsDescendants = true,
	})
	content.Parent = body

	overlay = Util.create("Frame", {
		Name = "Transition",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Theme.Colors.bg,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 80,
	})
	overlay.Parent = content

	-- Загружаем модули экранов: упавший экран не должен ломать навигацию.
	for _, descriptor in ipairs(SCREEN_MODULES) do
		local ok, module = pcall(require, descriptor.module)
		if ok and type(module) == "table" and type(module.create) == "function" then
			local id = module.id or descriptor.id
			entries[id] = {
				id = id,
				module = module,
				page = nil,
				title = module.title or descriptor.title,
				order = tonumber(module.order) or descriptor.order,
				glyph = descriptor.glyph,
			}
		else
			warn("FortBattle: модуль экрана " .. tostring(descriptor.id) .. " не загрузился: " .. tostring(module))
			entries[descriptor.id] = {
				id = descriptor.id,
				module = nil,
				page = nil,
				title = descriptor.title,
				order = descriptor.order,
				glyph = descriptor.glyph,
			}
		end
	end

	rebuildTabs()
	Navigation.go("home")
end

return Navigation
