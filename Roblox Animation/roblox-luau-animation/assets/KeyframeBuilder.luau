--!strict
-- Builds a KeyframeSequence from a pose table for an R15 rig, so hand-keyed motion can be
-- written, retimed, and previewed from code. Pose CFrames are joint offsets from the rest
-- pose (the same values the Animation Editor stores), not world positions.

export type Key = {
	time: number, -- seconds from the start
	poses: { [string]: CFrame }, -- part name -> joint offset, e.g. RightUpperArm = CFrame.Angles(...)
	easing: Enum.PoseEasingStyle?, -- how poses in this key ease toward the next key (default CubicV2)
	direction: Enum.PoseEasingDirection?, -- default InOut
	marker: string?, -- KeyframeMarker name for gameplay or effect timing (hit, footstep)
}

export type Clip = {
	name: string,
	loop: boolean,
	priority: Enum.AnimationPriority,
	keys: { Key },
}

-- R15 part hierarchy: each part's Pose is nested under its parent's Pose.
local parentOf: { [string]: string } = {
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

-- Returns the Pose for `partName`, creating it and any missing ancestors under `keyframe`.
-- Ancestors that are not keyed get Weight 0 so they only hold the hierarchy.
local function poseFor(keyframe: Keyframe, cache: { [string]: Pose }, partName: string): Pose
	local existing = cache[partName]
	if existing then
		return existing
	end
	local pose = Instance.new("Pose")
	pose.Name = partName
	pose.Weight = 0
	local parentName = parentOf[partName]
	if parentName then
		pose.Parent = poseFor(keyframe, cache, parentName)
	else
		assert(partName == "HumanoidRootPart", `KeyframeBuilder: unknown R15 part {partName}`)
		pose.Parent = keyframe
	end
	cache[partName] = pose
	return pose
end

local function validate(clip: Clip)
	assert(#clip.keys >= 2, "KeyframeBuilder: a clip needs at least two keys")
	local previous = -1
	for _, key in clip.keys do
		assert(key.time > previous, "KeyframeBuilder: key times must increase")
		previous = key.time
		for partName in key.poses do
			assert(partName ~= "HumanoidRootPart", "KeyframeBuilder: do not key the root; keep clips in place")
			assert(parentOf[partName] ~= nil, `KeyframeBuilder: unknown R15 part {partName}`)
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
	local sequence = Instance.new("KeyframeSequence")
	sequence.Name = clip.name
	sequence.Loop = clip.loop
	sequence.Priority = clip.priority
	for _, key in clip.keys do
		local keyframe = Instance.new("Keyframe")
		keyframe.Time = key.time
		local cache: { [string]: Pose } = {}
		for partName, offset in key.poses do
			local pose = poseFor(keyframe, cache, partName)
			pose.CFrame = offset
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

return table.freeze({ build = build, retime = retime, preview = preview })
