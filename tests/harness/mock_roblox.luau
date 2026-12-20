--!nonstrict
-- Headless-мок Roblox API для прогона клиента (и сервера) под luau.exe.
-- НЕ входит в place-файл: лежит в tests/harness, нужен только для проверки.
--
-- setup(LAYOUT, getSource) -> harness:
--   harness.env        — таблица глобалов (game, Instance, Enum, UDim2, task, ...)
--   harness.require    — замена require (принимает node-объект модуля)
--   harness.nodes      — path -> node
--   harness.errors     — ошибки фоновых корутин
--   harness.registry   — все созданные инстансы
--   harness.run(fn, maxSteps) — прогнать сценарий с планировщиком task.*

return function(LAYOUT, getSource)
	local errors = {}
	local warnings = {}
	local task -- объявляем заранее: сигналы запускают обработчики в корутинах
	local function recordError(err)
		table.insert(errors, tostring(err))
	end

	----------------------------------------------------------------
	-- Сигналы
	----------------------------------------------------------------
	-- Roblox typeof: для инстансов "Instance". Компилятор Luau встраивает builtin
	-- typeof( ) как fastcall и игнорирует глобальную подмену, поэтому мок-версию
	-- передаём в модули как локальный параметр (см. loadById).
	local function mockTypeof(value)
		if type(value) == "table" and (rawget(value, "_className") or rawget(value, "_class")) then
			return "Instance"
		end
		return type(value)
	end

	local function newSignal(name)
		local signal = { _handlers = {}, _name = name }
		function signal:Connect(callback)
			local entry = { callback = callback, connected = true }
			table.insert(self._handlers, entry)
			return {
				Disconnect = function()
					entry.connected = false
				end,
			}
		end
		function signal:Once(callback)
			return self:Connect(callback)
		end
		function signal:Wait()
			return nil
		end
		function signal:Fire(...)
			local snapshot = {}
			for _, entry in ipairs(self._handlers) do
				if entry.connected then
					table.insert(snapshot, entry)
				end
			end
			local args = table.pack(...)
			for _, entry in ipairs(snapshot) do
				task.spawn(function()
					entry.callback(table.unpack(args, 1, args.n))
				end)
			end
		end
		return signal
	end

	----------------------------------------------------------------
	-- Enum
	----------------------------------------------------------------
	local enumFamilies = {}
	local Enum = setmetatable({}, {
		__index = function(_, family)
			local items = enumFamilies[family]
			if not items then
				items = {}
				enumFamilies[family] = items
			end
			return setmetatable({}, {
				__index = function(_, name)
					if not items[name] then
						items[name] = { Name = name, Value = #items + 1, EnumType = family }
					end
					return items[name]
				end,
			})
		end,
	})

	----------------------------------------------------------------
	-- Дата-типы
	----------------------------------------------------------------
	local UDIM_MT = {}
	UDIM_MT.__add = function(a, b)
		return { Scale = a.Scale + b.Scale, Offset = a.Offset + b.Offset }
	end
	UDIM_MT.__sub = function(a, b)
		return { Scale = a.Scale - b.Scale, Offset = a.Offset - b.Offset }
	end

	local function newUDim(scale, offset)
		return setmetatable({ Scale = scale or 0, Offset = offset or 0 }, UDIM_MT)
	end
	local UDim = { new = newUDim }

	local UDIM2_MT = {}
	UDIM2_MT.__add = function(a, b)
		return { X = a.X + b.X, Y = a.Y + b.Y }
	end
	UDIM2_MT.__sub = function(a, b)
		return { X = a.X - b.X, Y = a.Y - b.Y }
	end

	local function newUDim2(xs, xo, ys, yo)
		return setmetatable({ X = newUDim(xs, xo), Y = newUDim(ys, yo) }, UDIM2_MT)
	end
	local UDim2 = {
		new = newUDim2,
		fromOffset = function(x, y)
			return newUDim2(0, x or 0, 0, y or 0)
		end,
		fromScale = function(x, y)
			return newUDim2(x or 0, 0, y or 0, 0)
		end,
	}

	local VECTOR2_MT = {}
	VECTOR2_MT.__add = function(a, b)
		return { X = a.X + b.X, Y = a.Y + b.Y }
	end
	VECTOR2_MT.__sub = function(a, b)
		return { X = a.X - b.X, Y = a.Y - b.Y }
	end
	VECTOR2_MT.__mul = function(a, b)
		if type(a) == "number" then
			return { X = b.X * a, Y = b.Y * a }
		end
		return { X = a.X * b, Y = a.Y * b }
	end

	local Vector2 = {
		new = function(x, y)
			return setmetatable({ X = x or 0, Y = y or 0 }, VECTOR2_MT)
		end,
		zero = { X = 0, Y = 0 },
		one = { X = 1, Y = 1 },
	}

	local VECTOR3_MT = {}
	VECTOR3_MT.__add = function(a, b)
		return { X = a.X + b.X, Y = a.Y + b.Y, Z = a.Z + b.Z }
	end
	VECTOR3_MT.__sub = function(a, b)
		return { X = a.X - b.X, Y = a.Y - b.Y, Z = a.Z - b.Z }
	end

	local Vector3 = {
		new = function(x, y, z)
			return setmetatable({ X = x or 0, Y = y or 0, Z = z or 0 }, VECTOR3_MT)
		end,
	}

	local function newColor(r, g, b)
		return { R = r or 0, G = g or 0, B = b or 0 }
	end
	local Color3 = {
		new = newColor,
		fromRGB = function(r, g, b)
			return newColor((r or 0) / 255, (g or 0) / 255, (b or 0) / 255)
		end,
		fromHSV = function(h, s, v)
			return newColor(h or 0, s or 0, v or 0)
		end,
	}
	Color3.Lerp = function(a, b, t)
		return newColor(a.R + (b.R - a.R) * t, a.G + (b.G - a.G) * t, a.B + (b.B - a.B) * t)
	end

	local ColorSequence = {
		new = function(a, b)
			b = b or a
			return { A = a, B = b, Keypoints = { { Value = a, Time = 0 }, { Value = b, Time = 1 } } }
		end,
	}
	local NumberSequence = {
		new = function(a, b)
			return { A = a, B = b }
		end,
	}
	local TweenInfo = {
		new = function(...)
			return { ... }
		end,
	}
	local Rect = { new = function(...) return { ... } end }
	local CFRAME_MT = {}
	CFRAME_MT.__mul = function(a, b)
		return setmetatable({}, CFRAME_MT)
	end

	local CFrame = {}
	CFrame.new = function(...)
		return setmetatable({ ... }, CFRAME_MT)
	end
	CFrame.Angles = function(...)
		return setmetatable({ ... }, CFRAME_MT)
	end

	----------------------------------------------------------------
	-- Instance
	----------------------------------------------------------------
	local CLASS_PARENTS = {
		Frame = "GuiObject",
		TextLabel = "GuiObject",
		TextButton = "GuiObject",
		ImageLabel = "GuiObject",
		ImageButton = "GuiObject",
		TextBox = "GuiObject",
		ScrollingFrame = "GuiObject",
		ViewportFrame = "GuiObject",
		GuiObject = "GuiBase2d",
		ScreenGui = "LayerCollector",
		BillboardGui = "LayerCollector",
		SurfaceGui = "LayerCollector",
		LayerCollector = "GuiBase2d",
		GuiBase2d = "Instance",
		PlayerGui = "BasePlayerGui",
		BasePlayerGui = "Instance",
		Folder = "Instance",
		Model = "Instance",
		Part = "BasePart",
		BasePart = "Instance",
		Workspace = "Instance",
		Camera = "Instance",
		Player = "Instance",
		Sound = "Instance",
		ParticleEmitter = "Instance",
		PointLight = "Light",
		SpotLight = "Light",
		Light = "Instance",
		Atmosphere = "Instance",
		Sky = "Instance",
		UICorner = "UIComponent",
		UIStroke = "UIComponent",
		UIGradient = "UIComponent",
		UIListLayout = "UIComponent",
		UIGridLayout = "UIComponent",
		UIPadding = "UIComponent",
		UIScale = "UIComponent",
		UIAspectRatioConstraint = "UIConstraint",
		UIConstraint = "UIComponent",
		UISizeConstraint = "UIConstraint",
	}

	local function classIsA(className, target)
		local current = className
		while current do
			if current == target then
				return true
			end
			current = CLASS_PARENTS[current]
		end
		return false
	end

	local EVENTS = {
		MouseButton1Click = true,
		MouseButton1Down = true,
		MouseButton1Up = true,
		MouseEnter = true,
		MouseLeave = true,
		Activated = true,
		Changed = true,
		Completed = true,
		Touched = true,
		InputBegan = true,
		Destroying = true,
		OnClientEvent = true,
		OnServerEvent = true,
		OnServerInvoke = true,
		Activated = true,
	}

	local registry = {}
	local fireLog = {}

	local INSTANCE_METHODS = {}

	function INSTANCE_METHODS:Destroy()
		if self._destroyed then
			return
		end
		self._destroyed = true
		local parent = self._props.Parent
		if parent and parent._children then
			for index = #parent._children, 1, -1 do
				if parent._children[index] == self then
					table.remove(parent._children, index)
				end
			end
		end
		self._props.Parent = nil
		for _, child in ipairs(self._children) do
			child:Destroy()
		end
	end

	function INSTANCE_METHODS:GetChildren()
		local out = {}
		for _, child in ipairs(self._children) do
			table.insert(out, child)
		end
		return out
	end

	function INSTANCE_METHODS:GetDescendants()
		local out = {}
		for _, child in ipairs(self._children) do
			table.insert(out, child)
			for _, descendant in ipairs(child:GetDescendants()) do
				table.insert(out, descendant)
			end
		end
		return out
	end

	function INSTANCE_METHODS:FindFirstChild(name)
		for _, child in ipairs(self._children) do
			if child.Name == name then
				return child
			end
		end
		return nil
	end

	function INSTANCE_METHODS:FindFirstChildOfClass(className)
		for _, child in ipairs(self._children) do
			if child.ClassName == className then
				return child
			end
		end
		return nil
	end

	function INSTANCE_METHODS:WaitForChild(name)
		return self:FindFirstChild(name)
	end

	function INSTANCE_METHODS:IsA(className)
		return classIsA(self.ClassName, className)
	end

	function INSTANCE_METHODS:SetAttribute(key, value)
		self._attrs[key] = value
	end

	function INSTANCE_METHODS:GetAttribute(key)
		return self._attrs[key]
	end

	function INSTANCE_METHODS:GetPropertyChangedSignal(property)
		local signal = self._propSignals[property]
		if not signal then
			signal = newSignal(property)
			self._propSignals[property] = signal
		end
		return signal
	end

	-- Remotes: сервер шлёт клиенту; в стенде просто записываем вызовы
	function INSTANCE_METHODS:FireClient(_player, ...)
		table.insert(fireLog, { name = self.Name, args = table.pack(...) })
	end

	function INSTANCE_METHODS:FireAllClients(...)
		table.insert(fireLog, { name = self.Name, args = table.pack(...) })
	end

	function INSTANCE_METHODS:Fire(...)
		table.insert(fireLog, { name = self.Name, args = table.pack(...) })
	end

	function INSTANCE_METHODS:Clone()
		local copy = Instance.new(self._className)
		for key, value in pairs(self._props) do
			if key ~= "Parent" and type(value) ~= "table" then
				copy[key] = value
			end
		end
		return copy
	end

	local Instance = {}

	local function newInstance(className, parent)
		local self = {
			_className = className,
			_children = {},
			_props = { Name = className },
			_attrs = {},
			_signals = {},
			_propSignals = {},
			_destroyed = false,
		}
		local methods = INSTANCE_METHODS

		local mt
		mt = {
			__index = function(instance, key)
				if key == "ClassName" then
					return className
				end
				if key == "_className" or key == "_children" or key == "_props" or key == "_attrs" or key == "_signals" or key == "_propSignals" or key == "_destroyed" then
					return rawget(instance, key)
				end
				local method = methods[key]
				if method then
					return method
				end
				if key == "Name" or key == "Parent" then
					return instance._props[key]
				end
				local value = instance._props[key]
				if value ~= nil then
					return value
				end
				if EVENTS[key] then
					local signal = instance._signals[key]
					if not signal then
						signal = newSignal(key)
						instance._signals[key] = signal
					end
					return signal
				end
				return nil
			end,
			__newindex = function(instance, key, value)
				if key == "Parent" then
					local old = instance._props.Parent
					if old and old._children then
						for index = #old._children, 1, -1 do
							if old._children[index] == instance then
								table.remove(old._children, index)
							end
						end
					end
					instance._props.Parent = value
					if value and value._children then
						if rawget(value, "_class") then
							-- это узел модулей: дети хранятся по имени
							value._children[instance.Name] = instance
						else
							table.insert(value._children, instance)
						end
					end
				else
					instance._props[key] = value
				end
				local signal = instance._propSignals[key]
				if signal then
					signal:Fire()
				end
			end,
		}
		setmetatable(self, mt)
		table.insert(registry, self)
		if parent then
			self.Parent = parent
		end
		return self
	end

	function Instance.new(className, parent)
		return newInstance(className, parent)
	end

	----------------------------------------------------------------
	-- TweenService / task / прочее
	----------------------------------------------------------------
	local TweenService = {}
	function TweenService:Create(instance, _info, props)
		local completed = newSignal("Completed")
		local tween = { Completed = completed }
		function tween:Play()
			for key, value in pairs(props or {}) do
				pcall(function()
					instance[key] = value
				end)
			end
			completed:Fire()
		end
		function tween:Cancel() end
		function tween:Pause() end
		return tween
	end

	local now = 0
	local scheduled = {}
	local stepLimitReached = false

	local function scheduleCoroutine(coroutine_, wake)
		table.insert(scheduled, { co = coroutine_, wake = wake })
	end

	task = {}
	function task.wait(seconds)
		coroutine.yield(tonumber(seconds) or 0)
	end
	function task.spawn(callback, ...)
		local args = table.pack(...)
		local co = coroutine.create(function()
			callback(table.unpack(args, 1, args.n))
		end)
		local ok, err = coroutine.resume(co)
		if not ok then
			recordError("task.spawn: " .. tostring(err))
		elseif coroutine.status(co) == "suspended" then
			scheduleCoroutine(co, now + (tonumber(err) or 0))
		end
	end
	function task.delay(seconds, callback, ...)
		local args = table.pack(...)
		local co = coroutine.create(function()
			callback(table.unpack(args, 1, args.n))
		end)
		scheduleCoroutine(co, now + (tonumber(seconds) or 0))
	end
	function task.defer(callback, ...)
		task.delay(0, callback, ...)
	end
	function task.cancel() end

	local function advanceScheduler(delta)
		now = now + (delta or 0.02)
		local due = {}
		for index = #scheduled, 1, -1 do
			if scheduled[index].wake <= now then
				table.insert(due, table.remove(scheduled, index))
			end
		end
		for _, entry in ipairs(due) do
			local ok, yielded = coroutine.resume(entry.co)
			if not ok then
				recordError("фоновая корутина: " .. tostring(yielded))
			elseif coroutine.status(entry.co) == "suspended" then
				entry.wake = now + (tonumber(yielded) or 0)
				table.insert(scheduled, entry)
			end
		end
	end

	----------------------------------------------------------------
	-- Сервисы и ноды модулей
	----------------------------------------------------------------
	local nodeMethods = {}
	function nodeMethods:WaitForChild(name)
		return self._children[name]
	end
	function nodeMethods:FindFirstChild(name)
		return self._children[name]
	end
	function nodeMethods:GetChildren()
		local out = {}
		for _, child in pairs(self._children) do
			table.insert(out, child)
		end
		return out
	end
	function nodeMethods:IsA(className)
		return self._class == className or className == "Instance"
	end
	function nodeMethods:Destroy() end

	local nodeMT = {
		__index = function(self, key)
			local method = nodeMethods[key]
			if method then
				return method
			end
			return self._children[key]
		end,
	}

	local nodes = {}
	local nodesById = {}
	local roots = {}

	local function createNode(name, className, parent)
		local node = setmetatable({ Name = name, _class = className or "Folder", _children = {} }, nodeMT)
		if parent then
			node.Parent = parent
			parent._children[name] = node
		end
		return node
	end

	for _, entry in ipairs(LAYOUT) do
		local parts = {}
		for part in string.gmatch(entry.path, "[^%.]+") do
			table.insert(parts, part)
		end
		local current = roots[parts[1]]
		if not current then
			current = createNode(parts[1], "Folder", nil)
			roots[parts[1]] = current
		end
		for index = 2, #parts do
			local child = current._children[parts[index]]
			if not child then
				child = createNode(parts[index], (index == #parts) and (entry.class or "ModuleScript") or "Folder", current)
			end
			current = child
		end
		current._id = entry.id
		nodesById[entry.id] = current
	end

	-- Индексируем узлы по полному пути: "ReplicatedStorage.FortBattle.Config"
	local function indexNode(node, prefix)
		local path = prefix and (prefix .. "." .. node.Name) or node.Name
		nodes[path] = node
		for _, child in pairs(node._children) do
			indexNode(child, path)
		end
	end
	for _, root in pairs(roots) do
		indexNode(root, nil)
	end

	local moduleCache = {}
	local moduleLoading = {}

	local function loadById(id)
		if moduleCache[id] ~= nil then
			return moduleCache[id]
		end
		if moduleLoading[id] then
			error("циклический require: " .. tostring(id))
		end
		local source = getSource(id)
		if not source then
			error("нет исходника модуля: " .. tostring(id))
		end
		local node = nodesById[id]
		moduleLoading[id] = true
		local chunk = assert(loadstring("return function(script, require, typeof)\n" .. source .. "\nend", "=" .. id))
		local fn = chunk()
		local result = fn(node, requireModule, mockTypeof)
		moduleLoading[id] = nil
		moduleCache[id] = result
		return result
	end

	function requireModule(target)
		if type(target) == "table" and target._id then
			return loadById(target._id)
		end
		if type(target) == "string" then
			return loadById(target)
		end
		error("harness require: ожидался модуль, получено " .. typeof(target))
	end

	----------------------------------------------------------------
	-- game / workspace / сервисы
	----------------------------------------------------------------
	local fakePlayer = newInstance("Player")
	fakePlayer.Name = "HarnessPlayer"
	fakePlayer.DisplayName = "Тест"
	fakePlayer.UserId = 777

	local playerGui = newInstance("PlayerGui")
	playerGui.Name = "PlayerGui"
	playerGui.Parent = fakePlayer

	local PlayersService = {
		ClassName = "Players",
		LocalPlayer = fakePlayer,
		PlayerAdded = newSignal("PlayerAdded"),
		PlayerRemoving = newSignal("PlayerRemoving"),
	}
	function PlayersService:GetPlayers()
		return { fakePlayer }
	end

	local StarterGuiService = {
		ClassName = "StarterGui",
		SetCoreGuiEnabled = function() end,
	}
	local RunService = {
		ClassName = "RunService",
		IsStudio = function() return true end,
		IsServer = function() return false end,
		IsClient = function() return true end,
		Heartbeat = newSignal("Heartbeat"),
		RenderStepped = newSignal("RenderStepped"),
	}
	-- In-memory DataStore: хранит копии значений, как настоящий
	local function deepCopy(value)
		if type(value) ~= "table" then
			return value
		end
		local copy = {}
		for key, item in pairs(value) do
			copy[key] = deepCopy(item)
		end
		return copy
	end

	local dataStores = {}
	local function getDataStore(name)
		if not dataStores[name] then
			local storage = {}
			local store = { ClassName = "DataStore", _name = name }
			function store:GetAsync(key)
				return deepCopy(storage[key])
			end
			function store:SetAsync(key, value)
				storage[key] = deepCopy(value)
				return true
			end
			function store:UpdateAsync(key, transform)
				local old = deepCopy(storage[key])
				local new = transform(old)
				if new ~= nil then
					storage[key] = deepCopy(new)
				end
				return deepCopy(new)
			end
			function store:RemoveAsync(key)
				storage[key] = nil
				return true
			end
			dataStores[name] = store
		end
		return dataStores[name]
	end

	local DataStoreService = {
		ClassName = "DataStoreService",
		GetDataStore = function(_, name)
			return getDataStore(name or "default")
		end,
	}

	local services = {
		Players = PlayersService,
		ReplicatedStorage = roots.ReplicatedStorage,
		ServerScriptService = roots.ServerScriptService,
		StarterPlayerScripts = roots.StarterPlayerScripts,
		StarterGui = StarterGuiService,
		TweenService = TweenService,
		RunService = RunService,
		DataStoreService = DataStoreService,
		Lighting = newInstance("Lighting"),
		SoundService = newInstance("SoundService"),
		Workspace = newInstance("Workspace"),
	}

	local game = { ClassName = "DataModel" }
	function game:GetService(name)
		local service = services[name]
		if not service then
			error("harness: неизвестный сервис " .. tostring(name))
		end
		return service
	end
	function game:BindToClose(_callback) end
	function game:IsLoaded() return true end

	local workspaceInstance = services.Workspace
	workspaceInstance.CurrentCamera = {
		ViewportSize = Vector2.new(1920, 1080),
		GetPropertyChangedSignal = function()
			return newSignal("ViewportSize")
		end,
	}

	----------------------------------------------------------------
	-- Прочее окружение
	----------------------------------------------------------------
	local function harnessPrint(...)
		local parts = {}
		for index = 1, select("#", ...) do
			table.insert(parts, tostring(select(index, ...)))
		end
		print("[harness] " .. table.concat(parts, " "))
	end

	local env = {
		game = game,
		workspace = workspaceInstance,
		Instance = Instance,
		Enum = Enum,
		UDim = UDim,
		UDim2 = UDim2,
		Vector2 = Vector2,
		Vector3 = Vector3,
		Color3 = Color3,
		ColorSequence = ColorSequence,
		NumberSequence = NumberSequence,
		TweenInfo = TweenInfo,
		Rect = Rect,
		CFrame = CFrame,
		task = task,
		typeof = mockTypeof,
		warn = function(...)
			table.insert(warnings, table.concat({ ... }, " "))
			harnessPrint("WARN", ...)
		end,
		tick = function() return now end,
		time = function() return now end,
		DateTime = {
			now = function()
				return { UnixTimestampMillis = 1763748000000, UnixTimestamp = 1763748000 }
			end,
		},
		Random = {
			new = function()
				local random = { state = 12345 }
				function random:NextInteger(minimum, maximum)
					min = minimum or 0
					maximum = maximum or 1
					random.state = (random.state * 1103515245 + 12345) % 2147483648
					return min + (random.state % (maximum - min + 1))
				end
				function random:NextNumber(minimum, maximum)
					return (minimum or 0) + (random.state % 1000) / 1000 * ((maximum or 1) - (minimum or 0))
				end
				return random
			end,
		},
	}

	----------------------------------------------------------------
	-- Публичный API стенда
	----------------------------------------------------------------
	local harness = {
		env = env,
		require = requireModule,
		nodes = nodes,
		errors = errors,
		warnings = warnings,
		registry = registry,
		fireLog = fireLog,
		player = fakePlayer,
		playerGui = playerGui,
		print = harnessPrint,
	}

	function harness.allInstances(classNameFilter)
		local out = {}
		for _, instance in ipairs(registry) do
			if not instance._destroyed then
				if not classNameFilter or instance:IsA(classNameFilter) then
					table.insert(out, instance)
				end
			end
		end
		return out
	end

	function harness.fire(instance, eventName, ...)
		local signal = instance[eventName]
		if signal and signal.Fire then
			local ok, err = pcall(signal.Fire, signal, ...)
			if not ok then
				recordError(string.format("%s.%s: %s", tostring(instance.Name), tostring(eventName), tostring(err)))
			end
			return true
		end
		return false
	end

	-- Прогон сценария с планировщиком
	function harness.run(callback, maxSteps)
		maxSteps = maxSteps or 5000
		local co = coroutine.create(callback)
		local ok, err = coroutine.resume(co)
		if not ok then
			recordError("сценарий: " .. tostring(err))
			return false
		end
		local steps = 0
		while coroutine.status(co) ~= "dead" and steps < maxSteps do
			steps = steps + 1
			local advanceOk, advanceErr = pcall(advanceScheduler, 0.05)
			if not advanceOk then
				recordError("планировщик: " .. tostring(advanceErr))
				break
			end
			local resumeOk, resumeErr = coroutine.resume(co)
			if not resumeOk then
				recordError("сценарий: " .. tostring(resumeErr))
				return false
			end
		end
		if coroutine.status(co) ~= "dead" then
			stepLimitReached = true
			recordError("сценарий не завершился за " .. tostring(maxSteps) .. " шагов")
			return false
		end
		return true
	end

	function harness.fail(message)
		recordError(tostring(message))
	end

	-- Прокрутить планировщик: даёт завершиться анимациям и отложенным задачам
	function harness.pump(steps, delta)
		for _ = 1, steps or 10 do
			local ok, err = pcall(advanceScheduler, delta or 0.05)
			if not ok then
				recordError("планировщик: " .. tostring(err))
				return
			end
		end
	end

	function harness.stepLimitReached()
		return stepLimitReached
	end

	function harness.now()
		return now
	end

	return harness
end
