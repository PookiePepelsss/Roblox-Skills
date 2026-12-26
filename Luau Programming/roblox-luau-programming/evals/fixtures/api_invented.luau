--!strict
-- Every marked line uses something Roblox does not have.
local Players = game:GetService("Players")
local DataService = game:GetService("DataSaveService") -- 1
local part = Instance.new("Part")
part.Colour = Color3.new(1, 0, 0) -- 2
part.Material = Enum.Material.Gold -- 3
part.OnTouch:Connect(function() end) -- 4
local player = Players:GetPlayerByName("Ada") -- 5
if table.contains({ 1, 2 }, 1) then -- 6
	task.sleep(1) -- 7
end
local label = Instance.new("TextBlock") -- 8
local function heal(humanoid: Humanoid)
	humanoid:Heal(10) -- 9
end
return { DataService, player, label, heal }
