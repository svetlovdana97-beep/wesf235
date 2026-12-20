--!nonstrict
-- Лобби: тёмная площадка с неоновым кольцом, пилонами, тыквами и вывеской.
-- Всё строится кодом — в place-файле нет ассетов, ничего не надо импортировать.

local Lighting = game:GetService("Lighting")
local Workspace = game:GetService("Workspace")

local Lobby = {}

local ACCENT = Color3.fromRGB(168, 85, 247)
local ACCENT2 = Color3.fromRGB(99, 102, 241)
local HALLOWEEN = Color3.fromRGB(255, 138, 42)
local FLOOR = Color3.fromRGB(24, 19, 58)

local function part(parent, props)
	local instance = Instance.new("Part")
	instance.Name = props.Name or "Part"
	instance.Anchored = true
	instance.CanCollide = props.Collide == true
	instance.CanTouch = props.Collide == true
	instance.CanQuery = true
	instance.CastShadow = props.Shadow ~= false
	instance.Material = props.Material or Enum.Material.SmoothPlastic
	instance.Color = props.Color or FLOOR
	instance.Transparency = props.Transparency or 0
	instance.Size = props.Size or Vector3.new(4, 4, 4)
	instance.CFrame = props.CFrame or CFrame.new(props.Position or Vector3.new(0, 0, 0))
	if props.Shape then
		instance.Shape = props.Shape
	end
	instance.Parent = parent
	return instance
end

local function pointLight(parent, color, brightness, range)
	local light = Instance.new("PointLight")
	light.Color = color
	light.Brightness = brightness or 1.5
	light.Range = range or 30
	light.Shadows = false
	light.Parent = parent
	return light
end

local function buildLighting()
	Lighting.Ambient = Color3.fromRGB(58, 46, 96)
	Lighting.OutdoorAmbient = Color3.fromRGB(72, 56, 116)
	Lighting.Brightness = 2
	Lighting.ClockTime = 1.2
	Lighting.GlobalShadows = true
	Lighting.FogColor = Color3.fromRGB(26, 18, 54)
	Lighting.FogEnd = 420
	Lighting.FogStart = 60
	Lighting.EnvironmentDiffuseScale = 0.55
	Lighting.EnvironmentSpecularScale = 0.6
	Lighting.ExposureCompensation = 0.15

	local existing = Lighting:FindFirstChildOfClass("Atmosphere")
	if not existing then
		local atmosphere = Instance.new("Atmosphere")
		atmosphere.Density = 0.32
		atmosphere.Offset = 0.1
		atmosphere.Color = Color3.fromRGB(160, 130, 220)
		atmosphere.Decay = Color3.fromRGB(90, 70, 150)
		atmosphere.Glare = 0.15
		atmosphere.Haze = 1.6
		atmosphere.Parent = Lighting
	end
end

local function buildFloor(root)
	-- Основной пол
	part(root, {
		Name = "Floor",
		Size = Vector3.new(220, 2, 220),
		Position = Vector3.new(0, -1, 0),
		Collide = true,
		Material = Enum.Material.Slate,
		Color = FLOOR,
	})

	-- Круглая сцена (у Part-цилиндра ось по X, поэтому крутим на 90° вокруг Z)
	part(root, {
		Name = "Stage",
		Size = Vector3.new(0.9, 34, 34),
		Position = Vector3.new(0, 0.45, 0),
		Shape = Enum.PartType.Cylinder,
		CFrame = CFrame.new(0, 0.45, 0) * CFrame.Angles(0, 0, math.rad(90)),
		Material = Enum.Material.SmoothPlastic,
		Color = Color3.fromRGB(34, 26, 78),
	})

	-- Неоновое кольцо из сегментов
	local segments = 40
	local radius = 26
	for index = 1, segments do
		local angle = (index / segments) * math.pi * 2
		local x = math.cos(angle) * radius
		local z = math.sin(angle) * radius
		part(root, {
			Name = "RingSegment",
			Size = Vector3.new(4.2, 0.25, 0.9),
			CFrame = CFrame.new(x, 0.12, z) * CFrame.Angles(0, -angle + math.pi / 2, 0),
			Material = Enum.Material.Neon,
			Color = (index % 5 == 0) and HALLOWEEN or ACCENT,
			Shadow = false,
		})
	end

	-- Внутренний круг
	for index = 1, 24 do
		local angle = (index / 24) * math.pi * 2
		part(root, {
			Name = "InnerRing",
			Size = Vector3.new(2.4, 0.2, 0.5),
			CFrame = CFrame.new(math.cos(angle) * 14, 0.14, math.sin(angle) * 14) * CFrame.Angles(0, -angle + math.pi / 2, 0),
			Material = Enum.Material.Neon,
			Color = ACCENT2,
			Shadow = false,
		})
	end
end

local function buildPillars(root)
	local positions = {
		Vector3.new(-46, 0, -46),
		Vector3.new(46, 0, -46),
		Vector3.new(-46, 0, 46),
		Vector3.new(46, 0, 46),
	}
	for index, base in ipairs(positions) do
		local pillar = part(root, {
			Name = "Pillar" .. index,
			Size = Vector3.new(6, 26, 6),
			Position = base + Vector3.new(0, 13, 0),
			Material = Enum.Material.Metal,
			Color = Color3.fromRGB(38, 30, 74),
			Collide = true,
		})
		part(root, {
			Name = "PillarNeon" .. index,
			Size = Vector3.new(6.3, 1.4, 6.3),
			Position = base + Vector3.new(0, 24, 0),
			Material = Enum.Material.Neon,
			Color = (index % 2 == 0) and HALLOWEEN or ACCENT,
			Shadow = false,
		})
		pointLight(pillar, (index % 2 == 0) and HALLOWEEN or ACCENT, 2.2, 46)
	end
end

local function buildPumpkins(root)
	for index = 1, 8 do
		local angle = (index / 8) * math.pi * 2
		local radius = 21
		local position = Vector3.new(math.cos(angle) * radius, 1.3, math.sin(angle) * radius)
		local pumpkin = part(root, {
			Name = "Pumpkin" .. index,
			Size = Vector3.new(1, 1, 1),
			Position = position,
			Shape = Enum.PartType.Ball,
			Material = Enum.Material.SmoothPlastic,
			Color = HALLOWEEN,
			Collide = false,
			Transparency = 0.02,
		})
		pumpkin.Size = Vector3.new(3, 2.5, 3)
		part(root, {
			Name = "Stem" .. index,
			Size = Vector3.new(0.5, 0.8, 0.5),
			Position = position + Vector3.new(0, 1.6, 0),
			Material = Enum.Material.Wood,
			Color = Color3.fromRGB(58, 92, 44),
			Collide = false,
		})
		if index % 2 == 0 then
			pointLight(pumpkin, HALLOWEEN, 1.1, 16)
		end
	end
end

local function buildSign(root)
	local anchor = part(root, {
		Name = "SignAnchor",
		Size = Vector3.new(1, 1, 1),
		Position = Vector3.new(0, 18, -34),
		Transparency = 1,
		Collide = false,
		Shadow = false,
	})

	local billboard = Instance.new("BillboardGui")
	billboard.Name = "Sign"
	billboard.Size = UDim2.fromOffset(760, 220)
	billboard.StudsOffsetWorldSpace = Vector3.new(0, 0, 0)
	billboard.AlwaysOnTop = false
	billboard.MaxDistance = 260
	billboard.Adornee = anchor
	billboard.Parent = anchor

	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.BackgroundTransparency = 1
	title.Size = UDim2.new(1, 0, 0.62, 0)
	title.Font = Enum.Font.GothamBlack
	title.Text = "FORTBATTLE"
	title.TextColor3 = Color3.fromRGB(255, 255, 255)
	title.TextScaled = true
	title.TextStrokeTransparency = 0.35
	title.TextStrokeColor3 = ACCENT
	title.Parent = billboard

	local subtitle = Instance.new("TextLabel")
	subtitle.Name = "Subtitle"
	subtitle.BackgroundTransparency = 1
	subtitle.Position = UDim2.new(0, 0, 0.64, 0)
	subtitle.Size = UDim2.new(1, 0, 0.3, 0)
	subtitle.Font = Enum.Font.GothamBold
	subtitle.Text = "кейсы · апгрейды · колесо · баттлы · минёр"
	subtitle.TextColor3 = HALLOWEEN
	subtitle.TextScaled = true
	subtitle.Parent = billboard

	local glow = Instance.new("PointLight")
	glow.Color = ACCENT
	glow.Brightness = 4
	glow.Range = 60
	glow.Parent = anchor
end

function Lobby.build(_ctx)
	local existing = Workspace:FindFirstChild("FortBattleLobby")
	if existing then
		existing:Destroy()
	end

	local root = Instance.new("Model")
	root.Name = "FortBattleLobby"

	buildLighting()
	buildFloor(root)
	buildPillars(root)
	buildPumpkins(root)
	buildSign(root)

	root.Parent = Workspace
	return root
end

return Lobby
