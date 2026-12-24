--!strict
-- Moves a character a set distance over a set time: lunges and knockback. Run it where the
-- character's physics are owned: its own client for players, the server for NPCs.

local function slide(root: BasePart, direction: Vector3, studs: number, seconds: number)
	local attachment = root:FindFirstChildOfClass("Attachment")
	local flat = direction * Vector3.new(1, 0, 1)
	if studs <= 0 or seconds <= 0 or flat.Magnitude < 0.05 or not attachment then
		return
	end
	local speed = flat.Unit * (studs / seconds)
	local velocity = Instance.new("LinearVelocity")
	velocity.Attachment0 = attachment
	velocity.VelocityConstraintMode = Enum.VelocityConstraintMode.Plane -- gravity still applies
	velocity.PrimaryTangentAxis = Vector3.xAxis
	velocity.SecondaryTangentAxis = Vector3.zAxis
	velocity.PlaneVelocity = Vector2.new(speed.X, speed.Z)
	velocity.MaxForce = root.AssemblyMass * 1200
	velocity.Parent = root
	task.delay(seconds, function()
		velocity:Destroy()
	end)
end

return slide
