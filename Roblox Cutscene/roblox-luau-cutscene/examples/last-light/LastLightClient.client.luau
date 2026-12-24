--!strict
-- Starts the scene for this player and gives them Replay and Skip.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local folder = ReplicatedStorage:WaitForChild("LastLight")
local LastLightStage = require(folder:WaitForChild("LastLightStage"))
local SceneClips = require(folder:WaitForChild("SceneClips"))
local SceneData = require(folder:WaitForChild("SceneData"))
local ScenePlayer = require(folder:WaitForChild("ScenePlayer"))
local SceneRig = require(folder:WaitForChild("SceneRig"))

local actors = folder:WaitForChild("Actors")
local function bring(name: string): Model
	local copy = actors:WaitForChild(name):Clone()
	copy.Parent = workspace
	return copy
end

local rigs = {
	hero = SceneRig.new(bring("hero"), SceneData.actors.hero, SceneClips),
	rival = SceneRig.new(bring("rival"), SceneData.actors.rival, SceneClips),
}
local stage = LastLightStage.new(rigs, SceneData, { hand = bring("Sword"), sheath = bring("Sheath") })

local screen = Instance.new("ScreenGui")
screen.Name = "LastLightButtons"
screen.DisplayOrder = 60
screen.ResetOnSpawn = false
screen.Parent = (game:GetService("Players").LocalPlayer :: Player):WaitForChild("PlayerGui")
local button = Instance.new("TextButton")
button.AnchorPoint = Vector2.new(1, 1)
button.Position = UDim2.new(1, -20, 1, -16)
button.Size = UDim2.fromOffset(120, 44)
button.BackgroundColor3 = Color3.fromRGB(16, 14, 22)
button.BackgroundTransparency = 0.25
button.TextColor3 = Color3.new(1, 1, 1)
button.FontFace = Font.fromEnum(Enum.Font.GothamMedium)
button.TextSize = 18
button.Text = "Skip"
button.Parent = screen
local round = Instance.new("UICorner")
round.CornerRadius = UDim.new(0, 8)
round.Parent = button

local player = ScenePlayer.new(SceneData, rigs, stage, function()
	button.Text = "Replay"
end)

local function play()
	button.Text = "Skip"
	-- Workspace attributes let you start late or stop on a frame while working on the scene.
	player.play(workspace:GetAttribute("SceneFrom"), workspace:GetAttribute("ScenePauseAt"))
end
button.Activated:Connect(function()
	if player.finished() then
		play()
	else
		player.play(SceneData.length - 0.05)
	end
end)
workspace:GetAttributeChangedSignal("ScenePlay"):Connect(play)

game:GetService("ContentProvider"):PreloadAsync({ workspace })
play()
