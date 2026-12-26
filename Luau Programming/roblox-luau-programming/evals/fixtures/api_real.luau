--!strict
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
type Cart = { items: { string }, Checkout: (self: Cart) -> () }
local function buy(cart: Cart)
	cart:Checkout() -- our own method, not Roblox's
end
local part = Instance.new("Part")
part.Material = Enum.Material.Neon
part.Touched:Connect(function(hit: BasePart)
	local player = Players:GetPlayerFromCharacter(hit.Parent :: Model)
	if player then
		player:SetAttribute("Note", "table.contains and task.sleep are only text here")
	end
end)
workspace.Map.Door.Opened:Connect(print) -- a child, not a property
local tween = TweenService:Create(part, TweenInfo.new(1, Enum.EasingStyle.Quad), { Size = Vector3.one })
tween:Play()
return buy
