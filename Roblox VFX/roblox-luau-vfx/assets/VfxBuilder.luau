--!strict
-- Builds an effect template (Model) from plain data, so effects can be written, previewed
-- (scripts/vfxtool.py), and versioned as text. Parts are anchored, invisible, and non-colliding.
-- Sequences are { { time, value }, ... }; colors are { { time, r, g, b }, ... } with 0-255.

export type Sequence = { { number } }

export type Emitter = {
	texture: string,
	lifetime: { number },
	size: Sequence,
	transparency: Sequence,
	color: Sequence,
	speed: { number }?,
	spread: { number }?, -- degrees either side of the aim: { across, up }
	aim: { number }?, -- direction particles leave in; default up
	at: { number }?, -- position inside the effect
	rim: { count: number, radius: number, inward: boolean?, pitch: number? }?, -- copies on a circle
	drag: number?,
	acceleration: { number }?,
	rotation: { number }?,
	rotSpeed: { number }?,
	rate: number?,
	brightness: number?,
	emission: number?, -- LightEmission: 1 additive glow, 0 normal blending
	influence: number?, -- LightInfluence
	zOffset: number?,
	squash: number?, -- negative stretches along travel when velocity is true
	velocity: "Parallel" | "Perpendicular" | nil,
	locked: boolean?,
	churn: number?, -- detail, warp, and erosion strength 0-1 (Studio beta; see references/advanced.md)
}

export type Arc = {
	texture: string,
	radius: number,
	from: number, -- degrees around the arc's axis, 0 = forward
	to: number,
	tilt: { number }?, -- degrees { x, y, z } applied to the whole arc
	at: { number }?,
	color: Sequence,
	transparency: Sequence,
	brightness: number?,
	zOffset: number?,
}

export type Bolt = {
	texture: string,
	start: { number },
	finish: { number },
	color: Sequence,
	transparency: Sequence,
	brightness: number?,
	zOffset: number?,
}

export type Light = { color: { number }, range: number, at: { number }? }

export type Data = {
	name: string,
	duration: number,
	emitters: { [string]: Emitter }?,
	arcs: { [string]: Arc }?,
	bolts: { [string]: Bolt }?,
	lights: { [string]: Light }?,
	steps: { any }, -- VfxTimeline steps
}

local function vector(value: { number }?): Vector3
	return if value then Vector3.new(value[1], value[2], value[3]) else Vector3.zero
end

local function numbers(keys: Sequence): NumberSequence
	local points: { NumberSequenceKeypoint } = {}
	for index, key in keys do
		points[index] = NumberSequenceKeypoint.new(key[1], key[2], key[3] or 0)
	end
	return NumberSequence.new(points)
end

local function colors(keys: Sequence): ColorSequence
	local points: { ColorSequenceKeypoint } = {}
	for index, key in keys do
		points[index] = ColorSequenceKeypoint.new(key[1], Color3.fromRGB(key[2], key[3], key[4]))
	end
	return ColorSequence.new(points)
end

local function range(value: { number }?): NumberRange
	return if value then NumberRange.new(value[1], value[2]) else NumberRange.new(0)
end

local function newPart(model: Model, name: string): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = Vector3.one
	part.Transparency = 1
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Parent = model
	return part
end

local function newAttachment(part: Part, name: string, frame: CFrame): Attachment
	local attachment = Instance.new("Attachment")
	attachment.Name = name
	attachment.CFrame = frame
	attachment.Parent = part
	return attachment
end

-- A frame at `position` whose front points along `direction`.
local function facing(position: Vector3, direction: Vector3): CFrame
	local up = if math.abs(direction.Unit.Y) > 0.99 then Vector3.xAxis else Vector3.yAxis
	return CFrame.lookAt(position, position + direction, up)
end

local function addEmitter(root: Part, name: string, data: Emitter)
	local emitter = Instance.new("ParticleEmitter")
	emitter.Name = name
	emitter.Enabled = false
	emitter.Texture = data.texture
	emitter.Lifetime = range(data.lifetime)
	emitter.Size = numbers(data.size)
	emitter.Transparency = numbers(data.transparency)
	emitter.Color = colors(data.color)
	emitter.Speed = range(data.speed)
	emitter.EmissionDirection = Enum.NormalId.Front
	local spread = data.spread
	emitter.SpreadAngle = if spread then Vector2.new(spread[1], spread[2]) else Vector2.zero
	emitter.Drag = data.drag or 0
	emitter.Acceleration = vector(data.acceleration)
	emitter.Rotation = range(data.rotation)
	emitter.RotSpeed = range(data.rotSpeed)
	emitter.Rate = data.rate or 20
	emitter.Brightness = data.brightness or 1
	emitter.LightEmission = data.emission or 1
	emitter.LightInfluence = data.influence or 0
	emitter.ZOffset = data.zOffset or 0
	emitter.Squash = NumberSequence.new(data.squash or 0)
	emitter.LockedToPart = data.locked == true
	if data.velocity == "Parallel" then
		emitter.Orientation = Enum.ParticleOrientation.VelocityParallel
	elseif data.velocity == "Perpendicular" then
		emitter.Orientation = Enum.ParticleOrientation.VelocityPerpendicular
	end
	local churn = data.churn
	if churn then
		-- Beta properties: skipped where the engine does not have them yet.
		pcall(function()
			local beta = emitter :: any
			beta.DetailEnabled = true
			beta.DetailRotation = NumberRange.new(0, 360)
			beta.DetailSize = NumberSequence.new(0.9)
			beta.DetailScrollSpeedY = NumberSequence.new(0.25 * churn)
			beta.WarpEnabled = true
			beta.WarpScrollSpeedX = NumberSequence.new(0.3 * churn)
			beta.BaseWarpStrength = NumberSequence.new(1.8 * churn)
			beta.AlphaErosion = NumberSequence.new(0, 0.5 * churn)
		end)
	end

	local center = vector(data.at)
	local rim = data.rim
	if not rim then
		emitter.Parent = newAttachment(root, name, facing(center, if data.aim then vector(data.aim) else Vector3.yAxis))
		return
	end
	for index = 1, rim.count do
		local angle = index / rim.count * 2 * math.pi
		local outward = Vector3.new(math.cos(angle), 0, math.sin(angle))
		local direction = if rim.inward then -outward else outward
		local lifted = direction + Vector3.yAxis * math.tan(math.rad(rim.pitch or 0))
		local copy = emitter:Clone()
		copy.Parent = newAttachment(root, `{name}{index}`, facing(center + outward * rim.radius, lifted))
	end
	emitter:Destroy()
end

local function addBeam(part: Part, name: string, first: Attachment, last: Attachment, data: any): Beam
	local beam = Instance.new("Beam")
	beam.Name = name
	beam.Attachment0 = first
	beam.Attachment1 = last
	beam.Texture = data.texture
	beam.TextureMode = Enum.TextureMode.Stretch
	beam.TextureLength = 1
	beam.TextureSpeed = 0
	beam.Color = colors(data.color)
	beam.Transparency = numbers(data.transparency)
	beam.Brightness = data.brightness or 2
	beam.LightEmission = 1
	beam.LightInfluence = 0
	beam.ZOffset = data.zOffset or 0
	beam.Width0 = 0 -- closed at rest; the timeline tweens it open
	beam.Width1 = 0
	beam.Parent = part
	return beam
end

-- A crescent: a flat ribbon bent around a circle. Gets its own part so the timeline can turn it.
local function addArc(model: Model, name: string, data: Arc)
	local part = newPart(model, name)
	local tilt = data.tilt or { 0, 0, 0 }
	part.CFrame = CFrame.new(vector(data.at)) * CFrame.Angles(math.rad(tilt[1]), math.rad(tilt[2]), math.rad(tilt[3]))
	local function point(degrees: number, label: string): Attachment
		local angle = math.rad(degrees)
		local radial = Vector3.new(math.sin(angle), 0, -math.cos(angle))
		local tangent = Vector3.new(math.cos(angle), 0, math.sin(angle))
		-- X along the arc, Y along the ribbon's width: that is what makes it lie flat.
		return newAttachment(part, label, CFrame.fromMatrix(radial * data.radius, tangent, radial))
	end
	local beam = addBeam(part, name, point(data.from, "From"), point(data.to, "To"), data)
	local handle = 4 / 3 * math.tan(math.rad(data.to - data.from) / 4) * data.radius
	beam.CurveSize0 = handle
	beam.CurveSize1 = handle
	beam.Segments = 24
	beam.FaceCamera = false
end

local function build(data: Data): Model
	local model = Instance.new("Model")
	model.Name = data.name
	local root = newPart(model, "Root")
	model.PrimaryPart = root
	for name, emitter in data.emitters or {} do
		addEmitter(root, name, emitter)
	end
	for name, arc in data.arcs or {} do
		addArc(model, name, arc)
	end
	for name, bolt in data.bolts or {} do
		local first = newAttachment(root, `{name}Start`, CFrame.new(vector(bolt.start)))
		local last = newAttachment(root, `{name}Finish`, CFrame.new(vector(bolt.finish)))
		addBeam(root, name, first, last, bolt).FaceCamera = true
	end
	for name, info in data.lights or {} do
		local light = Instance.new("PointLight")
		light.Name = name
		light.Color = Color3.fromRGB(info.color[1], info.color[2], info.color[3])
		light.Range = info.range
		light.Brightness = 0
		light.Parent = newAttachment(root, `{name}Point`, CFrame.new(vector(info.at)))
	end
	return model
end

return table.freeze({ build = build })
