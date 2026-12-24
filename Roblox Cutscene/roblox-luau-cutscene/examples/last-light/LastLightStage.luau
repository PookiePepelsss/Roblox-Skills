--!strict
-- Every effect in LAST LIGHT. Shapes are functions of story time, so they freeze with hit
-- stops and stretch with slow motion; particles get their TimeScale from the same clock.

local Lighting = game:GetService("Lighting")
local SoundService = game:GetService("SoundService")

local Look = require(script.Parent.LastLightLook)
local ScenePlayer = require(script.Parent.ScenePlayer)
local SceneRig = require(script.Parent.SceneRig)

type Event = ScenePlayer.Event
type Live = { from: number, to: number, draw: (age: number, u: number) -> (), clean: () -> () }

type Mood = Look.Mood

local rgb = Color3.fromRGB

local function lerpMood(a: Mood, b: Mood, u: number): Mood
	return {
		top = a.top:Lerp(b.top, u), middle = a.middle:Lerp(b.middle, u), low = a.low:Lerp(b.low, u), sun = a.sun:Lerp(b.sun, u),
		ambient = a.ambient:Lerp(b.ambient, u), key = a.key:Lerp(b.key, u), ridge = a.ridge:Lerp(b.ridge, u), tint = a.tint:Lerp(b.tint, u),
		brightness = math.lerp(a.brightness, b.brightness, u), saturation = math.lerp(a.saturation, b.saturation, u), contrast = math.lerp(a.contrast, b.contrast, u),
	}
end

local function tone(name: string?): Color3
	return if name == "red" then Look.red else Look.blue
end

local function new(rigs: { [string]: SceneRig.Rig }, data: ScenePlayer.SceneData, sword: { hand: Model, sheath: Model }): ScenePlayer.Stage
	local set = workspace:WaitForChild("LastLight")
	set:WaitForChild("Sky"):WaitForChild("Paint"):WaitForChild("Sun")
	local folder = Instance.new("Folder")
	folder.Name = "LastLightEffects"
	folder.Parent = workspace
	local random = Random.new(11)
	local now, rate = 0, 1
	local lives: { Live } = {}
	local emitters: { [ParticleEmitter]: boolean } = {}

	-- ------------------------------------------------------------ screen
	local gui = Instance.new("ScreenGui")
	gui.Name = "LastLightScreen"
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 50
	gui.Parent = (game:GetService("Players").LocalPlayer :: Player):WaitForChild("PlayerGui")
	local function sheet(name: string, order: number, color: Color3): Frame
		local frame = Instance.new("Frame")
		frame.Name = name
		frame.Size = UDim2.fromScale(1, 1)
		frame.BorderSizePixel = 0
		frame.BackgroundColor3 = color
		frame.BackgroundTransparency = 1
		frame.ZIndex = order
		frame.Parent = gui
		return frame
	end
	local linesLayer = sheet("Lines", 2, Look.white)
	local top, bottom = sheet("Top", 8, Color3.new()), sheet("Bottom", 8, Color3.new())
	top.BackgroundTransparency, bottom.BackgroundTransparency = 0, 0
	bottom.AnchorPoint, bottom.Position = Vector2.new(0, 1), UDim2.fromScale(0, 1)
	local curtain = sheet("Curtain", 9, Color3.new())
	local title = Instance.new("TextLabel")
	title.BackgroundTransparency = 1
	title.Size = UDim2.fromScale(1, 0.2)
	title.Position = UDim2.fromScale(0, 0.32)
	title.FontFace = Font.new("rbxasset://fonts/families/Michroma.json", Enum.FontWeight.Bold)
	title.TextColor3 = Look.white
	title.TextScaled = true
	title.TextTransparency = 1
	title.ZIndex = 7
	title.Parent = gui
	local limit = Instance.new("UITextSizeConstraint")
	limit.MaxTextSize = 84
	limit.Parent = title
	local barSize, barGoal, barSpeed = 0.1, 0.1, 1

	local grade = Instance.new("ColorCorrectionEffect")
	grade.Name = "LastLightGrade"
	grade.Parent = Lighting
	local bloom = Instance.new("BloomEffect")
	bloom.Name = "LastLightBloom"
	bloom.Intensity, bloom.Size, bloom.Threshold = 0.55, 30, 1.6
	bloom.Parent = Lighting

	-- ------------------------------------------------------------ mood
	local mood, moodFrom, moodTo, moodStart, moodTime = Look.moods.dusk, Look.moods.dusk, Look.moods.dusk, 0, 0
	local paper = (set :: any).Sky.Paint
	local ridges: { BasePart } = {}
	for _, item in set:GetChildren() do
		if item:IsA("BasePart") and string.find(item.Name, "Ridge", 1, true) then
			ridges[#ridges + 1] = item
		end
	end
	local function paintMood(value: Mood)
		mood = value
		paper.Gradient.UIGradient.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, value.top), ColorSequenceKeypoint.new(0.45, value.top:Lerp(value.middle, 0.45)),
			ColorSequenceKeypoint.new(0.62, value.middle), ColorSequenceKeypoint.new(0.75, value.low), ColorSequenceKeypoint.new(1, value.low),
		})
		for _, disc in paper.Sun:GetChildren() do
			disc.BackgroundColor3 = if disc.Name == "Disc" then value.sun else value.low:Lerp(value.sun, 0.4)
		end
		for _, ridge in ridges do
			ridge.Color = if ridge.Name == "Ridge1" then value.ridge:Lerp(value.middle, 0.35) else value.ridge
		end
		Lighting.Ambient = value.ambient
		Lighting.OutdoorAmbient = value.ambient
		Lighting.ColorShift_Top = value.key
		Lighting.Brightness = value.brightness
		grade.Saturation, grade.Contrast, grade.TintColor = value.saturation, value.contrast, value.tint
	end

	-- ------------------------------------------------------------ building blocks
	local function live(seconds: number, draw: (number, number) -> (), clean: () -> ())
		lives[#lives + 1] = { from = now, to = now + seconds, draw = draw, clean = clean }
		draw(0, 0)
	end
	local function until_(stop: number, draw: (number, number) -> (), clean: () -> ())
		live(math.max(0.02, stop - now), draw, clean)
	end
	local function solid(size: Vector3, frame: CFrame, color: Color3, material: Enum.Material?, shape: Enum.PartType?): Part
		local part = Instance.new("Part")
		part.Anchored, part.CanCollide, part.CanQuery, part.CanTouch, part.CastShadow = true, false, false, false, false
		part.Material = material or Enum.Material.Neon
		part.Shape = shape or Enum.PartType.Block
		part.Size, part.CFrame, part.Color = size, frame, color
		part.Parent = folder
		return part
	end
	local function keys(points: { { number } }, scale: number?): NumberSequence
		local list = {}
		for i, p in points do
			list[i] = NumberSequenceKeypoint.new(p[1], p[2] * (scale or 1), (p[3] or 0) * (scale or 1))
		end
		return NumberSequence.new(list)
	end
	type Spray = { texture: string, color: Color3, fade: Color3?, size: { { number } }, life: { number }, speed: { number }, spread: number?, drag: number?, pull: number?, glow: number?, hold: number?, streak: boolean?, scale: number?, bright: number?, spin: number?, z: number? }
	local function emitter(parent: Instance, s: Spray): ParticleEmitter
		local e = Instance.new("ParticleEmitter")
		e.Texture = Look.textures[s.texture]
		e.Color = ColorSequence.new(s.color, s.fade or s.color)
		e.Size = keys(s.size, s.scale)
		e.Transparency = if s.texture == "smoke" or s.texture == "cloud" then keys({ { 0, 1 }, { 0.12, s.hold or 0.45 }, { 0.5, (s.hold or 0.45) * 0.5 + 0.5 }, { 1, 1 } }) else keys({ { 0, s.hold or 0 }, { 0.6, 0.2 }, { 1, 1 } })
		e.Lifetime = NumberRange.new(s.life[1], s.life[2])
		e.Speed = NumberRange.new(s.speed[1] * (s.scale or 1), s.speed[2] * (s.scale or 1))
		e.SpreadAngle = Vector2.new(s.spread or 180, s.spread or 180)
		e.Drag = s.drag or 3
		e.Acceleration = Vector3.new(0, s.pull or 0, 0)
		e.LightEmission = s.glow or 1
		e.LightInfluence = if (s.glow or 1) > 0.5 then 0 else 0.7
		e.Brightness = s.bright or 3
		e.Rotation = NumberRange.new(0, 360)
		e.RotSpeed = NumberRange.new(-(s.spin or 40), s.spin or 40)
		e.ZOffset = s.z or 0
		e.EmissionDirection = Enum.NormalId.Top
		if s.streak then
			e.Orientation = Enum.ParticleOrientation.VelocityParallel
			e.Squash = NumberSequence.new(-2.4)
			e.Rotation = NumberRange.new(0)
			e.RotSpeed = NumberRange.new(0)
		end
		e.Enabled = false
		e.TimeScale = math.clamp(rate, 0.02, 1)
		e.Parent = parent
		emitters[e] = true
		return e
	end
	-- A puff, burst, or shower at a point. `up` aims it.
	local function spray(position: Vector3, count: number, s: Spray, up: Vector3?)
		local holder = solid(Vector3.new(0.2, 0.2, 0.2), CFrame.new(position) * (if up then CFrame.fromMatrix(Vector3.zero, up:Cross(Vector3.zAxis).Unit, up.Unit) else CFrame.identity), Look.white)
		holder.Transparency = 1
		local e = emitter(holder, s)
		e:Emit(count)
		live(s.life[2] + 0.1, function() end, function()
			emitters[e] = nil
			holder:Destroy()
		end)
	end
	local function glow(position: Vector3, color: Color3, range: number, power: number, seconds: number)
		local holder = solid(Vector3.new(0.1, 0.1, 0.1), CFrame.new(position + Vector3.new(0, 0, 3)), Look.white)
		holder.Transparency = 1
		local light = Instance.new("PointLight")
		light.Color, light.Range, light.Shadows = color, range, false
		light.Parent = holder
		live(seconds, function(_, u)
			light.Brightness = power * 0.45 * (1 - u) ^ 2
		end, function()
			holder:Destroy()
		end)
	end
	-- A ring facing the camera, or lying on the ground.
	local function ring(position: Vector3, fromSize: number, toSize: number, seconds: number, color: Color3, thick: number, ground: boolean?)
		local plate = solid(Vector3.new(1, 0.05, 1), CFrame.new(position.X, position.Y, if ground then position.Z else position.Z - 2.5), Look.white)
		plate.Transparency = 1
		local host: any
		if ground then
			host = Instance.new("SurfaceGui")
			host.Face = Enum.NormalId.Top
			host.CanvasSize = Vector2.new(512, 512)
			host.Brightness = 3
		else
			host = Instance.new("BillboardGui")
			host.AlwaysOnTop = false
			host.Brightness = 3
			host.MaxDistance = 2000
		end
		host.LightInfluence = 0
		host.Adornee = plate
		host.Parent = plate
		local circle = Instance.new("Frame")
		circle.AnchorPoint, circle.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
		circle.Size = UDim2.fromScale(0.86, 0.86)
		circle.BackgroundTransparency = 1
		circle.Parent = host
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0.5, 0)
		corner.Parent = circle
		local stroke = Instance.new("UIStroke")
		stroke.Color = color
		stroke.Parent = circle
		live(seconds, function(_, u)
			local grown = fromSize + (toSize - fromSize) * (1 - (1 - u) ^ 3)
			if ground then
				plate.Size = Vector3.new(grown, 0.05, grown)
				stroke.Thickness = math.max(0.5, thick * 9 * (1 - u))
			else
				host.Size = UDim2.fromScale(grown, grown)
				local camera = workspace.CurrentCamera
				local pixels = if camera then camera.ViewportSize.Y / (2 * math.tan(math.rad(10)) * math.max(20, (camera.CFrame.Position - position).Magnitude)) else 20
				stroke.Thickness = math.max(0.5, thick * 0.55 * pixels * (1 - u) ^ 1.4)
			end
			stroke.Transparency = u ^ 2
		end, function()
			plate:Destroy()
		end)
	end
	local function orb(position: Vector3, fromSize: number, toSize: number, seconds: number, color: Color3)
		-- behind the fighters: a flash should frame them, never cover them
		local ball = solid(Vector3.one, CFrame.new(position.X, position.Y, -3 - toSize / 2), color, Enum.Material.Neon, Enum.PartType.Ball)
		live(seconds * 0.7, function(_, u)
			ball.Size = Vector3.one * (fromSize + (toSize - fromSize) * (1 - (1 - u) ^ 3))
			ball.Transparency = u ^ 0.6
		end, function()
			ball:Destroy()
		end)
	end
	local function streak(a: Vector3, b: Vector3, thick: number, seconds: number, color: Color3)
		local middle = (a + b) / 2
		local bar = solid(Vector3.new(thick, thick, (b - a).Magnitude), CFrame.lookAt(middle, b), color)
		local length = (b - a).Magnitude
		live(seconds, function(_, u)
			local body = if u < 0.15 then u / 0.15 else 1
			local thin = thick * (1 - math.max(0, u - 0.15) / 0.85) ^ 1.5
			bar.Size = Vector3.new(math.max(0.01, thin), math.max(0.01, thin), math.max(0.05, length * body))
		end, function()
			bar:Destroy()
		end)
	end
	-- Chunks on ballistic paths that settle on the floor.
	local function chunks(position: Vector3, count: number, size: number, throw: Vector3, wild: number, color: Color3, seconds: number, hot: Color3?)
		for _ = 1, count do
			local s = size * random:NextNumber(0.35, 1.1)
			local start = position + Vector3.new(random:NextNumber(-1, 1), random:NextNumber(-1, 1), random:NextNumber(-1, 1)) * size
			local v = throw + Vector3.new(random:NextNumber(-1, 1), random:NextNumber(-0.3, 1), random:NextNumber(-0.7, 0.4)) * wild
			local spin = Vector3.new(random:NextNumber(-9, 9), random:NextNumber(-9, 9), random:NextNumber(-9, 9))
			local bit = solid(Vector3.new(s, s * random:NextNumber(0.6, 1), s * 0.9), CFrame.new(start), if hot and random:NextNumber() < 0.3 then hot else color:Lerp(Color3.new(), random:NextNumber(0, 0.35)), if hot and random:NextNumber() < 0.2 then Enum.Material.Neon else Enum.Material.Slate)
			local floor = s * 0.35
			local gravity = 70
			local landing = (v.Y + math.sqrt(math.max(0, v.Y ^ 2 + 2 * gravity * math.max(0, start.Y - floor)))) / gravity
			live(seconds, function(age, u)
				local t = math.min(age, landing)
				local p = start + v * t - Vector3.new(0, gravity / 2 * t * t, 0)
				bit.CFrame = CFrame.new(p.X, math.max(p.Y, floor), p.Z) * CFrame.Angles(spin.X * t, spin.Y * t, spin.Z * t)
				bit.Transparency = math.clamp((u - 0.8) * 5, 0, 1)
			end, function()
				bit:Destroy()
			end)
		end
	end
	local function dust(position: Vector3, count: number, scale: number, up: Vector3?)
		spray(position, count, { texture = "smoke", color = mood.low:Lerp(rgb(120, 108, 112), 0.7), fade = rgb(70, 62, 70), size = { { 0, 1.2, 0.4 }, { 0.4, 3, 0.8 }, { 1, 4.6, 1 } }, life = { 0.6, 1.3 }, speed = { 4, 15 }, spread = 75, drag = 4, glow = 0.05, hold = 0.5, scale = scale, bright = 1, pull = 1.5 }, up or Vector3.yAxis)
	end
	-- Cool or warm sparks flying from a contact.
	local function sparks(position: Vector3, count: number, color: Color3, scale: number, up: Vector3?, spread: number?)
		spray(position, count, { texture = "spark", color = Look.white, fade = color, size = { { 0, 0.55, 0.2 }, { 1, 0.05 } }, life = { 0.18, 0.5 }, speed = { 18, 60 }, spread = spread or 180, drag = 4, streak = true, scale = scale, bright = 6, pull = -30, z = 2 }, up)
	end

	local shakeAmount, shakeFloor, shakeFloorUntil = 0, 0, 0
	local function shake(amount: number)
		shakeAmount = math.min(1.3, math.max(shakeAmount, amount) + amount * 0.15)
	end

	-- ------------------------------------------------------------ sound
	local soundFolder = Instance.new("Folder")
	soundFolder.Name = "LastLightSounds"
	soundFolder.Parent = SoundService
	local music = Instance.new("Sound")
	music.SoundId, music.Volume = "rbxassetid://9046506025", 0
	music.Parent = soundFolder
	local musicGoal, quietUntil = 0.55, 0
	local function sound(name: string?, volume: number?, pitch: number?)
		local info = if name then Look.sounds[name] else nil
		if not info then
			return
		end
		local item = Instance.new("Sound")
		item.SoundId = info[1]
		item.Volume = info[2] * (volume or 1)
		item.PlaybackSpeed = info[3] * (pitch or 1) * random:NextNumber(0.94, 1.06)
		item.Parent = soundFolder
		item.Ended:Once(function()
			item:Destroy()
		end)
		item:Play()
	end

	-- ------------------------------------------------------------ impact frames
	local backing = solid(Vector3.new(400, 220, 0.5), CFrame.new(0, 0, -9), Look.white, Enum.Material.Neon)
	backing.Transparency = 1
	local silhouettes: { Highlight } = {}
	for _, rig in rigs do
		local mark = Instance.new("Highlight")
		mark.DepthMode = Enum.HighlightDepthMode.Occluded
		mark.FillTransparency, mark.OutlineTransparency = 1, 1
		mark.Adornee = rig.model
		mark.Parent = folder
		silhouettes[#silhouettes + 1] = mark
	end
	local lines: { Frame } = {}
	for i = 1, 46 do
		local line = Instance.new("Frame")
		line.AnchorPoint = Vector2.new(0, 0.5)
		line.BorderSizePixel = 0
		line.Visible = false
		line.ZIndex = 3
		line.Parent = linesLayer
		local taper = Instance.new("UIGradient")
		taper.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.35, 0.1), NumberSequenceKeypoint.new(1, 0) })
		taper.Parent = line
		lines[i] = line
	end
	local impactClock, impactTime, impactAt, inverted = 0, 0, Vector3.zero, false
	local impactCount = 0
	-- Radial lines around a world point, redrawn a dozen times a second.
	local function drawLines(center: Vector3, color: Color3, strength: number, tick: number)
		local camera = workspace.CurrentCamera
		if not camera then
			return
		end
		local view = camera.ViewportSize
		local point = camera:WorldToViewportPoint(center)
		local pattern = Random.new(tick)
		for _, line in lines do
			local angle = pattern:NextNumber(0, math.pi * 2)
			local gap = view.Y * pattern:NextNumber(0.24, 0.5)
			line.Visible = true
			line.BackgroundColor3 = color
			line.BackgroundTransparency = 1 - strength
			line.Position = UDim2.fromOffset(point.X + math.cos(angle) * (gap + view.X * 0.5), point.Y + math.sin(angle) * (gap + view.X * 0.5))
			line.AnchorPoint = Vector2.new(0.5, 0.5)
			line.Size = UDim2.fromOffset(view.X, pattern:NextNumber(1, view.Y * 0.012))
			line.Rotation = math.deg(angle)
		end
	end
	local speedUntil, speedAt = 0, Vector3.zero

	-- ------------------------------------------------------------ after-images
	local bodyNames = { "Head", "UpperTorso", "LowerTorso", "RightUpperArm", "RightLowerArm", "RightHand", "LeftUpperArm", "LeftLowerArm", "LeftHand", "RightUpperLeg", "RightLowerLeg", "RightFoot", "LeftUpperLeg", "LeftLowerLeg", "LeftFoot" }
	local function ghost(rig: SceneRig.Rig, color: Color3, seconds: number, strength: number)
		local copies: { BasePart } = {}
		for _, name in bodyNames do
			local source = rig.parts[name]
			if source then
				local copy = source:Clone()
				for _, item in copy:GetChildren() do
					item:Destroy()
				end
				if copy:IsA("MeshPart") then
					copy.TextureID = ""
				end
				copy.Material, copy.Color, copy.CastShadow = Enum.Material.Neon, color, false
				copy.CFrame = rig.at(name) - Vector3.new(0, 0, 0.6)
				copy.Parent = folder
				copies[#copies + 1] = copy
			end
		end
		live(seconds, function(_, u)
			for _, copy in copies do
				copy.Transparency = 1 - strength * (1 - u)
			end
		end, function()
			for _, copy in copies do
				copy:Destroy()
			end
		end)
	end

	local function where(event: Event): Vector3
		if event.x then
			return Vector3.new(event.x, event.y or 0.2, 0)
		end
		return rigs[event.on].at(event.part or "UpperTorso").Position
	end
	local function colorOf(event: Event): Color3
		return tone(event.color or if event.on == "rival" then "red" else "blue")
	end
	-- Something that repeats while an effect lasts.
	local function every(gap: number, action: (number) -> ()): (number) -> ()
		local last = -1
		return function(age: number)
			local tick = math.floor(age / gap)
			if tick ~= last then
				last = tick
				action(tick)
			end
		end
	end

	-- ------------------------------------------------------------ sword
	local hero = rigs.hero
	local swordTrail = (sword.hand :: any).Blade.Trail :: Trail
	local trailUntil = 0
	local function setSword(state: string)
		local held = state == "hand"
		for _, item in sword.hand:GetDescendants() do
			if item:IsA("BasePart") then
				item.Transparency = if held then 0 else 1
			end
		end
		for _, item in sword.sheath:GetDescendants() do
			if item:IsA("BasePart") and item.Name == "Hilt" then
				item.Transparency = if held then 1 else 0
			end
		end
	end
	local swordKeys = data.actors.hero.sword or {}

	-- ------------------------------------------------------------ the effects
	local effects: { [string]: (Event) -> () } = {}
	local hiddenUntil: { [string]: number } = {}
	local shades: { BasePart } = {}
	for _, item in rigs.rival.model:GetDescendants() do
		if item:IsA("BasePart") and item:GetAttribute("Eyes") then
			shades[#shades + 1] = item
		end
	end

	function effects.fadeIn(e)
		live(e.time, function(_, u)
			curtain.BackgroundTransparency = u
		end, function()
			curtain.BackgroundTransparency = 1
		end)
	end
	function effects.fadeOut(e)
		live(e.time, function(_, u)
			curtain.BackgroundTransparency = 1 - u
		end, function()
			curtain.BackgroundTransparency = 0
		end)
	end
	function effects.title(e)
		title.Text = e.text
		live(e.time, function(age, u)
			title.TextTransparency = 1 - math.clamp(age / 0.4, 0, 1) * math.clamp((1 - u) * 5, 0, 1)
			title.Position = UDim2.fromScale(0, 0.33 - 0.01 * u)
		end, function()
			title.TextTransparency = 1
		end)
	end
	function effects.music(e)
		if e.name == "calm" then
			musicGoal = 0.25
		else
			sound("wind")
		end
	end
	function effects.mood(e)
		moodFrom, moodTo, moodStart, moodTime = mood, Look.moods[e.name], now, e.time
	end
	function effects.sound(e)
		sound(e.name)
	end
	function effects.silence(e)
		quietUntil = now + e.time
	end
	function effects.bars(e)
		barGoal, barSpeed = e.size, math.abs(e.size - barSize) / e.time
	end
	function effects.rumble(e)
		shakeFloor, shakeFloorUntil = e.strength, now + e.time
	end
	function effects.impact(e)
		impactClock, impactTime = e.time, e.time
		impactCount += 1
		inverted = impactCount % 2 == 0
		local nearest = Vector3.new(SceneRig.curve(data.camera.x, now), SceneRig.curve(data.camera.y, now), 0)
		impactAt = nearest
	end
	function effects.dust(e)
		local p = where(e)
		dust(Vector3.new(p.X, 0.3, 0.5), if e.big then 12 else 5, if e.big then 1 else 0.55)
	end
	function effects.crack(e)
		for i = 1, 9 do
			local angle = (i / 9) * math.pi * 2 + random:NextNumber(-0.3, 0.3)
			local from = Vector3.new(e.x, 0.04, 0)
			for _ = 1, 3 do
				local to = from + Vector3.new(math.cos(angle) * 2.2, 0, math.sin(angle) * 1.6) + Vector3.new(random:NextNumber(-0.6, 0.6), 0, random:NextNumber(-0.4, 0.4))
				local seam = solid(Vector3.new(0.12, 0.05, (to - from).Magnitude), CFrame.lookAt((from + to) / 2, to), Color3.new(0.02, 0.02, 0.03), Enum.Material.SmoothPlastic)
				live(3.5, function(_, u)
					seam.Transparency = math.clamp((u - 0.8) * 5, 0, 1)
				end, function()
					seam:Destroy()
				end)
				from = to
			end
		end
	end
	function effects.aura(e)
		local rig, color, power = rigs[e.on], colorOf(e), if e.big then 1.5 else 1
		local holder = solid(Vector3.new(2.4, 0.3, 1.2), CFrame.new(), Look.white)
		holder.Transparency = 1
		local flames = emitter(holder, { texture = "fire", color = color:Lerp(Look.white, 0.55), fade = color, size = { { 0, 1.6, 0.4 }, { 0.3, 2.6, 0.6 }, { 1, 0.3 } }, life = { 0.3, 0.6 }, speed = { 10, 20 }, spread = 12, drag = 0, scale = power, bright = 2.4, hold = 0.45, z = -1.2 })
		flames.Rate = 70
		local motes = emitter(holder, { texture = "spark", color = Look.white, fade = color, size = { { 0, 0.4, 0.2 }, { 1, 0 } }, life = { 0.4, 0.9 }, speed = { 14, 30 }, spread = 28, drag = 1, streak = true, scale = power, bright = 5 })
		motes.Rate = 34
		flames.Enabled, motes.Enabled = true, true
		local light = Instance.new("PointLight")
		light.Color, light.Range, light.Shadows = color, 20 * power, false
		light.Parent = holder
		local rim = Instance.new("Highlight")
		rim.Adornee, rim.FillColor, rim.OutlineColor = rig.model, color, color:Lerp(Look.white, 0.4)
		rim.DepthMode = Enum.HighlightDepthMode.Occluded
		rim.Parent = folder
		local wind = every(0.22 / power, function()
			local p = rig.at("LowerTorso").Position
			if p.Y < 5 then
				ring(Vector3.new(p.X, 0.15, 0), 3, 13 * power, 0.45, color:Lerp(Look.white, 0.4), 0.5, true)
			end
		end)
		local pebbles = every(0.09, function()
			local p = rig.at("LowerTorso").Position
			local x, z, size = p.X + random:NextNumber(-6, 6) * power, random:NextNumber(-3, 2), random:NextNumber(0.12, 0.42)
			local pebble = solid(Vector3.one * size, CFrame.new(x, 0, z), rgb(70, 62, 72), Enum.Material.Slate)
			local speed, turn = random:NextNumber(3, 9), random:NextNumber(-4, 4)
			live(0.8, function(age, u)
				pebble.CFrame = CFrame.new(x, age * speed, z) * CFrame.Angles(age * turn, age * turn, 0)
				pebble.Transparency = math.clamp((u - 0.7) * 3.3, 0, 1)
			end, function()
				pebble:Destroy()
			end)
		end)
		until_(e.stop, function(age)
			local p = rig.at("LowerTorso").Position
			holder.CFrame = CFrame.new(p.X, math.max(0.2, p.Y - 2), 0)
			local flicker = 0.75 + 0.25 * math.noise(age * 13, 4)
			light.Brightness = 3.2 * power * flicker
			rim.FillTransparency = 0.86 - 0.1 * flicker
			rim.OutlineTransparency = 0.35
			wind(age)
			if p.Y < 5 then
				pebbles(age)
			end
		end, function()
			flames.Enabled, motes.Enabled = false, false
			rim:Destroy()
			light:Destroy()
			live(1, function() end, function()
				emitters[flames], emitters[motes] = nil, nil
				holder:Destroy()
			end)
		end)
	end
	function effects.burst(e)
		local p = rigs[e.on].at("LowerTorso").Position
		local color, back = colorOf(e), -rigs[e.on].facing()
		dust(Vector3.new(p.X, 0.4, 0.4), 10, 0.9, Vector3.new(back, 0.7, 0))
		ring(Vector3.new(p.X, p.Y, -0.5), 1, 9, 0.3, color:Lerp(Look.white, 0.5), 0.4)
		sparks(p, 10, color, 0.8, Vector3.new(back, 0.3, 0), 30)
		sound("whoosh")
	end
	local function star(p: Vector3, size: number)
		for i = 0, 2 do
			local angle = i * math.pi / 3 + random:NextNumber(0, 1)
			local d = Vector3.new(math.cos(angle), math.sin(angle), 0) * size * (if i == 0 then 1.5 else 0.9)
			streak(p - d, p + d, 0.22 * size ^ 0.5, 0.16, Look.white)
		end
	end
	function effects.clash(e)
		local p = Vector3.new(e.x, e.y, 0)
		shake(e.shake)
		star(p + Vector3.new(0, 0, 1.5), 4)
		orb(p, 1, 9, 0.28, Look.white)
		glow(p, Look.white, 40, 9, 0.5)
		ring(p, 2, 34, 0.55, Look.white, 1.1)
		ring(p, 1, 22, 0.7, Look.blue, 0.6)
		ring(p, 1, 16, 0.8, Look.red, 0.5)
		ring(Vector3.new(e.x, 0.12, 0), 4, 60, 0.7, Look.white, 1.4, true)
		sparks(p, 34, Look.blue, 1.3, Vector3.new(-1, 0.6, 0), 60)
		sparks(p, 34, Look.red, 1.3, Vector3.new(1, 0.6, 0), 60)
		for _, side in { -1, 1 } do
			dust(Vector3.new(e.x + side * 3, 0.4, -1), 16, 1.6, Vector3.new(side, 0.35, 0))
		end
		chunks(Vector3.new(e.x, 0.3, 0), 18, 0.8, Vector3.new(0, 24, 0), 20, rgb(70, 62, 72), 1.6)
	end
	local function contact(p: Vector3, direction: number, color: Color3, scale: number)
		star(p, 1.5 * scale)
		orb(p, 0.4, 2.6 * scale, 0.12, Look.white)
		ring(p, 0.6, 7 * scale, 0.22, color:Lerp(Look.white, 0.6), 0.34)
		glow(p, color, 14 * scale, 5, 0.2)
		sparks(p, math.floor(16 * scale), color, 0.9 * scale, Vector3.new(direction, 0.35, 0), 55)
	end
	function effects.hit(e)
		local attacker = rigs[e.by]
		local victim = rigs[e.on].at("UpperTorso").Position
		local direction = attacker.facing()
		local p = victim + Vector3.new(-direction * 0.7, 0.2, 0.8)
		local color = if e.by == "rival" then Look.red else Look.blue
		contact(p, direction, color, if e.big then 1.9 else 1.15)
		shake(e.shake)
		sound(e.sound)
		if e.big then
			sound("boom", 0.7)
			ring(p, 1, 20, 0.4, Look.white, 0.7)
			for i = 1, 7 do
				local angle = i * 0.9 + random:NextNumber(-0.2, 0.2)
				streak(p + Vector3.new(math.cos(angle), math.sin(angle), 0) * 1.6, p + Vector3.new(math.cos(angle), math.sin(angle), 0) * random:NextNumber(4, 8), 0.2, 0.2, Look.white)
			end
		end
		if e.speed then
			speedUntil, speedAt = now + 0.2, p
		end
	end
	function effects.block(e)
		local p = where(e) + Vector3.new(0, 0, 1)
		orb(p, 0.4, 1.8, 0.1, Look.white)
		ring(p, 0.5, 4.5, 0.18, Look.white, 0.24)
		sparks(p, 12, rgb(255, 210, 140), 0.8)
		shake(e.shake or 0.18)
		sound(e.sound or "punch", 0.7, 1.2)
	end
	function effects.whiff(e)
		local p = where(e)
		local d = rigs[e.on].facing()
		for i = -1, 1 do
			streak(p + Vector3.new(-d * 3, i * 0.5, 0.5), p + Vector3.new(d * 2, i * 0.3, 0.5), 0.07, 0.2, Look.white)
		end
		if e.big then
			dust(Vector3.new(p.X, 0.4, 0), 8, 0.9, Vector3.new(d, 0.5, 0))
		end
		sound("whoosh", 0.8, 1.3)
	end
	function effects.skid(e)
		local rig = rigs[e.on]
		local kick = every(0.045, function()
			local p = rig.at("LeftFoot").Position
			dust(Vector3.new(p.X, 0.2, 0.6), 2, 0.6, Vector3.new(rig.facing(), 1, 0))
			sparks(Vector3.new(p.X, 0.15, 0.6), 2, rgb(255, 190, 110), 0.5, Vector3.new(rig.facing(), 0.6, 0), 25)
		end)
		live(e.time, kick, function() end)
	end
	function effects.ghosts(e)
		local rig, color = rigs[e.on], colorOf(e)
		live(e.time, every(0.04, function()
			ghost(rig, color, 0.28, 0.5)
		end), function() end)
	end
	function effects.launch(e)
		local color = colorOf(e)
		ring(Vector3.new(e.x, 0.12, 0), 2, 26, 0.5, Look.white, 1, true)
		dust(Vector3.new(e.x, 0.4, -0.5), 16, 1.4)
		chunks(Vector3.new(e.x, 0.4, 0), 12, 0.7, Vector3.new(0, 34, 0), 14, rgb(70, 62, 72), 1.7)
		for i = 1, 6 do
			local x = e.x + random:NextNumber(-2, 2)
			streak(Vector3.new(x, 1, -1), Vector3.new(x, random:NextNumber(12, 24), -1), 0.1, 0.35 + i * 0.02, color:Lerp(Look.white, 0.4))
		end
		sound("whoosh", 1.4, 0.8)
	end
	function effects.vanish(e)
		local rig = rigs[e.on]
		hiddenUntil[e.on] = e["until"]
		ghost(rig, Look.blue:Lerp(Look.white, 0.4), 0.16, 0.7)
		rig.setHidden(true)
		local p = rig.at("UpperTorso").Position
		for i = -2, 2 do
			streak(p + Vector3.new(-2.5, i * 0.7, 0), p + Vector3.new(2.5, i * 0.7, 0), 0.08, 0.14, Look.white)
		end
	end
	function effects.blink(e)
		local p = rigs[e.on].at("UpperTorso").Position
		for i = -2, 2 do
			streak(p + Vector3.new(-3, i * 0.6, -0.5), p + Vector3.new(3, i * 0.6, -0.5), 0.1, 0.12, Look.blue:Lerp(Look.white, 0.5))
		end
		ring(p, 0.5, 6, 0.16, Look.blue, 0.3)
		sound("whoosh", 0.6, 1.6)
	end
	-- A bright tail behind a body thrown across the stage.
	local function tail(rig: SceneRig.Rig, color: Color3, stop: number, width: number)
		local last = rig.at("UpperTorso").Position
		until_(stop, function()
			local p = rig.at("UpperTorso").Position
			if (p - last).Magnitude > 0.3 then
				streak(last - Vector3.new(0, 0, 0.8), p - Vector3.new(0, 0, 0.8), width, 0.34, color)
				streak(last - Vector3.new(0, 0, 0.5), p - Vector3.new(0, 0, 0.5), width * 0.45, 0.22, Look.white)
				last = p
			end
		end, function() end)
	end
	function effects.meteor(e)
		tail(rigs[e.on], colorOf(e), e.stop, 2.4)
	end
	function effects.trail(e)
		tail(rigs[e.on], Look.red, e.stop, 2)
		live(e.stop - now, every(0.05, function()
			local p = rigs[e.on].at("UpperTorso").Position
			ring(p, 1, 9, 0.28, Look.white, 0.25)
			dust(Vector3.new(p.X, 0.3, 0), 3, 1.1)
		end), function() end)
	end
	-- Slabs that jut out of the ground around a point.
	local function spikes(x: number, count: number, reach: number, tall: number, stay: number)
		for i = 1, count do
			local side = if i % 2 == 0 then 1 else -1
			local far = reach * random:NextNumber(0.35, 1)
			local height = tall * (1.15 - far / reach * 0.7) * random:NextNumber(0.6, 1.1)
			local slab = solid(Vector3.new(random:NextNumber(0.9, 2), height, random:NextNumber(0.8, 1.6)), CFrame.new(), rgb(74, 66, 76):Lerp(Color3.new(), random:NextNumber(0, 0.4)), Enum.Material.Basalt)
			slab.CastShadow = true
			local spot = CFrame.new(x + side * far, 0, random:NextNumber(-3.5, -0.8)) * CFrame.Angles(random:NextNumber(-0.2, 0.2), random:NextNumber(-0.6, 0.6), -side * random:NextNumber(0.35, 0.85))
			live(stay, function(age, u)
				local out = 1 - (1 - math.clamp((age - far * 0.004) / 0.09, 0, 1)) ^ 3
				slab.CFrame = spot * CFrame.new(0, height * (out * 0.8 - 0.55) - height * math.clamp((u - 0.92) * 12, 0, 1), 0)
			end, function()
				slab:Destroy()
			end)
		end
	end
	local function blast(p: Vector3, color: Color3, scale: number)
		orb(p, 2, 13 * scale, 0.35, Look.white)
		orb(p, 1, 17 * scale, 0.5, color)
		glow(p + Vector3.new(0, 3, 4), color, 60, 10, 0.8)
		ring(p, 3, 46 * scale, 0.6, Look.white, 1.4)
		ring(Vector3.new(p.X, 0.12, 0), 5, 80 * scale, 0.9, color:Lerp(Look.white, 0.5), 2, true)
		spray(p, math.floor(18 * scale), { texture = "core", color = Look.white, fade = color, size = { { 0, 3 }, { 0.3, 8, 2 }, { 1, 3 } }, life = { 0.25, 0.6 }, speed = { 8, 26 }, drag = 4, scale = scale, bright = 3 })
		spray(p, math.floor(22 * scale), { texture = "cloud", color = color:Lerp(rgb(90, 76, 82), 0.6), fade = rgb(40, 34, 42), size = { { 0, 3 }, { 0.4, 9, 2 }, { 1, 14, 3 } }, life = { 0.9, 2 }, speed = { 8, 34 }, spread = 80, drag = 3, glow = 0.1, hold = 0.3, scale = scale, bright = 1, z = -2 }, Vector3.yAxis)
		sparks(p, math.floor(60 * scale), color, 1.6 * scale, Vector3.yAxis, 85)
		chunks(p, math.floor(26 * scale), 1.2, Vector3.new(0, 38, 0), 30, rgb(74, 66, 76), 2.4, color)
	end
	function effects.crater(e)
		local p = Vector3.new(e.x, 0.8, 0)
		shake(e.shake)
		blast(p, Look.blue, 1.05)
		spikes(e.x, 18, 9, 3.6, 22)
		for _, side in { -1, 1 } do
			dust(Vector3.new(e.x + side * 5, 0.5, -1), 18, 2, Vector3.new(side, 0.4, 0))
		end
		sound("rubble")
	end
	function effects.slam(e)
		shake(e.shake)
		blast(Vector3.new(e.x, 0.8, 0), Look.red, 1)
		spikes(e.x, 20, 11, 4.4, 20)
		sound("rubble")
	end
	function effects.smoke(e)
		live(e.time, every(0.05, function()
			spray(Vector3.new(e.x + random:NextNumber(-7, 7), random:NextNumber(0.5, 4), random:NextNumber(0.5, 2.5)), 2, { texture = "cloud", color = rgb(84, 72, 80), fade = rgb(40, 34, 42), size = { { 0, 3 }, { 0.5, 8, 2 }, { 1, 10, 2 } }, life = { 0.8, 1.5 }, speed = { 1, 5 }, drag = 1, glow = 0, hold = 0.12, bright = 1, z = 1, pull = 2 })
		end), function() end)
	end
	local function lightEyes(on: boolean)
		for _, part in shades do
			part.Material = if on then Enum.Material.Neon else Enum.Material.SmoothPlastic
			part.Color = if on then rgb(255, 40, 30) else rgb(60, 6, 8)
		end
	end
	function effects.eyes(e)
		lightEyes(true)
		local rig = rigs[e.on]
		local flare = solid(Vector3.new(0.12, 0.12, 0.12), CFrame.new(), rgb(255, 60, 40))
		local wide = solid(Vector3.new(4, 0.07, 0.07), CFrame.new(), rgb(255, 120, 90))
		until_(e.stop, function(age)
			local head = rig.at("Head")
			local p = head.Position + head.LookVector * 0.75 + Vector3.new(0, 0.15, 4.2)
			local pulse = math.clamp(age / 0.15, 0, 1) * (0.75 + 0.25 * math.sin(age * 9))
			flare.CFrame, flare.Size = CFrame.new(p) * CFrame.Angles(0, 0, math.pi / 4), Vector3.one * (0.45 * pulse + 0.02)
			wide.CFrame, wide.Size = CFrame.new(p), Vector3.new(4.6 * pulse + 0.05, 0.07, 0.07)
		end, function()
			flare:Destroy()
			wide:Destroy()
		end)
	end
	function effects.eruption(e)
		local p = rigs[e.on].at("LowerTorso").Position
		shake(e.shake)
		orb(p, 2, 16, 0.4, Look.red)
		ring(p, 2, 44, 0.6, rgb(255, 170, 120), 1.2)
		ring(Vector3.new(p.X, 0.12, 0), 4, 70, 0.8, Look.red, 1.8, true)
		glow(p, Look.red, 50, 10, 0.9)
		for i = 1, 12 do
			local x = p.X + random:NextNumber(-3, 3)
			streak(Vector3.new(x, 0, -1), Vector3.new(x + random:NextNumber(-2, 2), random:NextNumber(12, 30), -1), random:NextNumber(0.2, 0.8), 0.3 + i * 0.03, if i % 3 == 0 then Look.white else Look.red)
		end
		sparks(Vector3.new(p.X, 1, 0), 60, Look.red, 1.6, Vector3.yAxis, 50)
		for _, side in { -1, 1 } do
			dust(Vector3.new(p.X + side * 4, 0.5, 0), 20, 2.2, Vector3.new(side, 0.3, 0))
		end
	end
	function effects.barrage(e)
		local victim, attacker = rigs[e.on], rigs[e.by]
		local count = 0
		until_(e.stop, every(0.05, function()
			count += 1
			local d = attacker.facing()
			local from = attacker.at("UpperTorso").Position + Vector3.new(0, random:NextNumber(-0.6, 1), 0)
			local to = victim.at("UpperTorso").Position + Vector3.new(-d * 0.6, random:NextNumber(-1.7, 2), 0.6)
			for _, name in { "RightUpperArm", "RightLowerArm", "RightHand" } do
				local source = attacker.parts[name]
				local copy = source:Clone()
				for _, item in copy:GetChildren() do
					item:Destroy()
				end
				if copy:IsA("MeshPart") then
					copy.TextureID = ""
				end
				copy.Material, copy.Color = Enum.Material.Neon, Look.red:Lerp(rgb(255, 170, 90), random:NextNumber())
				local along = if name == "RightHand" then 1 elseif name == "RightLowerArm" then 0.72 else 0.38
				copy.CFrame = CFrame.lookAt(from:Lerp(to, along), to) * CFrame.Angles(math.pi / 2, 0, 0)
				copy.Parent = folder
				live(0.11, function(_, u)
					copy.Transparency = 0.25 + 0.75 * u
				end, function()
					copy:Destroy()
				end)
			end
			streak(from + Vector3.new(0, 0, 0.3), to, 0.16, 0.12, rgb(255, 200, 150))
			contact(to, d, Look.red, random:NextNumber(0.6, 1))
			shake(0.2 + count * 0.012)
			if count % 2 == 0 then
				sound("punch", 0.8, random:NextNumber(0.9, 1.25))
			end
			speedUntil, speedAt = now + 0.1, to
		end), function() end)
	end
	local function breakable(x: number): Model?
		return set:FindFirstChild(`Breakable{x}`) :: Model?
	end
	local function smash(x: number, gone: boolean)
		local model = breakable(x)
		if model then
			for _, item in model:GetDescendants() do
				if item:IsA("BasePart") and item.Name ~= "Base" then
					item.Transparency = if gone then 1 else 0
				end
			end
		end
	end
	effects["break"] = function(e)
		smash(e.x, true)
		shake(e.shake)
		sound("rubble")
		sound("heavy", 0.8)
		local p = Vector3.new(e.x, 3, 0)
		orb(p, 1, 6, 0.16, Look.white)
		ring(p, 1, 22, 0.4, Look.white, 0.7)
		chunks(p, 26, 2, Vector3.new(34, 14, 0), 20, rgb(86, 78, 88), 2.6)
		for i = 1, 5 do -- the upper part comes down where it stood
			chunks(Vector3.new(e.x, 4 + i * 2.2, 0), 4, 2.4, Vector3.new(7, 2, 0), 5, rgb(86, 78, 88), 2.8)
		end
		dust(p, 22, 2, Vector3.new(1, 0.4, 0))
	end
	function effects.beamCharge(e)
		local rig = rigs[e.on]
		local ball = solid(Vector3.one, CFrame.new(), rgb(255, 190, 120), Enum.Material.Neon, Enum.PartType.Ball)
		local shell = solid(Vector3.one, CFrame.new(), Look.red, Enum.Material.Neon, Enum.PartType.Ball)
		shell.Transparency = 0.6
		local light = Instance.new("PointLight")
		light.Color, light.Range = Look.red, 26
		light.Parent = ball
		local gather = every(0.03, function()
			local angle, far = random:NextNumber(0, math.pi * 2), random:NextNumber(5, 10)
			local offset = Vector3.new(math.cos(angle), math.sin(angle), 0) * far
			local mote = solid(Vector3.new(0.1, 0.1, 1.4), CFrame.new(), rgb(255, 150, 90))
			live(0.26, function(_, u)
				local p = ball.Position
				mote.CFrame = CFrame.lookAt(p + offset * (1 - u ^ 1.6), p)
			end, function()
				mote:Destroy()
			end)
		end)
		until_(e.stop, function(age, u)
			local p = rig.at("RightHand").Position:Lerp(rig.at("LeftHand").Position, 0.5) + Vector3.new(0, 0, 0.6)
			local size = 0.3 + 1.6 * u + 0.15 * math.sin(age * 50)
			ball.CFrame, ball.Size = CFrame.new(p), Vector3.one * size
			shell.CFrame, shell.Size = CFrame.new(p), Vector3.one * size * 1.7
			light.Brightness = 6 * u
			shakeFloor, shakeFloorUntil = 0.1 + 0.18 * u, now + 0.05
			gather(age)
		end, function()
			ball:Destroy()
			shell:Destroy()
		end)
	end
	-- A tube of fire between two points, redrawn every frame.
	local function tube(color: Color3, see: number): ((Vector3, Vector3, number) -> (), () -> ())
		local part = solid(Vector3.one, CFrame.new(), color, Enum.Material.Neon, Enum.PartType.Cylinder)
		part.Transparency = see
		return function(a: Vector3, b: Vector3, width: number)
			local length = (b - a).Magnitude
			if length < 0.05 then
				part.Size = Vector3.new(0.05, 0.05, 0.05)
				return
			end
			part.Size = Vector3.new(length, width, width)
			part.CFrame = CFrame.lookAt((a + b) / 2, b) * CFrame.Angles(0, math.pi / 2, 0)
		end, function()
			part:Destroy()
		end
	end
	local splitting = false
	function effects.split(e)
		splitting = true
		until_(e.stop, function() end, function()
			splitting = false
		end)
	end
	function effects.beam(e)
		local rig, target = rigs[e.on], rigs[e.target]
		local layers = { { rgb(255, 250, 235), 0, 0.5 }, { rgb(255, 170, 80), 0.35, 0.78 }, { Look.red, 0.62, 1.15 } }
		local drawers: { (Vector3, Vector3, number) -> () } = {}
		local cleaners: { () -> () } = {}
		for i, layer in layers do
			for part = 1, 3 do -- main, upper split, lower split
				local draw, clean = tube(layer[1] :: Color3, (layer[2] :: number) + (if part > 1 then 0.1 else 0))
				drawers[(i - 1) * 3 + part] = draw
				cleaners[#cleaners + 1] = clean
			end
		end
		local lamp = solid(Vector3.new(0.1, 0.1, 0.1), CFrame.new(), Look.white)
		lamp.Transparency = 1
		local light = Instance.new("PointLight")
		light.Color, light.Range, light.Brightness = rgb(255, 140, 70), 60, 7
		light.Parent = lamp
		local fork = every(0.03, function()
			if splitting then
				local tip = target.at("RightHand").Position + Vector3.new(-1.4 * -target.facing(), 1, 0)
				sparks(tip, 5, rgb(255, 180, 90), 1.1, Vector3.new(-target.facing(), random:NextNumber(-0.8, 0.8), 0), 30)
				spray(tip, 2, { texture = "fire", color = rgb(255, 220, 160), fade = Look.red, size = { { 0, 1.4 }, { 1, 0.2 } }, life = { 0.15, 0.35 }, speed = { 20, 44 }, spread = 25, drag = 2, bright = 3 }, Vector3.new(-target.facing(), random:NextNumber(-0.7, 0.7), 0))
			end
			local p = rig.at("RightHand").Position
			spray(p + Vector3.new(rig.facing() * 1.6, 0, 0.8), 1, { texture = "flash", color = Look.white, fade = rgb(255, 160, 80), size = { { 0, 4 }, { 1, 5.5 } }, life = { 0.06, 0.1 }, speed = { 0, 0.1 }, bright = 2 })
		end)
		local pulses = every(0.09, function()
			local a = rig.at("RightHand").Position
			ring(a + Vector3.new(rig.facing() * 2, 0, 0.5), 2, 8, 0.22, rgb(255, 170, 90), 0.4)
		end)
		shake(e.shake)
		until_(e.stop, function(age, u)
			local d = rig.facing()
			local from = rig.at("RightHand").Position:Lerp(rig.at("LeftHand").Position, 0.5) + Vector3.new(d * 0.9, 0, 0)
			local tip = target.at("UpperTorso").Position + Vector3.new(-d * 2.6, 0.2, 0)
			local reach = math.clamp(age / 0.22, 0, 1)
			local to = from:Lerp(Vector3.new(tip.X, from.Y, 0), reach)
			local power = math.clamp((1 - u) * 9, 0, 1) * (2.7 + 0.35 * math.noise(age * 30, 2))
			for i, layer in layers do
				local width = power * (layer[3] :: number)
				drawers[(i - 1) * 3 + 1](from, to, width)
				for part, sign in { 1, -1 } do
					if splitting then
						local far = to + Vector3.new(d * 46, sign * 15, 0)
						drawers[(i - 1) * 3 + 1 + part](to + Vector3.new(0, sign * power * 0.2, 0), far, width * 0.62)
					else
						drawers[(i - 1) * 3 + 1 + part](to, to, 0.05)
					end
				end
			end
			lamp.Position = to + Vector3.new(0, 0, 5)
			shakeFloor, shakeFloorUntil = 0.34, now + 0.05
			fork(age)
			pulses(age)
		end, function()
			for _, clean in cleaners do
				clean()
			end
			lamp:Destroy()
		end)
	end
	function effects.slash(e)
		trailUntil = now + (if e.name == "Draw" then 0.3 else 0.26)
		if e.shake then
			shake(e.shake)
		end
		sound("swing")
		if e.name == "Draw" then
			local p = hero.at("UpperTorso").Position + Vector3.new(hero.facing() * 3, 0, 1)
			streak(p + Vector3.new(3, -7, 0), p + Vector3.new(-3, 9, 0), 0.5, 0.4, Look.white)
			streak(p + Vector3.new(3.2, -7, -0.2), p + Vector3.new(-3.2, 9, -0.2), 1.1, 0.5, Look.blue)
			ring(p, 1, 26, 0.45, Look.blue:Lerp(Look.white, 0.5), 0.7)
		end
	end
	function effects.steam(e)
		live(e.time, every(0.06, function()
			local blade = hero.at("RightHand") * CFrame.new(0, 0, -random:NextNumber(0.5, 3.4))
			spray(blade.Position, 1, { texture = "smoke", color = rgb(220, 214, 214), fade = rgb(120, 116, 122), size = { { 0, 0.4 }, { 1, 1.8 } }, life = { 0.6, 1.1 }, speed = { 1, 3 }, spread = 14, drag = 1, glow = 0.1, hold = 0.65, bright = 1, pull = 5 }, Vector3.yAxis)
			spray(blade.Position, 1, { texture = "spark", color = rgb(255, 190, 110), fade = Look.red, size = { { 0, 0.16 }, { 1, 0 } }, life = { 0.4, 0.9 }, speed = { 1, 4 }, drag = 1, bright = 4, pull = 4 })
		end), function() end)
	end
	function effects.parry(e)
		local p = where(e) + Vector3.new(0, 0, 1)
		shake(e.shake)
		orb(p, 0.6, 5, 0.2, Look.white)
		ring(p, 1, 24, 0.45, rgb(255, 220, 160), 0.8)
		glow(p, rgb(255, 210, 150), 30, 8, 0.4)
		sparks(p, 60, rgb(255, 190, 90), 1.5)
	end
	function effects.lightning(e)
		local rig = rigs[e.on]
		until_(e.stop, every(0.07, function()
			local p = rig.at("LowerTorso").Position
			for _ = 1, 3 do
				local from = p + Vector3.new(random:NextNumber(-1, 1), random:NextNumber(-1, 2), 0)
				local angle = random:NextNumber(0, math.pi * 2)
				for _ = 1, 5 do
					local to = from + Vector3.new(math.cos(angle), math.sin(angle), 0) * random:NextNumber(0.8, 1.8)
					if to.Y > 0 then
						streak(from, to, 0.11, 0.09, Look.blue:Lerp(Look.white, 0.6))
					end
					from = to
					angle += random:NextNumber(-1, 1)
				end
			end
		end), function() end)
	end
	function effects.cut(e)
		local p = Vector3.new(e.x, e.y, 2)
		streak(p - Vector3.new(70, 0, 0), p + Vector3.new(70, 0, 0), 0.3, 1.5, Look.white)
		shake(0.5)
	end
	function effects.slashStorm(e)
		local rig = rigs[e.on]
		local gap = e.time / e.count
		live(e.time, every(gap, function(tick)
			local p = rig.at("UpperTorso").Position + Vector3.new(random:NextNumber(-2.4, 2.4), random:NextNumber(-2, 2.6), random:NextNumber(-1, 2))
			local angle = random:NextNumber(0, math.pi)
			local reach = Vector3.new(math.cos(angle), math.sin(angle), 0) * random:NextNumber(6, 13)
			streak(p - reach, p + reach, random:NextNumber(0.14, 0.34), 0.34, if tick % 3 == 0 then Look.blue else Look.white)
			if tick % 3 == 0 then
				sparks(p, 5, Look.blue, 1)
				sound("slashes", 0.6, random:NextNumber(0.9, 1.5))
			end
			shake(0.24)
		end), function() end)
	end
	function effects.finale(e)
		local p = rigs[e.on].at("UpperTorso").Position
		shake(e.shake)
		blast(p, Look.blue, 1.5)
		for i = 1, 16 do
			local angle = i / 16 * math.pi * 2 + random:NextNumber(-0.15, 0.15)
			local d = Vector3.new(math.cos(angle), math.sin(angle), 0)
			streak(p + d * 2, p + d * random:NextNumber(16, 34), random:NextNumber(0.2, 0.7), 0.6, if i % 2 == 0 then Look.white else Look.blue)
		end
		streak(Vector3.new(p.X, -1, -1.5), Vector3.new(p.X, 80, -1.5), 5, 0.9, Look.blue:Lerp(Look.white, 0.6))
		sound("heavy", 1.2, 0.8)
		sound("boom")
		lightEyes(false)
	end

	-- drifting embers give the air depth for the whole scene
	local air = solid(Vector3.new(80, 1, 26), CFrame.new(0, 0, -6), Look.white)
	air.Transparency = 1
	local embers = emitter(air, { texture = "spark", color = rgb(255, 200, 140), fade = rgb(255, 110, 60), size = { { 0, 0 }, { 0.2, 0.22, 0.1 }, { 1, 0 } }, life = { 3, 6 }, speed = { 1, 3 }, spread = 40, drag = 0, bright = 3, pull = 0.6 })
	embers.Rate = 22
	embers.Enabled = true
	embers.Shape = Enum.ParticleEmitterShape.Box

	local function reset()
		for _, item in lives do
			item.clean()
		end
		table.clear(lives)
		for name in hiddenUntil do
			rigs[name].setHidden(false)
		end
		table.clear(hiddenUntil)
		for _, x in { 32, 45 } do
			smash(x, false)
		end
		lightEyes(false)
		curtain.BackgroundTransparency, title.TextTransparency = 1, 1
		impactClock, speedUntil, shakeAmount, shakeFloorUntil, quietUntil, impactCount = 0, 0, 0, 0, 0, 0
		barSize, barGoal, musicGoal = 0.1, 0.1, 0.55
		music:Stop()
		moodFrom, moodTo, moodTime = Look.moods.dusk, Look.moods.dusk, 0
		paintMood(Look.moods.dusk)
		setSword("sheath")
		now = 0
	end

	return {
		fire = function(event: Event, story: number)
			now = story
			local effect = effects[event["do"]]
			if effect then
				effect(event)
			else
				warn(`[LastLight] no effect called {event["do"]}`)
			end
		end,
		restore = function(event: Event)
			local kind = event["do"]
			if kind == "mood" then
				moodFrom, moodTo, moodTime = Look.moods[event.name], Look.moods[event.name], 0
			elseif kind == "break" then
				smash(event.x, true)
			elseif kind == "bars" then
				barSize, barGoal = event.size, event.size
			elseif kind == "eyes" then
				lightEyes(true)
			elseif kind == "impact" then
				impactCount += 1
			end
		end,
		update = function(story: number, storyDelta: number, realDelta: number)
			now = story
			rate = if realDelta > 0 then math.clamp(storyDelta / realDelta, 0, 1) else rate
			for e in emitters do
				e.TimeScale = math.max(rate, 0.02)
			end
			local i = 1
			while i <= #lives do
				local item = lives[i]
				if story >= item.to then
					item.clean()
					table.remove(lives, i)
				else
					local age = story - item.from
					item.draw(age, age / (item.to - item.from))
					i += 1
				end
			end
			for name, moment in hiddenUntil do
				if story >= moment then
					rigs[name].setHidden(false)
					hiddenUntil[name] = nil
				end
			end

			-- the sword rides the hand or the hip
			local index = SceneRig.indexAt(swordKeys, story)
			setSword(if index > 0 then swordKeys[index][2] else "sheath")
			sword.hand:PivotTo(hero.at("RightHand") * CFrame.new(0, -0.12, 0))
			sword.sheath:PivotTo(hero.at("LowerTorso") * CFrame.new(-1.05, 0.15, 0.1) * CFrame.Angles(math.rad(-22), 0, 0))
			swordTrail.Enabled = story < trailUntil and index > 0 and swordKeys[index][2] == "hand"

			local middle = Vector3.new(SceneRig.curve(data.camera.x, story), SceneRig.curve(data.camera.y, story), 0)
			air.Position = Vector3.new(middle.X, math.max(0, middle.Y - 8), -6)

			-- mood
			local u = if moodTime > 0 then math.clamp((story - moodStart) / moodTime, 0, 1) else 1
			paintMood(if u >= 1 then moodTo else lerpMood(moodFrom, moodTo, u))
			if u >= 1 then
				moodFrom = moodTo
			end

			-- screen
			barSize += math.clamp(barGoal - barSize, -barSpeed * realDelta, barSpeed * realDelta)
			top.Size, bottom.Size = UDim2.fromScale(1, barSize), UDim2.fromScale(1, barSize)
			impactClock = math.max(0, impactClock - realDelta)
			local flash = impactClock > 0
			backing.Transparency = if flash then 0 else 1
			if flash then
				backing.CFrame = CFrame.new(middle.X, middle.Y, -9)
				backing.Color = if inverted then Color3.new(0.01, 0.01, 0.02) else Color3.new(0.92, 0.92, 0.95)
				backing.Material = Enum.Material.Neon
				drawLines(impactAt, if inverted then Look.white else Color3.new(), 0.95, math.floor(impactClock * 14))
			elseif story < speedUntil then
				drawLines(speedAt, Look.white, 0.4, math.floor(story * 14))
			else
				for _, line in lines do
					line.Visible = false
				end
			end
			for _, mark in silhouettes do
				mark.FillColor = if inverted then Look.white else Color3.new()
				mark.OutlineColor = if inverted then Look.white else Color3.new()
				mark.FillTransparency = if flash then 0 else 1
				mark.OutlineTransparency = if flash then 0 else 1
				mark.Enabled = flash
			end

			-- sound follows the clock loosely: silence ducks the music
			if not music.IsPlaying and story < data.length - 1 then
				music.TimePosition = math.min(story, 100)
				music:Play()
			end
			local goal = if story < quietUntil then 0.02 else musicGoal
			music.Volume += (goal - music.Volume) * math.min(1, realDelta * (if story < quietUntil then 14 else 3))
			shakeAmount = math.max(0, shakeAmount - realDelta * 2.1)
		end,
		shake = function(): (Vector3, number)
			local amount = math.max(shakeAmount ^ 1.5, if now < shakeFloorUntil then shakeFloor * 0.5 else 0)
			if amount <= 0 then
				return Vector3.zero, 0
			end
			local t = os.clock() * 22
			return Vector3.new(math.noise(t, 1), math.noise(t, 7), 0) * amount * 2.2, math.noise(t, 13) * amount * 5
		end,
		reset = reset,
	}
end

return table.freeze({ new = new })
