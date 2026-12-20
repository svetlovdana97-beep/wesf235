--!nonstrict
-- Экран «Админ»: правка весов редкостей и предметов кейса (оверрайды шансов).
-- Доступен только админам; итоговые шансы всё равно считает сервер.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("FortBattle")
local Cases = require(Shared:WaitForChild("Cases"))
local Formulas = require(Shared:WaitForChild("Formulas"))

local Theme = require(script.Parent.Parent.Ui.Theme)
local Util = require(script.Parent.Parent.Ui.Util)
local Anim = require(script.Parent.Parent.Anim)
local Store = require(script.Parent.Parent.Store)
local Notice = require(script.Parent.Parent.Ui.Notice)

local Screen = {
	id = "admin",
	title = "Админ",
	order = 99,
	page = nil,
}

local S = {
	api = nil,
	ui = {},
	caseId = nil,
	overrides = { cases = {} },
	drafts = {},
	loaded = false,
	loading = false,
	saving = false,
	wInputs = {},
	itemInputs = {},
	poolButtons = {},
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

local function rarityKeys()
	return Theme.RarityOrder or { "c", "r", "e", "l", "m" }
end

local function caseOverrides(caseId)
	local cases = S.overrides.cases
	if type(cases) ~= "table" then
		return {}
	end
	local override = cases[caseId]
	if type(override) ~= "table" then
		return {}
	end
	return override
end

-- Черновик правок кейса: строки из полей ввода + флаги «в пуле»
local function makeDraft(caseId)
	local case = Cases.get(caseId)
	local override = caseOverrides(caseId)
	local draft = { caseId = caseId, w = {}, items = {}, pool = {} }

	for _, rarity in ipairs(rarityKeys()) do
		if case and case.w and case.w[rarity] ~= nil then
			local value = override.w and override.w[rarity]
			draft.w[rarity] = (value ~= nil) and tostring(value) or ""
		end
	end
	if type(override.items) == "table" then
		for itemId, value in pairs(override.items) do
			draft.items[itemId] = tostring(value)
		end
	end

	local included = {}
	if type(override.pool) == "table" and #override.pool > 0 then
		for _, itemId in ipairs(override.pool) do
			included[itemId] = true
		end
	else
		for _, item in ipairs(Formulas.casePool(case)) do
			included[item.id] = true
		end
	end
	draft.pool = included
	return draft
end

local function currentDraft()
	if not S.caseId then
		return nil
	end
	if not S.drafts[S.caseId] then
		S.drafts[S.caseId] = makeDraft(S.caseId)
	end
	return S.drafts[S.caseId]
end

local function effectiveWeightText(case, rarity)
	local weights = Formulas.effectiveWeights(case, caseOverrides(S.caseId))
	local value = weights and weights[rarity]
	if value == nil then
		return "авто"
	end
	return string.format("авто: %.1f", value)
end

--------------------------------------------------------------------------------
-- Загрузка и сохранение
--------------------------------------------------------------------------------

local function loadState()
	if S.loading then
		return
	end
	S.loading = true
	setText(S.ui.status, "Загрузка настроек…")
	local ok, result = Store.request("adminState", {}, { silent = true })
	S.loading = false
	if not ok or type(result) ~= "table" then
		setText(S.ui.status, "Не удалось загрузить настройки")
		return
	end
	S.overrides = type(result.overrides) == "table" and result.overrides or { cases = {} }
	if type(S.overrides.cases) ~= "table" then
		S.overrides.cases = {}
	end
	S.loaded = true
	S.drafts = {}
	if not S.caseId or not Cases.get(S.caseId) then
		S.caseId = Cases.list[1] and Cases.list[1].id or nil
	end
	setText(S.ui.status, "Настройки загружены")
	if S.caseId then
		Screen.buildCaseEditor(S.caseId)
	end
end

local function saveOverrides()
	if S.saving then
		return
	end
	local caseId = S.caseId
	local case = caseId and Cases.get(caseId) or nil
	local draft = caseId and currentDraft() or nil
	if not case or not draft then
		setText(S.ui.status, "Кейс не выбран")
		return
	end

	local caseOverride = {}
	local weights = {}
	for rarity, text in pairs(draft.w) do
		local number = tonumber(text)
		if number ~= nil and number >= 0 then
			weights[rarity] = number
		end
	end
	if next(weights) then
		caseOverride.w = weights
	end

	local items = {}
	for itemId, text in pairs(draft.items) do
		local number = tonumber(text)
		if number ~= nil and number >= 0 then
			items[itemId] = number
		end
	end
	if next(items) then
		caseOverride.items = items
	end

	-- Пул: если отмечены все предметы — оставляем «авто» (pool = nil)
	local full = true
	local pool = {}
	for _, item in ipairs(Formulas.casePool(case)) do
		if draft.pool[item.id] then
			table.insert(pool, item.id)
		else
			full = false
		end
	end
	if #pool == 0 then
		setText(S.ui.status, "Ошибка: пул пуст — отметь хотя бы один предмет")
		Notice.error("Пул кейса не может быть пустым")
		return
	end
	if not full then
		caseOverride.pool = pool
	end

	if next(caseOverride) then
		S.overrides.cases[caseId] = caseOverride
	else
		S.overrides.cases[caseId] = nil
	end

	S.saving = true
	setEnabled(S.ui.saveBtn, false)
	setText(S.ui.status, "Сохраняю…")
	local ok, result = Store.request("adminSave", { overrides = S.overrides })
	S.saving = false
	setEnabled(S.ui.saveBtn, true)

	if not ok then
		setText(S.ui.status, "Ошибка запроса — попробуй ещё раз")
		return
	end
	if type(result) == "table" and result.ok == false then
		local reason = tostring(result.err or "ошибка сервера")
		setText(S.ui.status, "Ошибка: " .. reason)
		Notice.error("Не получилось сохранить: " .. reason)
		return
	end

	setText(S.ui.status, "Сохранено")
	Notice.success("Шансы кейса сохранены")
	S.drafts[caseId] = nil
	Screen.buildCaseEditor(caseId)
	Anim.burst(S.page, Theme.Colors.good, 10)
end

--------------------------------------------------------------------------------
-- Вёрстка редактора кейса
--------------------------------------------------------------------------------

local function buildWeights(case)
	local box = S.ui.weightsBox
	if not box then
		return
	end
	Util.clear(box)
	S.wInputs = {}
	local draft = currentDraft()
	local index = 0
	for _, rarity in ipairs(rarityKeys()) do
		if case.w and case.w[rarity] ~= nil then
			index = index + 1
			local row = Util.create("Frame", {
				Name = "Rarity" .. rarity,
				Size = UDim2.new(1, 0, 0, 26),
				Position = UDim2.fromOffset(0, (index - 1) * 28),
				BackgroundTransparency = 1,
			})
			row.Parent = box

			local dot = Util.create("Frame", {
				Name = "Dot",
				Size = UDim2.fromOffset(10, 10),
				Position = UDim2.fromOffset(0, 8),
				BackgroundColor3 = Theme.rarityColor(rarity),
				BorderSizePixel = 0,
			})
			Theme.corner(dot, Theme.Radius.pill)
			dot.Parent = row

			Util.label(row, {
				Text = Theme.rarityName(rarity),
				Size = UDim2.fromOffset(150, 20),
				Position = UDim2.fromOffset(16, 3),
				TextSize = 12,
				TextColor3 = Theme.rarityColor(rarity),
				Font = Theme.Font.bold,
			})

			local holder = Util.create("Frame", {
				Size = UDim2.fromOffset(90, 26),
				Position = UDim2.fromOffset(180, 0),
				BackgroundTransparency = 1,
			})
			holder.Parent = row
			local input = Util.textInput(holder, {
				Numeric = true,
				Size = UDim2.fromScale(1, 1),
				Placeholder = "авто",
				Text = draft.w[rarity] or "",
				OnChanged = function(text)
					local active = currentDraft()
					if active then
						active.w[rarity] = text
					end
				end,
			})
			S.wInputs[rarity] = input

			Util.label(row, {
				Text = effectiveWeightText(case, rarity),
				Size = UDim2.fromOffset(200, 20),
				Position = UDim2.fromOffset(280, 3),
				TextSize = 11,
				TextColor3 = Theme.Colors.muted,
			})
		end
	end
end

local function buildItems(case)
	local scroll = S.ui.itemsScroll
	if not scroll then
		return
	end
	Util.clear(scroll)
	S.itemInputs = {}
	S.poolButtons = {}
	local draft = currentDraft()
	local pool = Formulas.casePool(case)

	if #pool == 0 then
		Util.empty(scroll, "В пуле этого кейса нет предметов")
		return
	end

	for index, item in ipairs(pool) do
		local row = Util.create("Frame", {
			Name = "Item" .. tostring(item.id),
			Size = UDim2.new(1, 0, 0, 32),
			BackgroundTransparency = 1,
			LayoutOrder = index,
		})
		row.Parent = scroll

		Util.label(row, {
			Text = item.n,
			Size = UDim2.fromOffset(236, 22),
			Position = UDim2.fromOffset(0, 5),
			TextSize = 12,
			TextColor3 = Theme.rarityColor(item.r),
		})
		Util.label(row, {
			Text = Util.money(item.p),
			Size = UDim2.fromOffset(110, 22),
			Position = UDim2.fromOffset(240, 5),
			TextSize = 11,
			TextColor3 = Theme.Colors.gold,
		})

		local holder = Util.create("Frame", {
			Size = UDim2.fromOffset(90, 26),
			Position = UDim2.fromOffset(356, 3),
			BackgroundTransparency = 1,
		})
		holder.Parent = row
		local input = Util.textInput(holder, {
			Numeric = true,
			Size = UDim2.fromScale(1, 1),
			Placeholder = "авто",
			Text = draft.items[item.id] or "",
			OnChanged = function(text)
				local active = currentDraft()
				if active then
					active.items[item.id] = text
				end
			end,
		})
		S.itemInputs[item.id] = input

		local inPool = draft.pool[item.id] == true
		local toggle
		toggle = Util.button(row, {
			Text = inPool and "в пуле" or "вне пула",
			Variant = inPool and "good" or "danger",
			Size = UDim2.fromOffset(140, 26),
			TextSize = 11,
			Position = UDim2.fromOffset(456, 3),
			OnClick = function()
				local active = currentDraft()
				if not active then
					return
				end
				local now = not (active.pool[item.id] == true)
				active.pool[item.id] = now
				setText(toggle, now and "в пуле" or "вне пула")
				toggle.BackgroundColor3 = now and Theme.Colors.good or Theme.Colors.bad
			end,
		})
		if not inPool then
			toggle.BackgroundColor3 = Theme.Colors.bad
		end
		S.poolButtons[item.id] = toggle
	end
end

--------------------------------------------------------------------------------
-- Вёрстка экрана
--------------------------------------------------------------------------------

local function buildAccessPanel(page)
	local panel = Util.panel(page, {
		Size = UDim2.fromOffset(460, 190),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 140),
		BackgroundColor3 = Theme.Colors.surface2,
		Visible = false,
		Pad = 18,
	})
	S.ui.accessPanel = panel

	Util.label(panel, {
		Text = "Нет доступа",
		Size = UDim2.new(1, 0, 0, 30),
		Align = "Center",
		TextSize = 22,
		Font = Theme.Font.display,
		TextColor3 = Theme.Colors.bad,
	})
	Util.label(panel, {
		Text = "Админ-панель открыта только для ID из Config.AdminUserIds. Твой профиль не в списке — вернись к остальным вкладкам.",
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		Position = UDim2.fromOffset(0, 44),
		TextSize = 12,
		TextColor3 = Theme.Colors.muted,
		Wrapped = true,
	})
end

local function buildCaseList(page)
	local panel = Util.panel(page, {
		Size = UDim2.fromOffset(280, 526),
		Position = UDim2.fromOffset(0, 62),
		List = { Padding = 8 },
		Pad = 14,
	})
	S.ui.caseListPanel = panel

	Util.label(panel, {
		Text = "Кейс",
		Size = UDim2.new(1, 0, 0, 18),
		TextSize = 12,
		Font = Theme.Font.bold,
		TextColor3 = Theme.Colors.muted,
		LayoutOrder = 1,
	})
	S.ui.caseChips = Util.create("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		LayoutOrder = 2,
	})
	Util.list(S.ui.caseChips, { Padding = 6 })
	S.ui.caseChips.Parent = panel

	Util.separator(panel, { LayoutOrder = 3 })

	S.ui.status = Util.label(panel, {
		Text = "Загрузка настроек…",
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		TextSize = 11,
		TextColor3 = Theme.Colors.textDim,
		Wrapped = true,
		LayoutOrder = 4,
	})

	S.ui.saveBtn = Util.button(panel, {
		Text = "Сохранить",
		Variant = "good",
		Size = UDim2.new(1, 0, 0, 44),
		LayoutOrder = 5,
		OnClick = function()
			saveOverrides()
		end,
	})
	Util.button(panel, {
		Text = "Сбросить правки",
		Variant = "ghost",
		Size = UDim2.new(1, 0, 0, 34),
		LayoutOrder = 6,
		OnClick = function()
			if not S.caseId then
				return
			end
			S.drafts[S.caseId] = makeDraft(S.caseId)
			Screen.buildCaseEditor(S.caseId)
			setText(S.ui.status, "Правки сброшены")
		end,
	})
	Util.label(panel, {
		Text = "Пустое поле = авто (базовый вес). Числа ≥ 0. Сумма весов редкостей нормализуется сервером к 100.",
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		TextSize = 10,
		TextColor3 = Theme.Colors.muted,
		Wrapped = true,
		LayoutOrder = 7,
	})
end

local function buildEditor(page)
	local weightsPanel = Util.panel(page, {
		Size = UDim2.fromOffset(656, 200),
		Position = UDim2.fromOffset(292, 62),
		Pad = 14,
	})
	S.ui.weightsPanel = weightsPanel
	Util.label(weightsPanel, {
		Text = "Веса редкостей (%)",
		Size = UDim2.new(1, 0, 0, 22),
		TextSize = 15,
		Font = Theme.Font.bold,
	})
	S.ui.weightsBox = Util.create("Frame", {
		Size = UDim2.new(1, 0, 1, -28),
		Position = UDim2.fromOffset(0, 26),
		BackgroundTransparency = 1,
	})
	S.ui.weightsBox.Parent = weightsPanel

	local itemsPanel = Util.panel(page, {
		Size = UDim2.fromOffset(656, 300),
		Position = UDim2.fromOffset(292, 272),
		Pad = 14,
	})
	S.ui.itemsPanel = itemsPanel
	Util.label(itemsPanel, {
		Text = "Предметы кейса: вес и участие в пуле",
		Size = UDim2.new(1, 0, 0, 22),
		TextSize = 15,
		Font = Theme.Font.bold,
	})
	S.ui.itemsScroll = Util.scroll(itemsPanel, {
		Size = UDim2.new(1, 0, 1, -28),
		Position = UDim2.fromOffset(0, 26),
		Padding = 4,
	})
end

local function rebuildCaseChips()
	local box = S.ui.caseChips
	if not box then
		return
	end
	Util.clear(box)
	for index, case in ipairs(Cases.list) do
		Util.chip(box, {
			Text = string.format("%s · %s", case.n, Util.money(case.p)),
			Active = (S.caseId == case.id),
			TextSize = 11,
			LayoutOrder = index,
			OnClick = function()
				if S.saving then
					return
				end
				if S.caseId == case.id then
					return
				end
				S.caseId = case.id
				rebuildCaseChips()
				if S.loaded then
					Screen.buildCaseEditor(case.id)
				end
			end,
		})
	end
end

--------------------------------------------------------------------------------
-- Публичные методы модуля (вызываются из вёрстки)
--------------------------------------------------------------------------------

function Screen.buildCaseEditor(caseId)
	local case = Cases.get(caseId)
	if not case then
		return
	end
	buildWeights(case)
	buildItems(case)
end

--------------------------------------------------------------------------------
-- Контракт экрана
--------------------------------------------------------------------------------

function Screen.create(parent, api)
	S.api = api
	S.ui = {}
	S.drafts = {}
	S.wInputs = {}
	S.itemInputs = {}
	S.poolButtons = {}
	S.loaded = false
	S.loading = false
	S.saving = false
	if not S.caseId then
		S.caseId = Cases.list[1] and Cases.list[1].id or nil
	end

	local page = Util.create("Frame", {
		Name = "AdminPage",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
	})
	S.page = page

	local head = Util.heading(page, {
		Title = "Админ-панель",
		Subtitle = "Оверрайды шансов кейсов: веса редкостей и предметов",
	})
	head.Position = UDim2.fromOffset(0, 0)
	head.Size = UDim2.new(1, 0, 0, 54)

	buildAccessPanel(page)

	local content = Util.create("Frame", {
		Name = "Content",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
	})
	content.Parent = page
	S.ui.content = content

	buildCaseList(content)
	buildEditor(content)
	rebuildCaseChips()

	page.Parent = parent
	return page
end

function Screen.render(state, feed)
	if not S.page then
		return
	end
	if state == nil then
		setVisible(S.ui.accessPanel, false)
		setText(S.ui.status, "Загрузка профиля…")
		return
	end

	local isAdmin = state.admin == true
	setVisible(S.ui.content, isAdmin)
	setVisible(S.ui.accessPanel, not isAdmin)
	if not isAdmin then
		return
	end

	if not S.loaded and not S.loading then
		task.spawn(loadState)
	end
end

return Screen
