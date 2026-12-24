--!strict
-- Poses a real avatar straight from baked clip data at any moment of the scene. Parts are
-- anchored and placed by CFrame, so a scene can be scrubbed, slowed, or frozen exactly, and
-- its animations never have to be uploaded.

export type Row = { number } -- t, rx, ry, rz (degrees) [, px, py, pz]
export type ClipData = { length: number, loop: boolean, tracks: { [string]: { Row } } }
export type Key = { any } -- t, value [, ease]
export type ActorData = {
	clips: { { any } }, -- t, clip, fade, from, rate
	x: { Key },
	y: { Key }?,
	face: { Key },
	tilt: { Key }?,
	sword: { { any } }?,
}

type Track = { times: { number }, frames: { CFrame } }
type Clip = { length: number, loop: boolean, tracks: { [string]: Track } }
type Joint = { part: BasePart, parent: string, a: CFrame, b: CFrame }
type Attached = { part: BasePart, to: string, offset: CFrame }

export type Rig = {
	model: Model,
	parts: { [string]: BasePart },
	update: (t: number) -> (),
	at: (partName: string) -> CFrame,
	facing: () -> number,
	setHidden: (hidden: boolean) -> (),
}

local eases: { [string]: (number) -> number } = {
	linear = function(u: number): number
		return u
	end,
	["in"] = function(u: number): number
		return u ^ 3
	end,
	out = function(u: number): number
		return 1 - (1 - u) ^ 3
	end,
	inout = function(u: number): number
		return u * u * (3 - 2 * u)
	end,
	hold = function(u: number): number
		return if u < 1 then 0 else 1
	end,
	quad = function(u: number): number
		return u * u
	end,
	rise = function(u: number): number
		return 1 - (1 - u) ^ 2
	end,
}

-- Index of the last key at or before t (0 when t is before the first).
local function indexAt(keys: { any }, t: number): number
	local low, high = 0, #keys
	while low < high do
		local middle = (low + high + 1) // 2
		if keys[middle][1] <= t then
			low = middle
		else
			high = middle - 1
		end
	end
	return low
end

local function curve(keys: { Key }, t: number): number
	local i = indexAt(keys, t)
	if i == 0 then
		return keys[1][2]
	elseif i == #keys then
		return keys[i][2]
	end
	local a, b = keys[i], keys[i + 1]
	local u = (t - a[1]) / (b[1] - a[1])
	return a[2] + (b[2] - a[2]) * eases[b[3] or "inout"](u)
end

local prepared: { [ClipData]: Clip } = {}
local function prepare(data: ClipData): Clip
	local known = prepared[data]
	if known then
		return known
	end
	local tracks: { [string]: Track } = {}
	for name, rows in data.tracks do
		local track: Track = { times = {}, frames = {} }
		for i, row in rows do
			track.times[i] = row[1]
			track.frames[i] = CFrame.new(row[5] or 0, row[6] or 0, row[7] or 0) * CFrame.Angles(math.rad(row[2]), math.rad(row[3]), math.rad(row[4]))
		end
		tracks[name] = track
	end
	local clip: Clip = { length = data.length, loop = data.loop, tracks = tracks }
	prepared[data] = clip
	return clip
end

local function sample(track: Track, t: number): CFrame
	local times = track.times
	local low, high = 1, #times
	if t <= times[1] then
		return track.frames[1]
	elseif t >= times[high] then
		return track.frames[high]
	end
	while high - low > 1 do
		local middle = (low + high) // 2
		if times[middle] <= t then
			low = middle
		else
			high = middle
		end
	end
	return track.frames[low]:Lerp(track.frames[high], (t - times[low]) / (times[high] - times[low]))
end

local function poseAt(entries: { { any } }, clips: { [string]: ClipData }, t: number, last: number, out: { [string]: CFrame })
	local entry = entries[last]
	local clip = prepare(clips[entry[2]])
	local fade = entry[3] or 0.12
	local own = (entry[4] or 0) + (t - entry[1]) * (entry[5] or 1)
	own = if clip.loop then own % clip.length else math.clamp(own, 0, clip.length)
	local weight = if last == 1 or fade <= 0 then 1 else math.clamp((t - entry[1]) / fade, 0, 1)
	if weight < 1 then
		poseAt(entries, clips, t, last - 1, out) -- the one before keeps playing underneath
	end
	for name, track in clip.tracks do
		local pose = sample(track, own)
		out[name] = if weight < 1 then (out[name] or CFrame.identity):Lerp(pose, weight) else pose
	end
end

-- Finds the joints (Motor6D or AnimationConstraint) and everything carried by a body part.
local function read(model: Model): ({ [string]: Joint }, { Attached }, { [string]: BasePart })
	local parts: { [string]: BasePart } = {}
	for _, child in model:GetChildren() do
		if child:IsA("BasePart") then
			parts[child.Name] = child
		end
	end
	local joints: { [string]: Joint } = {}
	for name, part in parts do
		for _, item in part:GetChildren() do
			if item:IsA("Motor6D") and item.Part0 then
				joints[name] = { part = part, parent = item.Part0.Name, a = item.C0, b = item.C1:Inverse() }
			elseif item:IsA("AnimationConstraint") and item.Attachment0 and item.Attachment1 then
				local parent = item.Attachment0.Parent
				if parent then
					joints[name] = { part = part, parent = parent.Name, a = item.Attachment0.CFrame, b = item.Attachment1.CFrame:Inverse() }
				end
			end
		end
	end
	local attached: { Attached } = {}
	for _, item in model:GetDescendants() do
		if item:IsA("BasePart") and item.Parent ~= model then
			local to = item:GetAttribute("CarriedBy")
			local offset = item:GetAttribute("CarriedAt")
			if typeof(to) == "string" and typeof(offset) == "CFrame" then
				attached[#attached + 1] = { part = item, to = to, offset = offset }
			else
				-- Accessories line up by an attachment of the same name; their weld may not exist yet.
				local own = item:FindFirstChildOfClass("Attachment")
				for name, part in parts do
					local match = if own then part:FindFirstChild(own.Name) else nil
					if own and match and match:IsA("Attachment") then
						attached[#attached + 1] = { part = item, to = name, offset = match.CFrame * own.CFrame:Inverse() }
						break
					end
				end
			end
		end
	end
	return joints, attached, parts
end

local function new(model: Model, data: ActorData, clips: { [string]: ClipData }): Rig
	local joints, attached, parts = read(model)
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.EvaluateStateMachine = false
		humanoid.RequiresNeck = false
		humanoid.BreakJointsOnDeath = false
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	end
	local height = (if humanoid then humanoid.HipHeight else 2) + parts.HumanoidRootPart.Size.Y / 2
	local scale = height / 3 -- clips are authored for a hip-to-floor height of 3

	-- Parents before children, so one pass places the whole body.
	local order: { string } = {}
	local done: { [string]: boolean } = { HumanoidRootPart = true }
	local progress = true
	while progress do
		progress = false
		for name, joint in joints do
			if not done[name] and done[joint.parent] then
				done[name] = true
				order[#order + 1] = name
				progress = true
			end
		end
	end

	local moving: { BasePart } = {}
	for _, item in model:GetDescendants() do
		if item:IsA("BasePart") then
			item.Anchored = true
			item.CanCollide = false
			item.CanQuery = false
			item.CanTouch = false
			moving[#moving + 1] = item
		end
	end
	local where: { [BasePart]: CFrame } = {}
	local frames: { [string]: CFrame } = {}
	local face = 1
	local shown: { [Instance]: number } = {}

	local function update(t: number)
		local pose: { [string]: CFrame } = {}
		poseAt(data.clips, clips, t, math.max(1, indexAt(data.clips, t)), pose)
		face = curve(data.face, t)
		local pivot = Vector3.new(0, 2.6, 0)
		local place = Vector3.new(curve(data.x, t), if data.y then curve(data.y, t) else 0, 0)
		local tilt = if data.tilt then curve(data.tilt, t) else 0
		local root = CFrame.new(place + pivot) * CFrame.Angles(0, 0, math.rad(tilt)) * CFrame.new(-pivot) * CFrame.Angles(0, math.rad(-90 * face), 0) * CFrame.new(0, height, 0)
		frames.HumanoidRootPart = root
		where[parts.HumanoidRootPart] = root
		for _, name in order do
			local joint = joints[name]
			local turn = pose[name] or CFrame.identity
			local frame = frames[joint.parent] * joint.a * (turn.Rotation + turn.Position * scale) * joint.b
			frames[name] = frame
			where[joint.part] = frame
		end
		for _, item in attached do
			where[item.part] = (frames[item.to] or root) * item.offset
		end
		local targets = table.create(#moving, root)
		for i, part in moving do
			targets[i] = where[part] or root
		end
		workspace:BulkMoveTo(moving, targets, Enum.BulkMoveMode.FireCFrameChanged)
	end

	return {
		model = model,
		parts = parts,
		update = update,
		at = function(partName: string): CFrame
			return frames[partName] or frames.HumanoidRootPart
		end,
		facing = function(): number
			return if face >= 0 then 1 else -1
		end,
		setHidden = function(hidden: boolean)
			for _, item in model:GetDescendants() do
				if item:IsA("BasePart") or item:IsA("Decal") then
					if hidden and shown[item] == nil then
						shown[item] = item.Transparency
						item.Transparency = 1
					elseif not hidden and shown[item] then
						item.Transparency = shown[item]
						shown[item] = nil
					end
				end
			end
		end,
	}
end

return table.freeze({ new = new, curve = curve, indexAt = indexAt })
