--!strict
-- Builds a KeyframeSequence from a pose table for an R15 or R6 rig, so hand-keyed motion can be
-- written, retimed, and previewed from code. Pose CFrames are joint offsets from the rest
-- pose, not world positions, and are always written in body axes: X right, Y up, Z back.
-- R6 joints have rotated frames; the builder converts, so one set of axes works for both rigs.

export type Key = {
	time: number, -- seconds from the start
	poses: { [string]: CFrame }, -- part name -> joint offset, e.g. RightUpperArm = CFrame.Angles(...)
	easing: Enum.PoseEasingStyle?, -- how poses in this key ease toward the next key (default CubicV2)
	direction: Enum.PoseEasingDirection?, -- default InOut
	marker: string?, -- KeyframeMarker name for gameplay or effect timing (hit, footstep)
}

export type Rig = "R15" | "R6"

export type Clip = {
	name: string,
	loop: boolean,
	priority: Enum.AnimationPriority,
	rig: Rig?, -- default "R15"
	keys: { Key },
}

-- One joint's motion: rows of { time, rx, ry, rz } or { time, rx, ry, rz, px, py, pz },
-- radians and studs. scripts/animtool.py bakes these from clip JSON.
export type TrackClip = {
	name: string,
	length: number,
	loop: boolean,
	priority: Enum.AnimationPriority,
	rig: Rig,
	authoredSpeed: number?, -- studs per second a locomotion clip was animated for
	markers: { { time: number, name: string } },
	tracks: { [string]: { { number } } },
}

-- Part hierarchy per rig: each part's Pose is nested under its parent's Pose.
local r15ParentOf: { [string]: string } = {
	LowerTorso = "HumanoidRootPart",
	UpperTorso = "LowerTorso",
	Head = "UpperTorso",
	LeftUpperArm = "UpperTorso",
	LeftLowerArm = "LeftUpperArm",
	LeftHand = "LeftLowerArm",
	RightUpperArm = "UpperTorso",
	RightLowerArm = "RightUpperArm",
	RightHand = "RightLowerArm",
	LeftUpperLeg = "LowerTorso",
	LeftLowerLeg = "LeftUpperLeg",
	LeftFoot = "LeftLowerLeg",
	RightUpperLeg = "LowerTorso",
	RightLowerLeg = "RightUpperLeg",
	RightFoot = "RightLowerLeg",
}

local r6ParentOf: { [string]: string } = {
	Torso = "HumanoidRootPart",
	Head = "Torso",
	["Left Arm"] = "Torso",
	["Right Arm"] = "Torso",
	["Left Leg"] = "Torso",
	["Right Leg"] = "Torso",
}

-- Rotation of each default R6 joint frame (the rotation shared by the Motor6D's C0 and C1).
local r6JointFrame: { [string]: CFrame } = {
	Torso = CFrame.new(0, 0, 0, -1, 0, 0, 0, 0, 1, 0, 1, 0),
	Head = CFrame.new(0, 0, 0, -1, 0, 0, 0, 0, 1, 0, 1, 0),
	["Right Arm"] = CFrame.new(0, 0, 0, 0, 0, 1, 0, 1, 0, -1, 0, 0),
	["Right Leg"] = CFrame.new(0, 0, 0, 0, 0, 1, 0, 1, 0, -1, 0, 0),
	["Left Arm"] = CFrame.new(0, 0, 0, 0, 0, -1, 0, 1, 0, 1, 0, 0),
	["Left Leg"] = CFrame.new(0, 0, 0, 0, 0, -1, 0, 1, 0, 1, 0, 0),
}

-- Body-axis offset -> the value a Pose stores. R15 joint frames match the body already.
local function toJointSpace(rig: Rig?, partName: string, offset: CFrame): CFrame
	local frame = if rig == "R6" then r6JointFrame[partName] else nil
	return if frame then frame:Inverse() * offset * frame else offset
end

local function hierarchy(rig: Rig?): { [string]: string }
	return if rig == "R6" then r6ParentOf else r15ParentOf
end

-- Returns the Pose for `partName`, creating it and any missing ancestors under `keyframe`.
-- Ancestors that are not keyed get Weight 0 so they only hold the hierarchy.
local function poseFor(keyframe: Keyframe, cache: { [string]: Pose }, parentOf: { [string]: string }, partName: string): Pose
	local existing = cache[partName]
	if existing then
		return existing
	end
	local pose = Instance.new("Pose")
	pose.Name = partName
	pose.Weight = 0
	local parentName = parentOf[partName]
	if parentName then
		pose.Parent = poseFor(keyframe, cache, parentOf, parentName)
	else
		assert(partName == "HumanoidRootPart", `KeyframeBuilder: unknown part {partName}`)
		pose.Parent = keyframe
	end
	cache[partName] = pose
	return pose
end

local function validate(clip: Clip)
	local parentOf = hierarchy(clip.rig)
	assert(#clip.keys >= 2, "KeyframeBuilder: a clip needs at least two keys")
	local previous = -1
	for _, key in clip.keys do
		assert(key.time > previous, "KeyframeBuilder: key times must increase")
		previous = key.time
		for partName in key.poses do
			assert(partName ~= "HumanoidRootPart", "KeyframeBuilder: do not key the root; keep clips in place")
			assert(parentOf[partName] ~= nil, `KeyframeBuilder: unknown {clip.rig or "R15"} part {partName}`)
		end
	end
	if clip.loop then
		local first, last = clip.keys[1].poses, clip.keys[#clip.keys].poses
		for partName, offset in first do
			local closing = last[partName]
			assert(closing and closing:FuzzyEq(offset, 1e-4), `KeyframeBuilder: loop seam mismatch on {partName}; last key must repeat the first`)
		end
	end
end

local function build(clip: Clip): KeyframeSequence
	validate(clip)
	local parentOf = hierarchy(clip.rig)
	local sequence = Instance.new("KeyframeSequence")
	sequence.Name = clip.name
	sequence.Loop = clip.loop
	sequence.Priority = clip.priority
	for _, key in clip.keys do
		local keyframe = Instance.new("Keyframe")
		keyframe.Time = key.time
		local cache: { [string]: Pose } = {}
		for partName, offset in key.poses do
			local pose = poseFor(keyframe, cache, parentOf, partName)
			pose.CFrame = toJointSpace(clip.rig, partName, offset)
			pose.Weight = 1
			pose.EasingStyle = key.easing or Enum.PoseEasingStyle.CubicV2
			pose.EasingDirection = key.direction or Enum.PoseEasingDirection.InOut
		end
		if key.marker then
			local marker = Instance.new("KeyframeMarker")
			marker.Name = key.marker
			keyframe:AddMarker(marker)
		end
		keyframe.Parent = sequence
	end
	return sequence
end

-- Builds a baked clip (Clips.luau, or animtool export). Rows are dense enough that straight
-- interpolation between them reproduces the authored easing, so poses use Linear.
local function buildTracks(clip: TrackClip): KeyframeSequence
	local parentOf = hierarchy(clip.rig)
	local sequence = Instance.new("KeyframeSequence")
	sequence.Name = clip.name
	sequence.Loop = clip.loop
	sequence.Priority = clip.priority
	local keyframes: { [number]: Keyframe } = {}
	local caches: { [number]: { [string]: Pose } } = {}

	local function keyframeAt(time: number): Keyframe
		local existing = keyframes[time]
		if existing then
			return existing
		end
		local keyframe = Instance.new("Keyframe")
		keyframe.Time = time
		keyframes[time] = keyframe
		caches[time] = {}
		return keyframe
	end

	for partName, rows in clip.tracks do
		assert(parentOf[partName] ~= nil, `KeyframeBuilder: unknown {clip.rig} part {partName}`)
		for _, row in rows do
			local keyframe = keyframeAt(row[1])
			local pose = poseFor(keyframe, caches[row[1]], parentOf, partName)
			local offset = CFrame.new(row[5] or 0, row[6] or 0, row[7] or 0) * CFrame.Angles(row[2], row[3], row[4])
			pose.CFrame = toJointSpace(clip.rig, partName, offset)
			pose.Weight = 1
			pose.EasingStyle = Enum.PoseEasingStyle.Linear
		end
	end
	for _, marker in clip.markers do
		local instance = Instance.new("KeyframeMarker")
		instance.Name = marker.name
		keyframeAt(marker.time):AddMarker(instance)
	end
	for _, keyframe in keyframes do
		keyframe.Parent = sequence
	end
	return sequence
end

-- Mirrors one joint offset across the character's left-right plane (flips X).
local function mirrorOffset(offset: CFrame): CFrame
	local x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22 = offset:GetComponents()
	return CFrame.new(-x, y, z, r00, -r01, -r02, -r10, r11, r12, -r20, r21, r22)
end

local function mirroredName(partName: string): string
	if string.find(partName, "^Left") then
		return (string.gsub(partName, "^Left", "Right"))
	elseif string.find(partName, "^Right") then
		return (string.gsub(partName, "^Right", "Left"))
	end
	return partName
end

-- Mirrors a pose table left-to-right: a right-hand slash becomes a left-hand slash.
local function mirrorPoses(poses: { [string]: CFrame }): { [string]: CFrame }
	local mirrored: { [string]: CFrame } = {}
	for partName, offset in poses do
		mirrored[mirroredName(partName)] = mirrorOffset(offset)
	end
	return mirrored
end

-- A mirrored copy of a clip table (build it with `build`).
local function mirror(clip: Clip): Clip
	local keys = table.create(#clip.keys) :: { Key }
	for index, key in clip.keys do
		keys[index] = {
			time = key.time,
			poses = mirrorPoses(key.poses),
			easing = key.easing,
			direction = key.direction,
			marker = key.marker,
		}
	end
	return { name = clip.name .. "_Mirrored", loop = clip.loop, priority = clip.priority, rig = clip.rig, keys = keys }
end

-- Layers small offsets (breathing, recoil, lean) on top of a pose: base * offset per joint.
local function layer(base: { [string]: CFrame }, offsets: { [string]: CFrame }): { [string]: CFrame }
	local result = table.clone(base)
	for partName, offset in offsets do
		result[partName] = (base[partName] or CFrame.identity) * offset
	end
	return result
end

-- A copy with every key time scaled: 1.25 = 25% slower. Exact, unlike playback speed tweaks.
local function retime(sequence: KeyframeSequence, factor: number): KeyframeSequence
	assert(factor > 0, "KeyframeBuilder: factor must be positive")
	local copy = sequence:Clone()
	for _, child in copy:GetChildren() do
		if child:IsA("Keyframe") then
			child.Time *= factor
		end
	end
	return copy
end

-- Studio only: a temporary Animation for previewing an unpublished clip on a test rig.
-- Temporary ids do not work in live games; the user publishes the clip for that.
local function preview(sequence: KeyframeSequence): Animation
	local provider = game:GetService("KeyframeSequenceProvider")
	local animation = Instance.new("Animation")
	animation.Name = sequence.Name
	animation.AnimationId = provider:RegisterKeyframeSequence(sequence)
	return animation
end

return table.freeze({
	build = build,
	buildTracks = buildTracks,
	retime = retime,
	preview = preview,
	mirror = mirror,
	mirrorPoses = mirrorPoses,
	layer = layer,
})
