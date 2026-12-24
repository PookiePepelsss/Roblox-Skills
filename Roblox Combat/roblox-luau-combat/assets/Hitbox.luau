--!strict
-- Server-side melee hitbox: sweeps a box in front of the attacker over the active frames and
-- reports each character once. The client never says who was hit.
-- Sample a few times instead of once: fast swings and moving targets fall between single checks.

local Players = game:GetService("Players")

export type Options = {
	size: Vector3,
	offset: CFrame, -- from the attacker's root, e.g. CFrame.new(0, 0, -4)
	seconds: number, -- active window
	samples: number?, -- checks across the window (default 4)
	wallCheck: boolean?, -- skip targets behind level geometry (default true)
	canHit: ((target: Model) -> boolean)?, -- teams, invulnerability, blocking
}

local sight = RaycastParams.new()
sight.FilterType = Enum.RaycastFilterType.Exclude

local function blocked(from: Vector3, target: BasePart, ignore: { Instance }): boolean
	sight.FilterDescendantsInstances = ignore
	return workspace:Raycast(from, target.Position - from, sight) ~= nil
end

-- Yields for the active window. `onHit` runs once per character and must not yield.
local function sweep(attacker: Model, options: Options, onHit: (target: Model, humanoid: Humanoid) -> ()): number
	local root = attacker:FindFirstChild("HumanoidRootPart")
	local self = attacker:FindFirstChildOfClass("Humanoid")
	if not root or not root:IsA("BasePart") or not self then
		return 0
	end
	local overlap = OverlapParams.new()
	overlap.FilterType = Enum.RaycastFilterType.Exclude
	overlap.FilterDescendantsInstances = { attacker }

	local seen: { [Model]: boolean } = {}
	local hits = 0
	local samples = math.max(1, options.samples or 4)
	for sample = 1, samples do
		if not root:IsDescendantOf(workspace) or self.Health <= 0 then
			break -- the attacker died or left mid-swing
		end
		for _, part in workspace:GetPartBoundsInBox(root.CFrame * options.offset, options.size, overlap) do
			local target = part:FindFirstAncestorOfClass("Model")
			local humanoid = if target then target:FindFirstChildOfClass("Humanoid") else nil
			if not target or not humanoid or seen[target] or humanoid.Health <= 0 then
				continue
			end
			local targetRoot = target:FindFirstChild("HumanoidRootPart")
			if not targetRoot or not targetRoot:IsA("BasePart") then
				continue
			end
			if options.canHit and not options.canHit(target) then
				continue
			end
			if options.wallCheck ~= false and blocked(root.Position, targetRoot, { attacker, target }) then
				continue -- not marked as seen: they may step out from cover during the window
			end
			seen[target] = true
			hits += 1
			onHit(target, humanoid)
		end
		if sample < samples then
			task.wait(options.seconds / samples)
		end
	end
	return hits
end

-- True when both are players on the same team; pass its negation as `canHit` for no friendly fire.
local function sameTeam(first: Model, second: Model): boolean
	local a, b = Players:GetPlayerFromCharacter(first), Players:GetPlayerFromCharacter(second)
	return a ~= nil and b ~= nil and a.Team ~= nil and a.Team == b.Team
end

return table.freeze({ sweep = sweep, sameTeam = sameTeam })
