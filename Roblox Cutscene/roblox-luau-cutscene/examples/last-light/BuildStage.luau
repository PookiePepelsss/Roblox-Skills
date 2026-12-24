--!strict
-- Builds the set once, in Studio (Edit). The fight runs along X at Z = 0 and is only ever seen
-- from +Z, so everything is dressed for that side.

local function make(parent: Instance, name: string, size: Vector3, frame: CFrame, color: Color3, material: Enum.Material?): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.CFrame = frame
	part.Color = color
	part.Material = material or Enum.Material.Slate
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = parent
	return part
end

local function pillar(parent: Instance, name: string, x: number, z: number, height: number, width: number, random: Random, tint: Color3)
	local model = Instance.new("Model")
	model.Name = name
	local y = 0
	while y < height do
		local tall = random:NextNumber(2.2, 3.6)
		local drum = make(model, "Drum", Vector3.new(width, tall, width), CFrame.new(x + random:NextNumber(-0.12, 0.12), y + tall / 2, z) * CFrame.Angles(0, random:NextNumber(-0.12, 0.12), 0), tint:Lerp(Color3.new(), random:NextNumber(0, 0.2)))
		drum.CastShadow = true
		y += tall
	end
	make(model, "Base", Vector3.new(width * 1.5, 1, width * 1.5), CFrame.new(x, 0.4, z), tint)
	-- a broken, slanted top
	make(model, "Top", Vector3.new(width * 0.9, 1.6, width * 0.9), CFrame.new(x, y + 0.2, z) * CFrame.Angles(0, 0.3, 0.35), tint)
	model.Parent = parent
end

local function sky(parent: Instance)
	local wall = make(parent, "Sky", Vector3.new(1500, 700, 1), CFrame.new(38, 170, -420), Color3.new(), Enum.Material.SmoothPlastic)
	wall.CastShadow = false
	local gui = Instance.new("SurfaceGui")
	gui.Name = "Paint"
	gui.Face = Enum.NormalId.Back
	gui.CanvasSize = Vector2.new(1500, 700)
	gui.LightInfluence = 0
	gui.Brightness = 1
	gui.MaxDistance = 5000
	gui.Parent = wall
	local gradient = Instance.new("Frame")
	gradient.Name = "Gradient"
	gradient.Size = UDim2.fromScale(1, 1)
	gradient.BorderSizePixel = 0
	gradient.BackgroundColor3 = Color3.new(1, 1, 1)
	gradient.Parent = gui
	local paint = Instance.new("UIGradient")
	paint.Rotation = 90
	paint.Parent = gradient
	-- The sun: soft halos under a hard disc.
	local sun = Instance.new("Frame")
	sun.Name = "Sun"
	sun.AnchorPoint = Vector2.new(0.5, 0.5)
	sun.Position = UDim2.fromScale(0.5, 0.66)
	sun.Size = UDim2.fromOffset(150, 150)
	sun.BackgroundTransparency = 1
	sun.ZIndex = 2
	sun.Parent = gui
	for i, size in { 3.6, 2.7, 2.0, 1.5, 1.22, 1 } do
		local disc = Instance.new("Frame")
		disc.Name = if size == 1 then "Disc" else "Halo"
		disc.AnchorPoint = Vector2.new(0.5, 0.5)
		disc.Position = UDim2.fromScale(0.5, 0.5)
		disc.Size = UDim2.fromScale(size, size)
		disc.BorderSizePixel = 0
		disc.BackgroundTransparency = if size == 1 then 0 else 0.93 - i * 0.03
		disc.ZIndex = 2 + i
		local round = Instance.new("UICorner")
		round.CornerRadius = UDim.new(0.5, 0)
		round.Parent = disc
		disc.Parent = sun
	end
end

local function mountains(parent: Instance, random: Random)
	for layer, z in { -330, -240 } do
		local x = -260
		while x < 340 do
			local wide, tall = random:NextNumber(50, 100), random:NextNumber(26, 60) / layer
			for _, side in { -1, 1 } do
				local slope = Instance.new("WedgePart")
				slope.Name = "Ridge" .. layer
				slope.Size = Vector3.new(6, tall, wide / 2)
				-- wedges rise toward their back, so turn each half toward the peak
				slope.CFrame = CFrame.new(x + side * wide / 4, tall / 2 - 2, z) * CFrame.Angles(0, math.rad(-90 * side), 0)
				slope.Color = Color3.fromRGB(34, 24, 38)
				slope.Material = Enum.Material.SmoothPlastic
				slope.Anchored = true
				slope.CanCollide = false
				slope.CanQuery = false
				slope.CanTouch = false
				slope.CastShadow = false
				slope.Parent = parent
			end
			x += wide * random:NextNumber(0.45, 0.8)
		end
	end
end

local function build()
	local old = workspace:FindFirstChild("LastLight")
	if old then
		old:Destroy()
	end
	local root = Instance.new("Model")
	root.Name = "LastLight"
	root.ModelStreamingMode = Enum.ModelStreamingMode.Persistent -- the far sky must always be there
	local random = Random.new(7)
	local stone = Color3.fromRGB(58, 52, 60)

	make(root, "Floor", Vector3.new(700, 2, 500), CFrame.new(38, -1, -170), Color3.fromRGB(44, 39, 47), Enum.Material.Basalt)
	-- loose slabs give the ground an edge to catch light
	for _ = 1, 90 do
		local z = random:NextNumber(-42, 5)
		if math.abs(z) > 2.6 then
			local size = Vector3.new(random:NextNumber(3, 9), 0.6, random:NextNumber(2, 5))
			make(root, "Slab", size, CFrame.new(random:NextNumber(-45, 125), random:NextNumber(-0.24, -0.08), z) * CFrame.Angles(random:NextNumber(-0.03, 0.03), random:NextNumber(0, 3), random:NextNumber(-0.03, 0.03)), stone:Lerp(Color3.new(), random:NextNumber(0, 0.4)), Enum.Material.Basalt)
		end
	end
	local back = Instance.new("Folder")
	back.Name = "Back"
	back.Parent = root
	for _, spot in { { -34, -26, 20 }, { -20, -15, 12 }, { -4, -34, 26 }, { 13, -20, 9 }, { 24, -30, 22 }, { 39, -16, 13 }, { 55, -28, 24 }, { 68, -36, 18 }, { 79, -17, 10 }, { 94, -27, 21 }, { 108, -20, 15 } } do
		pillar(back, "Pillar", spot[1], spot[2], spot[3], random:NextNumber(3, 4.4), random, stone)
	end
	for _ = 1, 46 do -- rubble
		local size = random:NextNumber(0.5, 2.4)
		make(back, "Rubble", Vector3.new(size, size * 0.8, size), CFrame.new(random:NextNumber(-45, 125), size * 0.2, random:NextNumber(-34, -5)) * CFrame.Angles(random:NextNumber(0, 6), random:NextNumber(0, 6), 0), stone)
	end
	-- the two that get smashed
	pillar(root, "Breakable32", 32, 0, 17, 3.4, random, Color3.fromRGB(78, 70, 80))
	pillar(root, "Breakable45", 45, 0, 14, 3.4, random, Color3.fromRGB(78, 70, 80))
	-- dark foreground shapes for depth
	for _ = 1, 9 do
		local size = random:NextNumber(1.2, 2.4)
		make(root, "Front", Vector3.new(size * 2, size, size), CFrame.new(random:NextNumber(-40, 120), -0.3, random:NextNumber(9, 11)) * CFrame.Angles(random:NextNumber(0, 6), random:NextNumber(0, 6), 0), Color3.fromRGB(14, 12, 18))
	end
	mountains(root, random)
	sky(root)
	root.Parent = workspace
	return root
end

return build
