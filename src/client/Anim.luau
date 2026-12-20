--!nonstrict
-- Анимации FortBattle: прокрутка ленты кейса, стрелка апгрейда, колесо,
-- а также мелкие эффекты (pop/pulse/shake/flash/burst/countUp).
-- Все функции, помеченные yield, дожидаются окончания анимации.
-- Config.Debug.FastAnimations ускоряет всё в 4 раза (множитель 0.25).

local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("FortBattle")
local Config = require(Shared:WaitForChild("Config"))
local Items = require(Shared:WaitForChild("Items"))
local Cases = require(Shared:WaitForChild("Cases"))
local Formulas = require(Shared:WaitForChild("Formulas"))

local Theme = require(script.Parent.Ui.Theme)
local Util = require(script.Parent.Ui.Util)
local Art = require(script.Parent.Ui.Art)

local Anim = {}

-------------------------------------------------------------------------------
-- Утилиты
-------------------------------------------------------------------------------

local function speed(duration)
	duration = tonumber(duration) or 0.3
	if Config.Debug and Config.Debug.FastAnimations then
		return math.max(0.03, duration * 0.25)
	end
	return duration
end

local function alive(inst)
	return inst ~= nil and inst.Parent ~= nil
end

local function playTween(inst, duration, props, style, direction)
	local info = TweenInfo.new(math.max(0.01, duration), style or Enum.EasingStyle.Quad, direction or Enum.EasingDirection.Out)
	local created = TweenService:Create(inst, info, props)
	created:Play()
	return created
end

-- Ждёт окончания твина, но не зависает, если объект уничтожили посреди анимации.
local function waitTween(created, duration)
	if not created then
		return
	end
	local done = false
	local connection = nil
	pcall(function()
		connection = created.Completed:Connect(function()
			done = true
		end)
	end)
	local elapsed = 0
	local limit = (duration or 0.3) + 1
	while not done and elapsed < limit do
		task.wait(0.02)
		elapsed = elapsed + 0.02
	end
	if connection then
		pcall(function()
			connection:Disconnect()
		end)
	end
end

local function tweenAndWait(inst, duration, props, style, direction)
	if not inst then
		return
	end
	local created = playTween(inst, duration, props, style, direction)
	waitTween(created, duration)
end

local function ensureScale(inst)
	local uiScale = inst:FindFirstChildOfClass("UIScale")
	if not uiScale then
		uiScale = Instance.new("UIScale")
		uiScale.Parent = inst
	end
	return uiScale
end

-- Полностью очистить контейнер анимации: и объекты, и лейауты, иначе абсолютные
-- позиции плиток будут ломаться.
local function clearContainer(container)
	for _, child in ipairs(container:GetChildren()) do
		if child:IsA("GuiObject") or child:IsA("UIListLayout") or child:IsA("UIGridLayout") or child:IsA("UIPadding") then
			child:Destroy()
		end
	end
end

local function resolveBox(inst, fallbackW, fallbackH)
	local width = 0
	local height = 0
	local ok, absolute = pcall(function()
		return inst.AbsoluteSize
	end)
	if ok and absolute then
		width = absolute.X
		height = absolute.Y
	end
	if width < 40 then
		width = math.max(width, inst.Size.X.Offset)
	end
	if height < 40 then
		height = math.max(height, inst.Size.Y.Offset)
	end
	if width < 40 then
		width = fallbackW
	end
	if height < 40 then
		height = fallbackH
	end
	return width, height
end

local function casePool(caseId)
	local case = Cases.get(caseId) or Cases.list[1]
	local pool = Formulas.casePool(case)
	if not pool or #pool == 0 then
		pool = Items.list
	end
	return pool
end

local function qualityColor(finalId)
	local item = Items.get(finalId)
	return Theme.rarityColor(item and item.r or "c")
end

-- Мини-эффекты после остановки ленты (не блокируют ожидание).
local function celebrate(parent, color)
	if not alive(parent) then
		return
	end
	task.spawn(function()
		Anim.flash(parent, color)
	end)
	task.spawn(function()
		Anim.burst(parent, color, 14)
	end)
end

-------------------------------------------------------------------------------
-- Лента кейса
-------------------------------------------------------------------------------

local function buildStrip(parent, pool, finalId, tileW, tileH, count, showName)
	local gap = math.max(4, math.floor(tileW * 0.08))
	local targetIndex = math.max(2, count - 2)
	local strip = Util.create("Frame", {
		Name = "Strip",
		Size = UDim2.fromOffset(count * (tileW + gap) + gap, tileH),
		Position = UDim2.fromOffset(0, 0),
		BackgroundTransparency = 1,
	})
	strip.Parent = parent

	local finalTile = nil
	for index = 1, count do
		local item = pool[math.random(1, #pool)]
		if index == targetIndex then
			item = Items.get(finalId) or item
		end
		local tile = Art.itemTile(item.id, {
			Parent = strip,
			Width = tileW,
			Height = tileH,
			ShowName = showName == true,
			ShowPrice = false,
		})
		tile.Position = UDim2.fromOffset(gap + (index - 1) * (tileW + gap), 0)
		if index == targetIndex then
			finalTile = tile
		end
	end

	local targetCenter = gap + (targetIndex - 1) * (tileW + gap) + tileW / 2
	return strip, targetCenter, finalTile
end

-- Крутит готовую ленту так, чтобы targetCenter встал по центру viewport.
local function spinStrip(viewportWidth, strip, targetCenter, duration, offsetY)
	local targetX = viewportWidth / 2 - targetCenter
	strip.Position = UDim2.fromOffset(0, offsetY)
	local created = playTween(
		strip,
		math.max(0.05, duration),
		{ Position = UDim2.fromOffset(targetX, offsetY) },
		Enum.EasingStyle.Quint,
		Enum.EasingDirection.Out
	)
	waitTween(created, math.max(0.05, duration))
	strip.Position = UDim2.fromOffset(targetX, offsetY)
end

-- Лента на каждый предмет (мультиоткрытие): сетка мини-реле.
function Anim.reels(container, caseId, results, opts)
	if not container or type(results) ~= "table" or #results == 0 then
		return
	end
	opts = opts or {}
	if #results == 1 then
		return Anim.caseStrip(container, caseId, results, opts)
	end

	clearContainer(container)
	container.ClipsDescendants = true

	local width, height = resolveBox(container, 900, 240)
	local count = math.min(#results, 10)
	local columns = 3
	if count <= 2 then
		columns = count
	elseif count > 6 then
		columns = 5
	end
	local rows = math.ceil(count / columns)
	local gapX = 8
	local gapY = 8
	local cellW = math.floor((width - (columns - 1) * gapX) / columns)
	local cellH = math.floor((height - (rows - 1) * gapY) / rows)
	local pool = casePool(caseId)
	local pending = count

	for index = 1, count do
		local column = (index - 1) % columns
		local row = math.floor((index - 1) / columns)
		local cell = Util.create("Frame", {
			Name = "Reel" .. tostring(index),
			Size = UDim2.fromOffset(cellW, cellH),
			Position = UDim2.fromOffset(column * (cellW + gapX), row * (cellH + gapY)),
			BackgroundColor3 = Theme.Colors.surface2,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ClipsDescendants = true,
		})
		Theme.corner(cell, Theme.Radius.md)
		cell.Parent = container

		local tileH = math.max(40, cellH - 8)
		local tileW = math.max(32, math.min(math.floor(cellW * 0.8), math.floor(tileH * 0.74)))
		local reelCount = count > 3 and 10 or 12
		local finalId = results[index] or results[1]
		local strip, targetCenter, finalTile = buildStrip(cell, pool, finalId, tileW, tileH, reelCount, false)
		strip.Position = UDim2.fromOffset(0, math.floor((cellH - tileH) / 2))

		task.spawn(function()
			task.wait(speed(0.06) * (index - 1))
			local ok, err = pcall(function()
				if not alive(cell) then
					return
				end
				local duration = speed(1.5 + (index - 1) * 0.08)
				spinStrip(cellW, strip, targetCenter, duration, math.floor((cellH - tileH) / 2))
				if alive(cell) and finalTile then
					task.spawn(function()
						Anim.pulse(finalTile)
					end)
					Theme.stroke(cell, qualityColor(finalId), 2, 0)
				end
			end)
			if not ok then
				warn("FortBattle: реле " .. tostring(index) .. " упало: " .. tostring(err))
			end
			pending = pending - 1
		end)
	end

	local limit = os.clock() + 12
	while pending > 0 and os.clock() < limit do
		task.wait(0.05)
	end
	celebrate(container, Theme.Colors.accent)
end

-- Одна лента: ~28 плиток, прокрутка и остановка на выпавшем предмете.
function Anim.caseStrip(container, caseId, results, opts)
	if not container then
		return
	end
	if type(results) ~= "table" or #results == 0 then
		return
	end
	opts = opts or {}
	if #results > 1 then
		return Anim.reels(container, caseId, results, opts)
	end

	clearContainer(container)
	container.ClipsDescendants = true

	local width, height = resolveBox(container, 900, 180)
	local reel = Util.create("Frame", {
		Name = "CaseReel",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Theme.Colors.bgDeep,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ClipsDescendants = true,
	})
	reel.Parent = container

	local tileHeight = math.floor(math.min(height - 16, 168))
	local tileWidth = math.floor(tileHeight * 0.74)
	local gap = math.max(6, math.floor(tileWidth * 0.08))
	local visible = math.ceil(width / (tileWidth + gap)) + 4
	local count = math.max(28, visible + 6)
	local pool = casePool(caseId)
	local finalId = results[1]
	local showNames = tileHeight >= 128
	local strip, targetCenter, finalTile = buildStrip(reel, pool, finalId, tileWidth, tileHeight, count, showNames)
	local offsetY = math.floor((height - tileHeight) / 2)
	strip.Position = UDim2.fromOffset(0, offsetY)

	-- Центральная метка-указатель.
	local marker = Util.create("Frame", {
		Name = "Marker",
		Size = UDim2.fromOffset(2, tileHeight + 12),
		Position = UDim2.new(0.5, -1, 0.5, 0),
		AnchorPoint = Vector2.new(0, 0.5),
		BackgroundColor3 = Theme.Colors.accent,
		BackgroundTransparency = 0.25,
		BorderSizePixel = 0,
		ZIndex = 20,
	})
	Theme.gradient(marker, Theme.Colors.accent, Theme.Colors.accent2, 90)
	marker.Parent = reel

	local duration = speed(opts.Duration or 2.2)
	spinStrip(width, strip, targetCenter, duration, offsetY)

	if finalTile then
		task.spawn(function()
			Anim.pop(finalTile, 1.06)
		end)
	end
	celebrate(reel, qualityColor(finalId))
end

-------------------------------------------------------------------------------
-- Апгрейд
-------------------------------------------------------------------------------

-- Крутит ребёнка "Pointer" (Frame) до roll*360°. Если указателя нет — просто ждёт.
function Anim.upgradeArrow(ringFrame, roll, chance)
	if not alive(ringFrame) then
		return
	end
	roll = math.clamp(tonumber(roll) or 0, 0, 1)
	chance = tonumber(chance) or 0
	local duration = speed(2.5)
	local pointer = ringFrame:FindFirstChild("Pointer")
	if not pointer then
		task.wait(duration)
		return
	end

	local startRotation = tonumber(pointer.Rotation) or 0
	local currentMod = ((startRotation % 360) + 360) % 360
	local wantedMod = ((roll * 360) % 360 + 360) % 360
	local delta = 360 * 6 + ((wantedMod - currentMod) % 360)
	local created = playTween(
		pointer,
		duration,
		{ Rotation = startRotation + delta },
		Enum.EasingStyle.Quint,
		Enum.EasingDirection.InOut
	)
	waitTween(created, duration)

	-- Вспышка цвета результата: успех/неудача (если кольцо ещё живо).
	if alive(ringFrame) then
		local win = roll < chance
		task.spawn(function()
			Anim.flash(ringFrame, win and Theme.Colors.good or Theme.Colors.bad, 0.3)
		end)
	end
end

-------------------------------------------------------------------------------
-- Колесо
-------------------------------------------------------------------------------

-- Ищем сектор колеса по разным вариантам имени (Sector1, Sector_1, Seg1, Cell1).
local function findWheelSector(wheel, index)
	local variants = {
		"Sector" .. index,
		"Sector_" .. index,
		"Seg" .. index,
		"Seg_" .. index,
		"Cell" .. index,
	}
	for _, name in ipairs(variants) do
		local found = wheel:FindFirstChild(name, true)
		if found and found:IsA("GuiObject") then
			return found
		end
	end
	return nil
end

-- Угол центра сектора относительно центра колеса (в градусах, 0 = вправо).
local function measureSectorAngle(wheel, sector)
	local ok, angle = pcall(function()
		local wheelSize = wheel.AbsoluteSize
		local wheelPos = wheel.AbsolutePosition
		local sectorSize = sector.AbsoluteSize
		local sectorPos = sector.AbsolutePosition
		local dx = (sectorPos.X + sectorSize.X / 2) - (wheelPos.X + wheelSize.X / 2)
		local dy = (sectorPos.Y + sectorSize.Y / 2) - (wheelPos.Y + wheelSize.Y / 2)
		if math.abs(dx) < 0.5 and math.abs(dy) < 0.5 then
			return nil
		end
		return math.deg(math.atan2(dy, dx))
	end)
	if ok then
		return angle
	end
	return nil
end

-- Крутит колесо: 6 оборотов + доворот так, чтобы сектор segmentIndex встал под
-- указатель сверху. Угол сектора берётся из реального положения его Frame'а
-- (Sector1..20 / Seg1..20 / Cell1..20), иначе — стандартная раскладка от верха.
function Anim.wheel(wheelFrame, segmentIndex)
	if not alive(wheelFrame) then
		return
	end
	local segments = (Config.Limits and Config.Limits.WheelSegments) or 20
	segmentIndex = math.clamp(math.floor(tonumber(segmentIndex) or 1), 1, segments)
	local step = 360 / segments
	local startRotation = tonumber(wheelFrame.Rotation) or 0

	-- Угол сектора в текущей системе координат (с учётом уже накопленного поворота).
	local centerAngle = -90 + (segmentIndex - 0.5) * step + startRotation
	local sector = findWheelSector(wheelFrame, segmentIndex)
	if sector then
		local measured = measureSectorAngle(wheelFrame, sector)
		if measured then
			centerAngle = measured
		end
	else
		-- Сектор с нужным именем не нашли: меряем соседний и считаем шаг.
		for other = 1, segments do
			if other ~= segmentIndex then
				local neighbour = findWheelSector(wheelFrame, other)
				if neighbour then
					local measured = measureSectorAngle(wheelFrame, neighbour)
					if measured then
						centerAngle = measured + (segmentIndex - other) * step
						break
					end
				end
			end
		end
	end

	-- Доворот от текущего положения колеса: добавляем к текущему углу сектора,
	-- чтобы после вращения он оказался ровно под указателем сверху (-90°).
	local delta = ((-90 - centerAngle) % 360 + 360) % 360
	local total = 6 * 360 + delta

	local duration = speed(5.0)
	local created = playTween(
		wheelFrame,
		duration,
		{ Rotation = startRotation + total },
		Enum.EasingStyle.Quint,
		Enum.EasingDirection.Out
	)
	waitTween(created, duration)
	wheelFrame.Rotation = startRotation + total

	task.spawn(function()
		Anim.pulse(wheelFrame)
	end)
	celebrate(wheelFrame, Theme.Colors.accent)
end

-------------------------------------------------------------------------------
-- Эффекты
-------------------------------------------------------------------------------

function Anim.pop(inst, scale)
	if not alive(inst) then
		return
	end
	local peak = math.max(1.01, tonumber(scale) or 1.08)
	local uiScale = ensureScale(inst)
	uiScale.Scale = 1
	tweenAndWait(uiScale, speed(0.12), { Scale = peak }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	if not alive(inst) then
		return
	end
	tweenAndWait(uiScale, speed(0.18), { Scale = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
end

function Anim.pulse(inst, color)
	if not alive(inst) then
		return
	end
	local uiScale = ensureScale(inst)
	local originalColor = nil
	local canColor = pcall(function()
		originalColor = inst.BackgroundColor3
	end)
	uiScale.Scale = 1
	task.spawn(function()
		if canColor and color and alive(inst) then
			pcall(function()
				inst.BackgroundColor3 = color
			end)
		end
		local upTime = speed(0.16)
		local created = playTween(uiScale, upTime, { Scale = 1.06 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		waitTween(created, upTime)
		if not alive(inst) then
			return
		end
		local backTime = speed(0.2)
		local back = playTween(uiScale, backTime, { Scale = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		waitTween(back, backTime)
		if canColor and originalColor and alive(inst) then
			pcall(function()
				inst.BackgroundColor3 = originalColor
			end)
		end
	end)
end

function Anim.shake(inst)
	if not alive(inst) then
		return
	end
	local origin = inst.Position
	local strength = 7
	for index = 1, 6 do
		if not alive(inst) then
			return
		end
		local direction = (index % 2 == 0) and -1 or 1
		local amplitude = strength * (1 - index / 8) * direction
		tweenAndWait(inst, speed(0.04), {
			Position = origin + UDim2.fromOffset(amplitude, 0),
		}, Enum.EasingStyle.Linear)
	end
	if alive(inst) then
		inst.Position = origin
	end
end

function Anim.flash(parent, color, duration)
	if not alive(parent) then
		return
	end
	local overlay = Util.create("Frame", {
		Name = "AnimFlash",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = color or Theme.Colors.accent,
		BackgroundTransparency = 0.5,
		BorderSizePixel = 0,
		ZIndex = 60,
	})
	overlay.Parent = parent
	local hold = speed(duration or 0.35)
	tweenAndWait(overlay, hold, { BackgroundTransparency = 1 })
	if overlay then
		overlay:Destroy()
	end
end

function Anim.countUp(label, from, to, duration)
	if not alive(label) then
		return
	end
	from = tonumber(from) or 0
	to = tonumber(to) or 0
	duration = speed(duration or 0.7)
	local elapsed = 0
	local stepTime = 0.03
	while elapsed < duration do
		if not alive(label) then
			return
		end
		local alpha = math.clamp(elapsed / duration, 0, 1)
		local eased = 1 - (1 - alpha) * (1 - alpha)
		label.Text = Util.fmt(math.floor(from + (to - from) * eased))
		task.wait(stepTime)
		elapsed = elapsed + stepTime
	end
	if alive(label) then
		label.Text = Util.fmt(to)
	end
end

function Anim.burst(parent, color, count)
	if not alive(parent) then
		return
	end
	count = math.clamp(math.floor(tonumber(count) or 12), 1, 40)
	color = color or Theme.Colors.gold
	local duration = speed(0.55)
	local particles = {}
	for index = 1, count do
		local size = math.random(4, 9)
		local particle = Util.create("Frame", {
			Name = "Burst" .. tostring(index),
			Size = UDim2.fromOffset(size, size),
			Position = UDim2.new(0.5, -size / 2, 0.5, -size / 2),
			BackgroundColor3 = Theme.mix(color, Color3.fromRGB(255, 255, 255), math.random(0, 40) / 100),
			BackgroundTransparency = 0.15,
			BorderSizePixel = 0,
			ZIndex = 61,
		})
		Theme.corner(particle, Theme.Radius.pill)
		particle.Parent = parent
		table.insert(particles, particle)

		local angle = math.random() * math.pi * 2
		local distance = math.random(50, 150)
		local dx = math.cos(angle) * distance
		local dy = math.sin(angle) * distance
		task.spawn(function()
			tweenAndWait(particle, duration, {
				Position = UDim2.new(0.5, dx, 0.5, dy),
				BackgroundTransparency = 1,
				Size = UDim2.fromOffset(1, 1),
			}, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
			if particle then
				particle:Destroy()
			end
		end)
	end

	task.wait(duration + 0.05)
	for _, particle in ipairs(particles) do
		if particle and particle.Parent then
			particle:Destroy()
		end
	end
end

return Anim
