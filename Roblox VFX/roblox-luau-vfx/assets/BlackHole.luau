--!strict
-- Example: black hole ultimate, client only and purely cosmetic (the server decides damage).
-- Put CameraShake, ProceduralTextures, BlackHoleTemplate, and this module in one folder.
--   0.0 gather    a glint; dust and sparks spiral in; the world darkens
--   1.1 open      the horizon tears open with a shockwave
--   1.6 feed      the disk spins, debris spirals in and stretches
--   6.0 collapse  everything speeds up and shrinks to a point
--   6.8 hold      near-darkness
--   7.0 burst     flash, rays, jets, shockwaves, fire
--   7.6 settle    embers and smoke fade; the screen returns to normal

local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local BlackHoleTemplate = require(script.Parent.BlackHoleTemplate)
local CameraShake = require(script.Parent.CameraShake)
local ProceduralTextures = require(script.Parent.ProceduralTextures)

local template: any = BlackHoleTemplate.build()
local beats = table.freeze({ open = 1.1, collapse = 6, hold = 6.8, burst = 7, finish = 10.4 })

type Rock = { part: BasePart, trail: Trail, angle: number, start: number, period: number, lift: number, size: Vector3 }

local ready = false
local playing = false

local function easeOutBack(t: number): number
	local k = t - 1
	return 1 + 2.7 * k * k * k + 1.7 * k * k
end

-- Size of the hole over time: pops open with overshoot, breathes, then collapses.
local function holeScale(t: number): number
	if t < beats.open or t >= beats.hold then
		return 0
	elseif t < beats.open + 0.55 then
		return math.max(0.02, easeOutBack((t - beats.open) / 0.55))
	elseif t < beats.collapse then
		return 1 + 0.015 * math.sin(t * 5)
	end
	return math.max(0.02, 1 - ((t - beats.collapse) / (beats.hold - beats.collapse)) ^ 3)
end

local function setEmitting(parent: Instance, enabled: boolean)
	for _, item in parent:GetDescendants() do
		if item:IsA("ParticleEmitter") then
			item.Enabled = enabled
		end
	end
end

local function tween(target: Instance, duration: number, goal: { [string]: any }, style: Enum.EasingStyle?, direction: Enum.EasingDirection?)
	TweenService:Create(
		target,
		TweenInfo.new(duration, style or Enum.EasingStyle.Quint, direction or Enum.EasingDirection.Out),
		goal
	):Play()
end

-- Disk plane that shows this viewer about 21 degrees of its face, whatever height they watch
-- from. An edge-on disk reads as a line, so each client leans it for its own camera.
local function diskPlane(origin: Vector3, eye: Vector3): CFrame
	local toEye = eye - origin
	local flat = Vector3.new(toEye.X, 0, toEye.Z)
	if flat.Magnitude < 1 then
		return CFrame.new(origin)
	end
	local elevation = math.atan2(toEye.Y, flat.Magnitude)
	local lean = math.clamp(math.rad(21) - elevation, math.rad(-20), math.rad(60))
	return CFrame.lookAt(origin, origin - flat) * CFrame.Angles(lean, 0, math.rad(12))
end

local BlackHole = {}

-- Paints the textures (about 6 s spread over frames). Call once while the player loads in.
function BlackHole.preload(): boolean
	if not ready then
		ready = ProceduralTextures.apply(template)
	end
	return ready
end

-- Plays at `origin` (center of the hole; about 30 studs above ground works well).
-- Yields until finished. Returns false if one is already playing on this client.
function BlackHole.play(origin: Vector3, groundY: number): boolean
	if playing then
		return false
	end
	playing = true
	BlackHole.preload()

	local model: any = template:Clone()
	local hole: any = model.Hole
	local root: any = model.Root
	local burst: any = root.Burst
	local light = root.Light :: PointLight
	local camera = workspace.CurrentCamera :: Camera
	local tilt = diskPlane(origin, camera.CFrame.Position)
	root.CFrame = CFrame.new(origin)
	model.Infall.CFrame = tilt
	model.Ground.CFrame = CFrame.new(origin.X, groundY + 0.5, origin.Z)
	model.Shockwave.CFrame = tilt

	local rocks: { Rock } = {}
	for index, item in model.Debris:GetChildren() do
		rocks[index] = {
			part = item,
			trail = item.Trail,
			angle = index * 2.4,
			start = beats.open + 0.3 + index * 0.27,
			period = 1.7 + 0.12 * (index % 5),
			lift = (index % 4) - 1.5,
			size = item.Size,
		}
		item.CFrame = CFrame.new(origin - Vector3.yAxis * 500)
	end

	-- The world dims so the glow reads in daylight.
	local grade = Instance.new("ColorCorrectionEffect")
	grade.Name = "BlackHoleGrade"
	grade.Parent = Lighting
	local bloom = Instance.new("BloomEffect")
	bloom.Name = "BlackHoleBloom"
	bloom.Intensity = 0
	bloom.Size = 40
	bloom.Threshold = 1.1
	bloom.Parent = Lighting
	local exposure = Lighting.ExposureCompensation
	tween(Lighting, 1.1, { ExposureCompensation = exposure - 1.7 }, Enum.EasingStyle.Sine)
	tween(grade, 1.1, { Contrast = 0.12, TintColor = Color3.fromRGB(225, 215, 255) }, Enum.EasingStyle.Sine)
	tween(bloom, 1.1, { Intensity = 0.55 })

	hole.Parent = nil -- hidden until it opens
	model.Parent = workspace
	burst.Glint:Emit(1)
	setEmitting(model.Infall, true)
	setEmitting(model.Ground, true)

	local started = os.clock()
	local spin = 0
	local stage = 0
	local fieldOfView = camera.FieldOfView

	-- A flat ring of light racing outward.
	local function shockwave(plane: CFrame, width: number, duration: number)
		local ring: any = model.Shockwave:Clone()
		ring.CFrame = plane
		ring.Size = Vector3.new(6, 0.05, 6)
		ring.Parent = model
		tween(ring, duration, { Size = Vector3.new(width, 0.05, width) })
		for _, sheet in ring:GetChildren() do
			sheet.Image.ImageTransparency = 0
			tween(sheet.Image, duration, { ImageTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		end
	end

	-- Shows a hidden sheet, resizes it, and fades it out.
	local function flashSheet(sheet: any, size: Vector3, duration: number)
		local image = sheet:FindFirstChildWhichIsA("ImageLabel", true)
		image.ImageTransparency = 0
		tween(sheet, duration, { Size = size })
		tween(image, duration, { ImageTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	end

	local function open()
		hole.Parent = model
		shockwave(tilt, 130, 0.9)
		CameraShake.add(0.6)
		tween(light, 0.1, { Brightness = 1.6 })
		tween(camera, 0.12, { FieldOfView = fieldOfView + 9 })
		task.delay(0.12, function()
			tween(camera, 0.8, { FieldOfView = fieldOfView })
		end)
	end

	local function collapse()
		setEmitting(model.Infall, false)
		setEmitting(model.Ground, false)
		tween(camera, 0.8, { FieldOfView = fieldOfView - 14 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		tween(Lighting, 0.8, { ExposureCompensation = exposure - 3 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	end

	local function hold()
		hole.Parent = nil
		light.Brightness = 0
	end

	local function explode()
		-- One bright peak that only fades: no strobing.
		Lighting.ExposureCompensation = exposure - 1.3
		tween(Lighting, 2.6, { ExposureCompensation = exposure }, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
		bloom.Intensity = 0.9
		tween(bloom, 1.6, { Intensity = 0 })
		grade.Brightness = 0.12
		tween(grade, 0.7, { Brightness = 0 })
		tween(grade, 2.6, { TintColor = Color3.new(1, 1, 1) }, Enum.EasingStyle.Sine)
		light.Brightness = 5
		tween(light, 1.4, { Brightness = 0 })
		CameraShake.add(1)
		tween(camera, 0.1, { FieldOfView = fieldOfView + 16 })
		task.delay(0.1, function()
			tween(camera, 1.2, { FieldOfView = fieldOfView })
		end)

		flashSheet(model.Rays, Vector3.new(150, 150, 0.05), 0.9)
		flashSheet(model.Jet, Vector3.new(12, 260, 0.05), 0.8)
		-- Re-aimed for where the camera is now, and small enough to stay above the ground.
		shockwave(diskPlane(origin, camera.CFrame.Position), 100, 0.8)
		shockwave(CFrame.lookAt(origin, camera.CFrame.Position) * CFrame.Angles(math.rad(90), 0, 0), 58, 0.5)
		burst.Streaks:Emit(70)
		burst.Fire:Emit(34)
		burst.Embers:Emit(90)
		task.delay(0.12, function()
			burst.Smoke:Emit(18)
		end)
	end

	local stages = {
		{ at = beats.open, run = open },
		{ at = beats.collapse, run = collapse },
		{ at = beats.hold, run = hold },
		{ at = beats.burst, run = explode },
	}

	local function updateRock(rock: Rock, t: number)
		local progress = (t - rock.start) / rock.period
		local lap = math.floor(progress)
		if progress < 0 or t >= beats.hold or rock.start + lap * rock.period >= beats.collapse then
			rock.trail.Enabled = false
			rock.part.Transparency = 1
			return
		end
		-- The orbit tightens and speeds up; the rock heats and stretches toward the hole.
		local p = progress - lap
		local radius = 7 + 42 * (1 - p ^ 1.7)
		local angle = rock.angle + lap * 1.9 + 7 * p ^ 1.8 -- same way round as the disk
		local offset = Vector3.new(math.cos(angle) * radius, rock.lift * (1 - p) * 2.5, math.sin(angle) * radius)
		local stretch = 1 + 1.6 * math.clamp((p - 0.6) / 0.4, 0, 1)
		rock.part.Size = Vector3.new(rock.size.X / stretch, rock.size.Y / stretch, rock.size.Z * stretch)
		rock.part.CFrame = CFrame.lookAt(tilt * offset, origin) * CFrame.Angles(0, 0, t * 4)
		rock.part.Transparency = math.max(1 - p * 6, 0)
		rock.part.Color = Color3.fromRGB(70, 45, 60):Lerp(Color3.fromRGB(255, 190, 110), p * p)
		rock.trail.Enabled = p > 0.12 and p < 0.96
	end

	local connection = RunService.PreRender:Connect(function(deltaTime: number)
		local t = os.clock() - started
		while stage < #stages and t >= stages[stage + 1].at do
			stage += 1
			stages[stage].run()
		end

		local rush = math.clamp((t - beats.collapse) / (beats.hold - beats.collapse), 0, 1)
		spin += deltaTime * (1 + 7 * rush * rush)
		model.Infall.CFrame = tilt * CFrame.Angles(0, -spin * 2.2, 0)
		local facing = CFrame.lookAt(origin, camera.CFrame.Position)
		model.Rays.CFrame = facing * CFrame.Angles(0, 0, t * 0.15)
		-- The jet stands on the disk's axis and turns around it to face the camera.
		local axis = tilt.UpVector
		local across = axis:Cross(camera.CFrame.Position - origin)
		if across.Magnitude > 0.01 then
			model.Jet.CFrame = CFrame.fromMatrix(origin, -across.Unit, axis)
		end

		local scale = holeScale(t)
		if scale > 0 then
			hole:ScaleTo(scale * 1.5)
			hole.Horizon.CFrame = CFrame.new(origin)
			-- Inner gas orbits faster. Small offsets stop the sheets from flickering.
			hole.DiskInner.CFrame = tilt * CFrame.Angles(0, -spin * 1.9, 0)
			hole.DiskMiddle.CFrame = tilt * CFrame.new(0, -0.08, 0) * CFrame.Angles(0, -spin * 1.05, 0)
			hole.DiskOuter.CFrame = tilt * CFrame.new(0, -0.16, 0) * CFrame.Angles(0, -spin * 0.6, 0)
			hole.Lens.CFrame = facing
			CameraShake.add(deltaTime * (1.6 + 1.6 * rush) * (0.22 + 0.4 * rush))
		end
		for _, rock in rocks do
			updateRock(rock, t)
		end
	end)

	task.wait(beats.finish)
	connection:Disconnect()
	Lighting.ExposureCompensation = exposure
	camera.FieldOfView = fieldOfView
	grade:Destroy()
	bloom:Destroy()
	hole:Destroy()
	model:Destroy()
	playing = false
	return true
end

return table.freeze(BlackHole)
