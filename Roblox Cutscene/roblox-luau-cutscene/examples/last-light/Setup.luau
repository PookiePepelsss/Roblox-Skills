--!strict
-- Run once in Studio (Edit), signed in: builds the set, both fighters from your own avatar, the
-- sword, and the client script. `source(name)` returns the text of one of the scene's modules.

local function paint(part: BasePart, color: Color3, material: Enum.Material)
	part.Color, part.Material = color, material
	if part:IsA("MeshPart") then
		part.TextureID = ""
	end
	for _, item in part:GetChildren() do
		if item:IsA("SurfaceAppearance") then
			item:Destroy()
		elseif item:IsA("SpecialMesh") then
			item.TextureId = ""
			item.VertexColor = Vector3.new(color.R, color.G, color.B)
		end
	end
end

local function part(parent: Instance, name: string, size: Vector3, frame: CFrame, color: Color3, material: Enum.Material): Part
	local item = Instance.new("Part")
	item.Name, item.Size, item.CFrame, item.Color, item.Material = name, size, frame, color, material
	item.Anchored, item.CanCollide, item.CanQuery, item.CanTouch, item.CastShadow = true, false, false, false, false
	item.Parent = parent
	return item
end

local function hilt(model: Model, at: CFrame, name: string)
	part(model, name, Vector3.new(0.17, 0.2, 0.95), at * CFrame.new(0, 0, 0.1), Color3.fromRGB(24, 26, 40), Enum.Material.Fabric)
	part(model, name, Vector3.new(0.5, 0.62, 0.1), at * CFrame.new(0, 0, -0.42), Color3.fromRGB(214, 176, 92), Enum.Material.Metal)
	part(model, name, Vector3.new(0.2, 0.24, 0.12), at * CFrame.new(0, 0, 0.6), Color3.fromRGB(214, 176, 92), Enum.Material.Metal)
end

local function sword(parent: Instance)
	local held = Instance.new("Model")
	held.Name = "Sword"
	hilt(held, CFrame.identity, "Grip")
	local blade = part(held, "Blade", Vector3.new(0.07, 0.3, 3.5), CFrame.new(0, 0, -2.2), Color3.fromRGB(214, 226, 240), Enum.Material.Metal)
	part(held, "Edge", Vector3.new(0.03, 0.09, 3.5), CFrame.new(0, -0.16, -2.2), Color3.fromRGB(150, 212, 255), Enum.Material.Neon)
	local tip = part(held, "Tip", Vector3.new(0.07, 0.21, 0.21), CFrame.new(0, 0, -3.95) * CFrame.Angles(math.pi / 4, 0, 0), Color3.fromRGB(214, 226, 240), Enum.Material.Metal)
	tip.Reflectance, blade.Reflectance = 0.2, 0.2
	local near, far = Instance.new("Attachment"), Instance.new("Attachment")
	near.Position, far.Position = Vector3.new(0, 0, 1.2), Vector3.new(0, 0, -1.8)
	near.Parent, far.Parent = blade, blade
	local trail = Instance.new("Trail")
	trail.Attachment0, trail.Attachment1 = far, near
	trail.Lifetime, trail.MinLength, trail.FaceCamera = 0.16, 0.02, false
	trail.LightEmission, trail.LightInfluence, trail.Brightness = 1, 0, 4
	trail.Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(80, 170, 255))
	trail.Transparency = NumberSequence.new(0.1, 1)
	trail.Enabled = false
	trail.Parent = blade
	held.WorldPivot = CFrame.identity
	held.Parent = parent

	local sheath = Instance.new("Model")
	sheath.Name = "Sheath"
	-- slung on the left hip, mouth forward
	part(sheath, "Case", Vector3.new(0.2, 0.4, 3.7), CFrame.new(0, 0, 1.5), Color3.fromRGB(20, 22, 36), Enum.Material.SmoothPlastic)
	part(sheath, "Band", Vector3.new(0.24, 0.44, 0.14), CFrame.new(0, 0, -0.25), Color3.fromRGB(214, 176, 92), Enum.Material.Metal)
	hilt(sheath, CFrame.new(0, 0, -0.85) * CFrame.Angles(0, math.pi, 0), "Hilt")
	sheath.WorldPivot = CFrame.identity
	sheath.Parent = parent
end

-- The dark twin: same body, blacked out, crimson hair, shades that light up.
local function darken(model: Model)
	for _, item in model:GetDescendants() do
		if item:IsA("Shirt") or item:IsA("Pants") or item:IsA("ShirtGraphic") then
			item:Destroy()
		end
	end
	local colors = model:FindFirstChildOfClass("BodyColors")
	if colors then
		colors:Destroy()
	end
	for _, item in model:GetDescendants() do
		if item:IsA("BasePart") and item.Name ~= "HumanoidRootPart" then
			local accessory = item:FindFirstAncestorOfClass("Accessory")
			if accessory then
				local hair = accessory.AccessoryType == Enum.AccessoryType.Hair or string.find(string.lower(accessory.Name), "hair", 1, true) ~= nil
				local eyes = string.find(string.lower(accessory.Name), "shade", 1, true) ~= nil or string.find(string.lower(accessory.Name), "visor", 1, true) ~= nil
				if hair then
					paint(item, Color3.fromRGB(150, 12, 22), Enum.Material.SmoothPlastic)
				elseif eyes then
					paint(item, Color3.fromRGB(60, 6, 8), Enum.Material.SmoothPlastic)
					item:SetAttribute("Eyes", true)
				else
					paint(item, Color3.fromRGB(120, 16, 20), Enum.Material.Metal)
				end
			else
				local skin = item.Name == "Head" or string.find(item.Name, "Hand", 1, true) ~= nil
				paint(item, if skin then Color3.fromRGB(66, 58, 66) else Color3.fromRGB(26, 22, 28), if skin then Enum.Material.SmoothPlastic else Enum.Material.Fabric)
			end
		end
	end
end

local function setup(source: (string) -> string)
	local Players = game:GetService("Players")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local scripts = game:GetService("StarterPlayer"):FindFirstChildOfClass("StarterPlayerScripts") :: StarterPlayerScripts

	for _, parent in { ReplicatedStorage :: Instance, scripts } do
		local old = parent:FindFirstChild("LastLight") or parent:FindFirstChild("LastLightClient")
		if old then
			old:Destroy()
		end
	end
	local folder = Instance.new("Folder")
	folder.Name = "LastLight"
	for _, name in { "SceneRig", "ScenePlayer", "SceneClips", "SceneData", "LastLightLook", "LastLightStage" } do
		local module = Instance.new("ModuleScript")
		module.Name = name
		module.Source = source(name)
		module.Parent = folder
	end

	local actors = Instance.new("Folder")
	actors.Name = "Actors"
	actors.Parent = folder
	local description = Players:GetHumanoidDescriptionFromUserIdAsync(game:GetService("StudioService"):GetUserId())
	for _, name in { "hero", "rival" } do
		local model = Players:CreateHumanoidModelFromDescriptionAsync(description, Enum.HumanoidRigType.R15)
		model.Name = name
		for _, item in model:GetDescendants() do
			if item:IsA("LuaSourceContainer") then
				item:Destroy()
			elseif item:IsA("Accessory") and string.find(string.lower(item.Name), "text", 1, true) then
				item:Destroy() -- floating text covers the hits in a side view
			end
		end
		if name == "rival" then
			darken(model)
		end
		model.Parent = actors
	end
	sword(actors)
	folder.Parent = ReplicatedStorage

	local client = Instance.new("LocalScript")
	client.Name = "LastLightClient"
	client.Source = source("LastLightClient.client")
	client.Parent = scripts

	Players.CharacterAutoLoads = false -- the fighters are the only characters
	local base = workspace:FindFirstChild("Baseplate")
	if base and base:IsA("BasePart") then
		base.Transparency = 1
		for _, item in base:GetChildren() do
			if item:IsA("Texture") then
				item.Transparency = 1
			end
		end
	end
	local spawn = workspace:FindFirstChildOfClass("SpawnLocation")
	if spawn then
		spawn.CFrame = CFrame.new(38, 0.5, 260)
	end
	local Lighting = game:GetService("Lighting")
	for _, item in Lighting:GetChildren() do
		if item:IsA("Atmosphere") or item:IsA("SunRaysEffect") or item:IsA("DepthOfFieldEffect") or item:IsA("BloomEffect") then
			item:Destroy()
		end
	end
	Lighting.ClockTime, Lighting.GeographicLatitude = 13.4, -48 -- key light from the camera side
	Lighting.GlobalShadows = true
	Lighting.EnvironmentDiffuseScale, Lighting.EnvironmentSpecularScale = 0.2, 0.3
	Lighting.ExposureCompensation = 0
end

return setup
