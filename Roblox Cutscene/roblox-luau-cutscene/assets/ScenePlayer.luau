--!strict
-- Runs a scene from one clock (client). Real time goes through the scene's time map, so hit
-- stops and slow motion hold bodies, camera, and effects together. Seek, pause, and replay work
-- because everything except particles is a function of story time.

local RunService = game:GetService("RunService")

local SceneRig = require(script.Parent.SceneRig)

export type Event = { [string]: any } -- t, do, and whatever that effect needs
export type SceneData = {
	length: number,
	map: { { number } }, -- real, story
	actors: { [string]: SceneRig.ActorData },
	camera: { [string]: { SceneRig.Key } }, -- x, y, width, roll
	events: { Event },
}

-- The effects side of a scene.
export type Stage = {
	fire: (event: Event, story: number) -> (),
	restore: (event: Event) -> (), -- jumping past an event that leaves something behind
	update: (story: number, storyDelta: number, realDelta: number) -> (),
	shake: () -> (Vector3, number), -- studs and degrees, this frame
	reset: () -> (),
}

export type Player = {
	play: (from: number?, pauseAt: number?) -> (),
	stop: () -> (),
	finished: () -> boolean,
}

local function new(data: SceneData, rigs: { [string]: SceneRig.Rig }, stage: Stage, onFinished: () -> ()): Player
	const cameraFov = 20 -- long lens: flat, like a 2D fighter
	local real, story, nextEvent = 0, 0, 1
	local pause = math.huge
	local running, ended = false, true

	local function storyAt(seconds: number): number
		local i = SceneRig.indexAt(data.map, seconds)
		if i >= #data.map then
			return data.length
		end
		local a, b = data.map[math.max(1, i)], data.map[math.max(1, i) + 1]
		return a[2] + (b[2] - a[2]) * (seconds - a[1]) / math.max(b[1] - a[1], 1e-6)
	end

	local function realAt(moment: number): number
		for i = 2, #data.map do
			local a, b = data.map[i - 1], data.map[i]
			if b[2] >= moment and b[2] > a[2] then
				return a[1] + (moment - a[2]) * (b[1] - a[1]) / (b[2] - a[2])
			end
		end
		return data.map[#data.map][1]
	end

	local function frameCamera(t: number)
		local camera = workspace.CurrentCamera
		if not camera then
			return
		end
		local view = camera.ViewportSize
		local tall = math.tan(math.rad(cameraFov / 2))
		-- `width` is half the visible width in studs; narrow screens step back to keep it.
		local distance = SceneRig.curve(data.camera.width, t) / (tall * math.max(view.X / math.max(view.Y, 1), 0.8))
		local offset, degrees = stage.shake()
		local x, y = SceneRig.curve(data.camera.x, t), SceneRig.curve(data.camera.y, t)
		local look = Vector3.new(x, y, 0) + offset
		camera.CameraType = Enum.CameraType.Scriptable
		camera.FieldOfView = cameraFov
		camera.CFrame = CFrame.lookAt(look + Vector3.new(0, distance * 0.045, distance), look) * CFrame.Angles(0, 0, math.rad(SceneRig.curve(data.camera.roll, t) + degrees))
	end

	local function step(delta: number)
		if not running then
			return
		end
		local before = story
		if story < pause then
			real += math.min(delta, 0.1)
			story = math.min(storyAt(real), pause)
		end
		for _, rig in rigs do
			rig.update(story)
		end
		while nextEvent <= #data.events and data.events[nextEvent].t <= story do
			local event = data.events[nextEvent]
			nextEvent += 1
			stage.fire(event, story)
		end
		stage.update(story, story - before, delta)
		frameCamera(story)
		if story >= data.length and not ended then
			ended = true
			running = false
			RunService:UnbindFromRenderStep("ScenePlayer")
			onFinished()
		end
	end

	local function stop()
		running = false
		ended = true
		RunService:UnbindFromRenderStep("ScenePlayer")
		stage.reset()
	end

	return {
		play = function(from: number?, pauseAt: number?)
			stop()
			local start = from or 0
			real, story, nextEvent = realAt(start), start, 1
			pause = pauseAt or math.huge
			while nextEvent <= #data.events and data.events[nextEvent].t < start do
				stage.restore(data.events[nextEvent])
				nextEvent += 1
			end
			running, ended = true, false
			RunService:BindToRenderStep("ScenePlayer", Enum.RenderPriority.Camera.Value + 10, step)
		end,
		stop = stop,
		finished = function(): boolean
			return ended
		end,
	}
end

return table.freeze({ new = new })
