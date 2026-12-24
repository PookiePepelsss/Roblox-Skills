--!strict
-- Plays an effect template on the client from a timed list of steps, with pooling, cleanup,
-- quality scaling, distance culling, and distance falloff for shake and flash. Templates are
-- Models of anchored, non-colliding parts holding emitters (Enabled = false), beams, lights.
-- Templates usually come from VfxBuilder.build(data); play them with specOf(template, data).

local TweenService = game:GetService("TweenService")

local CameraShake = require(script.Parent.CameraShake)
local ScreenFlash = require(script.Parent.ScreenFlash)

export type Step = {
	at: number, -- seconds after play
	action: "emit" | "enable" | "disable" | "tween" | "turn" | "shake" | "flash" | "sound",
	-- "Impact/Sparks" is one path; a plain name matches every descendant with that name.
	target: string?,
	count: number?, -- emit: particles per emitter before quality scaling
	goal: { [string]: any }?, -- tween: tweenable properties only (Size, Transparency, Brightness, Width0...)
	degrees: { number }?, -- turn: rotates a part by { x, y, z } over `time`
	time: number?, -- tween, turn, or flash duration
	style: Enum.EasingStyle?,
	direction: Enum.EasingDirection?,
	strength: number?, -- shake trauma or flash strength
	color: Color3?, -- flash tint
}

export type Spec = {
	template: Model,
	duration: number, -- until the last particle has faded: last step + longest lifetime
	steps: { Step },
	maxDistance: number?, -- skip entirely beyond this many studs from the camera (default 300)
	impactRadius: number?, -- shake and flash fade to nothing at this distance (default 90)
}

export type Options = {
	follow: BasePart?, -- weld to this part (auras, charge-ups)
	scale: number?, -- resize the whole effect
	startAt: number?, -- skip ahead for a cast that began this many seconds ago
}

export type Handle = {
	stop: () -> (), -- stop emitting now and let live particles fade
	cancel: () -> (), -- remove immediately
}

type Live = {
	model: Model,
	spec: Spec,
	tweens: { Tween },
	pending: { thread },
	originals: { [Instance]: { [string]: any } },
	welds: { WeldConstraint },
	scale: number,
	quality: number,
	impact: number, -- 0-1 distance falloff for screen effects
	done: boolean,
}

local pools: { [Model]: { Model } } = {}
local container: Folder? = nil

local function effectFolder(): Folder
	local existing = container
	if existing and existing.Parent then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = "VfxLive"
	folder.Parent = workspace
	container = folder
	return folder
end

-- 1.0 at high or automatic quality, down to 0.4 at the lowest manual setting.
local function qualityFactor(): number
	local ok, level = pcall(function(): any
		return UserSettings():GetService("UserGameSettings").SavedQualityLevel
	end)
	if not ok or level == Enum.SavedQualitySetting.Automatic then
		return 1
	end
	local number = tonumber(string.match(level.Name, "%d+")) or 10
	return 0.4 + 0.6 * (number - 1) / 9
end

local function targetsOf(model: Model, target: string?): { Instance }
	if not target then
		return { model }
	end
	if string.find(target, "/", 1, true) then
		local current: Instance? = model
		for name in string.gmatch(target, "[^/]+") do
			current = if current then current:FindFirstChild(name) else nil
		end
		return if current then { current } else {}
	end
	local found: { Instance } = {}
	for _, item in model:GetDescendants() do
		if item.Name == target then
			found[#found + 1] = item
		end
	end
	return found
end

-- Beams keep the template's Enabled state: author them closed (Width 0) and tween them open.
local function quiet(model: Model, clear: boolean)
	for _, item in model:GetDescendants() do
		if item:IsA("ParticleEmitter") then
			item.Enabled = false
			if clear then
				item:Clear()
			end
		elseif item:IsA("Trail") then
			item.Enabled = false
		end
	end
end

local function acquire(template: Model): Model
	local pool = pools[template]
	if pool and #pool > 0 then
		local model = pool[#pool]
		pool[#pool] = nil
		return model
	end
	local model = template:Clone()
	quiet(model, true)
	return model
end

local function release(live: Live)
	if live.done then
		return
	end
	live.done = true
	for _, waiting in live.pending do
		if waiting ~= coroutine.running() and coroutine.status(waiting) ~= "dead" then
			task.cancel(waiting)
		end
	end
	for _, tween in live.tweens do
		tween:Cancel()
	end
	for _, weld in live.welds do
		weld:Destroy()
	end
	for instance, properties in live.originals do
		for property, value in properties do
			(instance :: any)[property] = value
		end
	end
	local model = live.model
	quiet(model, true)
	model.Parent = nil
	if live.scale ~= 1 then
		model:ScaleTo(live.spec.template:GetScale())
	end
	local pool = pools[live.spec.template]
	if not pool then
		pool = {}
		pools[live.spec.template] = pool
	end
	if #pool < 8 then
		pool[#pool + 1] = model
	else
		model:Destroy()
	end
end

local function remember(live: Live, target: Instance, property: string)
	local saved = live.originals[target]
	if not saved then
		saved = {}
		live.originals[target] = saved
	end
	if saved[property] == nil then
		saved[property] = (target :: any)[property]
	end
end

-- `late` is how long ago this step should have run (only for casts joined midway).
local function tweenTo(live: Live, target: Instance, step: Step, goal: { [string]: any }, late: number)
	local duration = math.max(0, (step.time or 0.3) - late)
	if duration == 0 then
		for property, value in goal do
			(target :: any)[property] = value
		end
		return
	end
	local info = TweenInfo.new(duration, step.style or Enum.EasingStyle.Quad, step.direction or Enum.EasingDirection.Out)
	local tween = TweenService:Create(target, info, goal)
	live.tweens[#live.tweens + 1] = tween
	tween:Play()
end

-- Widths, ranges, and sizes in goals are written for scale 1.
local function scaledGoal(goal: { [string]: any }, scale: number): { [string]: any }
	if scale == 1 then
		return goal
	end
	local result = table.clone(goal)
	for _, property in { "Width0", "Width1", "Range", "Size" } do
		if result[property] ~= nil then
			result[property] *= scale
		end
	end
	return result
end

local function runStep(live: Live, step: Step, late: number)
	if live.done then
		return
	end
	if step.action == "shake" then
		if late < 0.2 and live.impact > 0 then
			CameraShake.add((step.strength or 0.3) * live.impact)
		end
		return
	elseif step.action == "flash" then
		if late < 0.1 and live.impact > 0.2 then
			ScreenFlash.pulse(step.color or Color3.new(1, 1, 1), (step.strength or 0.3) * live.impact, step.time or 0.25)
		end
		return
	end
	local targets = targetsOf(live.model, step.target)
	if #targets == 0 then
		warn(`[VfxTimeline] {live.spec.template.Name} has no target {step.target}`)
	end
	for _, target in targets do
		if step.action == "emit" and target:IsA("ParticleEmitter") then
			if late < target.Lifetime.Max * 0.5 then
				target:Emit(math.max(1, math.round((step.count or 10) * live.quality)))
			end
		elseif step.action == "enable" or step.action == "disable" then
			if target:IsA("ParticleEmitter") or target:IsA("Beam") or target:IsA("Trail") or target:IsA("Light") then
				(target :: any).Enabled = step.action == "enable"
			end
		elseif step.action == "sound" then
			if late < 0.15 and (target:IsA("AudioPlayer") or target:IsA("Sound")) then
				(target :: any):Play()
			end
		elseif step.action == "turn" and target:IsA("BasePart") and step.degrees then
			local degrees = step.degrees
			remember(live, target, "CFrame")
			local goal = target.CFrame * CFrame.Angles(math.rad(degrees[1]), math.rad(degrees[2]), math.rad(degrees[3]))
			tweenTo(live, target, step, { CFrame = goal }, late)
		elseif step.action == "tween" and step.goal then
			-- A plain name can match a part and the beam inside it; use the one with the property.
			local property = next(step.goal) :: string
			local hasProperty = pcall(function(): any
				return (target :: any)[property]
			end)
			if hasProperty then
				for name in step.goal do
					remember(live, target, name)
				end
				tweenTo(live, target, step, scaledGoal(step.goal, live.scale), late)
			end
		end
	end
end

local function weldTo(live: Live, follow: BasePart)
	for _, item in live.model:GetDescendants() do
		if item:IsA("BasePart") then
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = item
			weld.Part1 = follow
			weld.Parent = item
			live.welds[#live.welds + 1] = weld
			remember(live, item, "Anchored")
			remember(live, item, "Massless")
			item.Massless = true
			item.Anchored = false
		end
	end
end

local VfxTimeline = {}

-- Plays `spec` at `origin`. Returns nil when it is too far away or already over.
function VfxTimeline.play(spec: Spec, origin: CFrame, options: Options?): Handle?
	local settings: Options = options or {}
	local startAt = settings.startAt or 0
	local camera = workspace.CurrentCamera
	local distance = if camera then (camera.CFrame.Position - origin.Position).Magnitude else 0
	if distance > (spec.maxDistance or 300) or startAt >= spec.duration then
		return nil
	end
	local model = acquire(spec.template)
	local scale = settings.scale or 1
	if scale ~= 1 then
		model:ScaleTo(spec.template:GetScale() * scale)
	end
	model:PivotTo(origin)
	local live: Live = {
		model = model,
		spec = spec,
		tweens = {},
		pending = {},
		originals = {},
		welds = {},
		scale = scale,
		quality = qualityFactor(),
		impact = math.clamp(1 - distance / (spec.impactRadius or 90), 0, 1),
		done = false,
	}
	if settings.follow then
		weldTo(live, settings.follow)
	end
	model.Parent = effectFolder()
	for _, step in spec.steps do
		local delay = step.at - startAt
		if delay <= 0 then
			runStep(live, step, -delay)
		else
			live.pending[#live.pending + 1] = task.delay(delay, runStep, live, step, 0)
		end
	end
	live.pending[#live.pending + 1] = task.delay(spec.duration - startAt, release, live)

	return {
		stop = function()
			if not live.done then
				quiet(live.model, false)
				local longest = 0
				for _, item in live.model:GetDescendants() do
					if item:IsA("ParticleEmitter") then
						longest = math.max(longest, item.Lifetime.Max)
					end
				end
				task.delay(longest, release, live)
			end
		end,
		cancel = function()
			release(live)
		end,
	}
end

-- A Spec for a template built by VfxBuilder from the same data.
function VfxTimeline.specOf(template: Model, data: { duration: number, steps: { any } }): Spec
	return { template = template, duration = data.duration, steps = data.steps }
end

return table.freeze(VfxTimeline)
