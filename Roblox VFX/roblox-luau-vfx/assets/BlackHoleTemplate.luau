--!strict
-- Builds the black hole's parts, sheets, and emitters in code, so the example needs no model
-- file. Uses only textures that ship with Studio plus painted ones (ProceduralTextures).

type Properties = { [string]: any }

local rgb = Color3.fromRGB

local function numbers(...: { number }): NumberSequence
	local keys: { NumberSequenceKeypoint } = {}
	for index, key in { ... } do
		keys[index] = NumberSequenceKeypoint.new(key[1], key[2], key[3] or 0)
	end
	return NumberSequence.new(keys)
end

local function colors(...: { any }): ColorSequence
	local keys: { ColorSequenceKeypoint } = {}
	for index, key in { ... } do
		keys[index] = ColorSequenceKeypoint.new(key[1], key[2])
	end
	return ColorSequence.new(keys)
end

local function particle(name: string): string
	return `rbxasset://textures/particles/{name}.dds`
end

local function newPart(parent: Instance, name: string, size: Vector3): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.Transparency = 1
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.CFrame = CFrame.identity
	part.Parent = parent
	return part
end

-- A thin part that shows one painted texture as a glowing sheet.
local function newSheet(parent: Instance, name: string, size: Vector3, brightness: number, faces: { Enum.NormalId }, hidden: boolean)
	local part = newPart(parent, name, size)
	for _, face in faces do
		local gui = Instance.new("SurfaceGui")
		gui.Name = `Sheet{face.Name}`
		gui.Face = face
		gui.LightInfluence = 0
		gui.Brightness = brightness
		gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
		gui.CanvasSize = Vector2.new(1024, 1024)
		gui.Active = false
		local image = Instance.new("ImageLabel")
		image.Name = "Image"
		image.BackgroundTransparency = 1
		image.Size = UDim2.fromScale(1, 1)
		image.ImageTransparency = if hidden then 1 else 0
		image:SetAttribute("PaintedTexture", name)
		image.Parent = gui
		gui.Parent = part
	end
end

local function newEmitter(parent: Instance, name: string, properties: Properties)
	local emitter = Instance.new("ParticleEmitter")
	emitter.Name = name
	emitter.Enabled = false
	emitter.LightEmission = 1
	emitter.LightInfluence = 0
	for property, value in properties do
		(emitter :: any)[property] = value
	end
	emitter.Parent = parent
end

-- Eight emitter points on a circle, all facing the center.
local function newRim(parent: Instance, name: string, radius: number, pitch: number, emitters: { [string]: Properties })
	local part = newPart(parent, name, Vector3.one)
	for index = 1, 8 do
		local angle = index / 8 * 2 * math.pi
		local position = Vector3.new(math.cos(angle), 0, math.sin(angle)) * radius
		local point = Instance.new("Attachment")
		point.Name = `Rim{index}`
		point.CFrame = CFrame.lookAt(position, Vector3.zero) * CFrame.Angles(math.rad(pitch), 0, 0)
		point.Parent = part
		for emitterName, properties in emitters do
			newEmitter(point, emitterName, properties)
		end
	end
end

local function build(): Model
	local model = Instance.new("Model")
	model.Name = "BlackHole"
	local root = newPart(model, "Root", Vector3.one)
	model.PrimaryPart = root

	local hole = Instance.new("Model")
	hole.Name = "Hole"
	hole.Parent = model
	local horizon = newPart(hole, "Horizon", Vector3.new(10, 10, 10))
	horizon.Shape = Enum.PartType.Ball
	horizon.Material = Enum.Material.Neon
	horizon.Color = Color3.new()
	horizon.Transparency = 0
	hole.PrimaryPart = horizon

	local flat = { Enum.NormalId.Top, Enum.NormalId.Bottom }
	local front = { Enum.NormalId.Front }
	newSheet(hole, "DiskInner", Vector3.new(25, 0.05, 25), 4.6, flat, false)
	newSheet(hole, "DiskMiddle", Vector3.new(37, 0.05, 37), 3.8, flat, false)
	newSheet(hole, "DiskOuter", Vector3.new(54, 0.05, 54), 2.8, flat, false)
	newSheet(hole, "Lens", Vector3.new(22, 22, 0.05), 4.6, front, false)
	newSheet(model, "Shockwave", Vector3.new(20, 0.05, 20), 2.6, flat, true)
	newSheet(model, "Rays", Vector3.new(20, 20, 0.05), 3, front, true)
	newSheet(model, "Jet", Vector3.new(26, 200, 0.05), 4, front, true)

	-- Locked to a spinning rim, so inward motion becomes a spiral.
	newRim(model, "Infall", 42, 0, {
		Sparks = {
			Texture = particle("explosion01_implosion_main"),
			EmissionDirection = Enum.NormalId.Front,
			Rate = 20,
			Lifetime = NumberRange.new(1.1, 1.5),
			Speed = NumberRange.new(24, 29),
			SpreadAngle = Vector2.new(7, 30),
			LockedToPart = true,
			Brightness = 5,
			ZOffset = 1,
			Size = numbers({ 0, 0.25, 0.1 }, { 0.5, 0.7, 0.3 }, { 1, 0.2 }),
			Transparency = numbers({ 0, 1 }, { 0.2, 0.1 }, { 0.85, 0.1 }, { 1, 1 }),
			Color = colors({ 0, rgb(150, 80, 255) }, { 0.55, rgb(255, 130, 60) }, { 1, rgb(255, 245, 225) }),
		},
		Gas = {
			Texture = particle("smoke_main"),
			EmissionDirection = Enum.NormalId.Front,
			Rate = 4,
			Lifetime = NumberRange.new(1.4, 1.9),
			Speed = NumberRange.new(18, 21),
			SpreadAngle = Vector2.new(5, 24),
			LockedToPart = true,
			Rotation = NumberRange.new(0, 360),
			RotSpeed = NumberRange.new(-70, 70),
			Brightness = 3.5,
			Size = numbers({ 0, 9 }, { 1, 2.5 }),
			Transparency = numbers({ 0, 1 }, { 0.3, 0.35 }, { 0.8, 0.4 }, { 1, 1 }),
			Color = colors({ 0, rgb(95, 40, 190) }, { 0.6, rgb(220, 60, 60) }, { 1, rgb(255, 150, 70) }),
			DetailEnabled = true,
			DetailSize = NumberSequence.new(0.8),
			DetailScrollSpeedX = NumberSequence.new(0.35),
			DetailScrollSpeedY = NumberSequence.new(0.2),
			DetailRotation = NumberRange.new(0, 360),
			WarpEnabled = true,
			WarpScrollSpeedY = NumberSequence.new(0.25),
			BaseWarpStrength = NumberSequence.new(1.4),
			AlphaErosion = NumberSequence.new(0.2, 0.25),
		},
	})
	newRim(model, "Ground", 38, 12, {
		Dust = {
			Texture = particle("smoke_main"),
			EmissionDirection = Enum.NormalId.Front,
			LightEmission = 0.3,
			LightInfluence = 0.6,
			Rate = 4,
			Lifetime = NumberRange.new(1.4, 2),
			Speed = NumberRange.new(10, 15),
			SpreadAngle = Vector2.new(6, 30),
			Acceleration = Vector3.new(0, 9, 0),
			Rotation = NumberRange.new(0, 360),
			RotSpeed = NumberRange.new(-50, 50),
			Size = numbers({ 0, 4 }, { 1, 9 }),
			Transparency = numbers({ 0, 1 }, { 0.3, 0.55 }, { 1, 1 }),
			Color = colors({ 0, rgb(120, 100, 130) }, { 1, rgb(200, 90, 70) }),
			DetailEnabled = true,
			DetailRotation = NumberRange.new(0, 360),
			WarpEnabled = true,
			BaseWarpStrength = NumberSequence.new(1.3),
			AlphaErosion = NumberSequence.new(0.1, 0.35),
		},
	})

	local burst = Instance.new("Attachment")
	burst.Name = "Burst"
	burst.Parent = root
	local everywhere = Vector2.new(180, 180)
	newEmitter(burst, "Glint", {
		Texture = particle("sparkles_main"),
		Lifetime = NumberRange.new(0.9),
		Speed = NumberRange.new(0),
		RotSpeed = NumberRange.new(80),
		Brightness = 8,
		ZOffset = 6,
		Size = numbers({ 0, 0 }, { 0.8, 20 }, { 1, 0 }),
		Transparency = numbers({ 0, 0.2 }, { 0.8, 0 }, { 1, 0 }),
		Color = ColorSequence.new(rgb(215, 190, 255)),
	})
	newEmitter(burst, "Fire", {
		Texture = particle("smoke_main"),
		Lifetime = NumberRange.new(0.9, 1.6),
		Speed = NumberRange.new(18, 55),
		SpreadAngle = everywhere,
		Drag = 3,
		Rotation = NumberRange.new(0, 360),
		RotSpeed = NumberRange.new(-45, 45),
		Brightness = 2.6,
		ZOffset = 2,
		Size = numbers({ 0, 8 }, { 0.3, 22 }, { 1, 32 }),
		Transparency = numbers({ 0, 0 }, { 0.6, 0.15 }, { 1, 1 }),
		Color = colors({ 0, rgb(255, 240, 205) }, { 0.2, rgb(255, 150, 45) }, { 0.55, rgb(245, 70, 25) }, { 1, rgb(90, 15, 130) }),
		DetailEnabled = true,
		DetailSize = NumberSequence.new(0.9),
		DetailRotation = NumberRange.new(0, 360),
		DetailScrollSpeedY = NumberSequence.new(0.25),
		DetailWarpStrength = NumberSequence.new(1.5),
		WarpEnabled = true,
		WarpScrollSpeedX = NumberSequence.new(0.3),
		BaseWarpStrength = NumberSequence.new(1.8),
		AlphaErosion = numbers({ 0, 0 }, { 0.4, 0.08 }, { 1, 0.5 }),
	})
	newEmitter(burst, "Streaks", {
		Texture = particle("explosion01_implosion_main"),
		Lifetime = NumberRange.new(0.4, 0.9),
		Speed = NumberRange.new(90, 190),
		SpreadAngle = everywhere,
		Drag = 3,
		Orientation = Enum.ParticleOrientation.VelocityParallel,
		Squash = NumberSequence.new(-2.6), -- negative stretches along the travel direction
		Brightness = 9,
		ZOffset = 3,
		Size = numbers({ 0, 3.2 }, { 1, 0.4 }),
		Transparency = numbers({ 0, 0 }, { 0.6, 0.1 }, { 1, 1 }),
		Color = colors({ 0, rgb(255, 255, 245) }, { 0.4, rgb(255, 150, 60) }, { 1, rgb(150, 40, 220) }),
	})
	newEmitter(burst, "Embers", {
		Texture = particle("explosion01_implosion_main"),
		Lifetime = NumberRange.new(1.2, 2.4),
		Speed = NumberRange.new(20, 65),
		SpreadAngle = everywhere,
		Drag = 2,
		Acceleration = Vector3.new(0, -6, 0),
		Brightness = 6,
		Size = numbers({ 0, 1, 0.4 }, { 1, 0.1 }),
		Transparency = numbers({ 0, 0 }, { 0.7, 0.1 }, { 1, 1 }),
		Color = colors({ 0, rgb(255, 210, 140) }, { 0.5, rgb(255, 80, 50) }, { 1, rgb(130, 40, 220) }),
	})
	newEmitter(burst, "Smoke", {
		Texture = particle("smoke_main"),
		LightEmission = 0,
		Lifetime = NumberRange.new(1.6, 2.4),
		Speed = NumberRange.new(10, 32),
		SpreadAngle = everywhere,
		Drag = 2,
		Rotation = NumberRange.new(0, 360),
		RotSpeed = NumberRange.new(-20, 20),
		ZOffset = -4,
		Size = numbers({ 0, 12 }, { 1, 40 }),
		Transparency = numbers({ 0, 1 }, { 0.12, 0.2 }, { 0.6, 0.35 }, { 1, 1 }),
		Color = colors({ 0, rgb(70, 20, 50) }, { 1, rgb(14, 8, 28) }),
		DetailEnabled = true,
		DetailRotation = NumberRange.new(0, 360),
		DetailScrollSpeedX = NumberSequence.new(0.1),
		WarpEnabled = true,
		BaseWarpStrength = NumberSequence.new(1.6),
		AlphaErosion = NumberSequence.new(0, 0.5),
	})

	local light = Instance.new("PointLight")
	light.Name = "Light"
	light.Color = rgb(255, 140, 70)
	light.Brightness = 0
	light.Range = 60
	light.Parent = root

	local debris = Instance.new("Folder")
	debris.Name = "Debris"
	debris.Parent = model
	for index = 1, 12 do
		local size = 0.7 + 0.12 * (index % 5)
		local rock = newPart(debris, `Rock{index}`, Vector3.new(size, size, size))
		rock.Shape = Enum.PartType.Ball
		rock.Material = Enum.Material.Neon
		local top = Instance.new("Attachment")
		top.Position = Vector3.new(0, size * 0.3, 0)
		top.Parent = rock
		local bottom = Instance.new("Attachment")
		bottom.Position = Vector3.new(0, -size * 0.3, 0)
		bottom.Parent = rock
		local trail = Instance.new("Trail")
		trail.Attachment0 = top
		trail.Attachment1 = bottom
		trail.FaceCamera = true
		trail.Lifetime = 0.45
		trail.LightEmission = 1
		trail.LightInfluence = 0
		trail.Brightness = 3
		trail.Enabled = false
		trail.WidthScale = NumberSequence.new(1, 0)
		trail.Transparency = NumberSequence.new(0.1, 1)
		trail.Color = colors({ 0, rgb(255, 210, 150) }, { 0.4, rgb(255, 90, 60) }, { 1, rgb(120, 40, 220) })
		trail.Parent = rock
	end
	return model
end

return table.freeze({ build = build })
