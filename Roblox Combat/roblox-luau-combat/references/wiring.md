# Wiring

Put `Fighter`, `Slide`, `Moves`, `CombatClient` in `ReplicatedStorage.Shared`, and `CombatServer`, `Hitbox` on the server (with `Fighter` and `Slide` required from Shared: adjust the two `require` lines). The examples below assume one folder for brevity and use `Net` and `Schema` from `roblox-luau-networking`.

```lua
--!strict
-- Shared: the remotes combat needs. Clients may say only these two things.
local Net = require(script.Parent.Net)
local Schema = require(script.Parent.Schema)

local definitions: { Net.Definition } = {
	{ name = "CombatPress", validate = Schema.args(Schema.oneOf({ "Light", "Heavy" })), burst = 8, perSecond = 12 },
	{ name = "CombatBlock", validate = Schema.args(Schema.boolean()), burst = 8, perSecond = 10 },
	-- Server to client; nothing a client sends here is accepted.
	{ name = "CombatSwing", validate = function(): boolean return false end, burst = 1, perSecond = 1 },
	{ name = "CombatLanded", validate = function(): boolean return false end, burst = 1, perSecond = 1 },
}

return definitions
```

```lua
--!strict
-- Server.
local Players = game:GetService("Players")

local CombatRemotes = require(script.Parent.CombatRemotes) -- the table above
local CombatServer = require(script.Parent.CombatServer)
local Fighter = require(script.Parent.Fighter)
local Hitbox = require(script.Parent.Hitbox)
local Moves = require(script.Parent.Moves)
local Net = require(script.Parent.Net)

Net.serve(CombatRemotes) -- or add the four entries to the list your game already serves

-- Only players close enough to see the fight hear about it.
local function tellNearby(remote: string, source: Model, ...: any)
	local center = source:GetPivot().Position
	for _, player in Players:GetPlayers() do
		local character = player.Character
		if character and (character:GetPivot().Position - center).Magnitude < 150 then
			Net.fireClient(remote, player, source, ...)
		end
	end
end

local combat = CombatServer.new(Moves.moves, Moves.openers, {
	swing = function(attacker: Model, move: string, castTime: number)
		tellNearby("CombatSwing", attacker, move, castTime)
	end,
	landed = function(attacker: Model, victim: Model, move: string, outcome: Fighter.Outcome, position: Vector3)
		tellNearby("CombatLanded", attacker, victim, move, outcome, position)
	end,
	canHit = function(attacker: Model, victim: Model): boolean
		return not Hitbox.sameTeam(attacker, victim)
	end,
})

Net.on("CombatPress", function(player: Player, input: string)
	local character = player.Character
	if character then
		combat.press(character, input)
	end
end)
Net.on("CombatBlock", function(player: Player, held: boolean)
	local character = player.Character
	if character then
		combat.block(character, held)
	end
end)

local function onPlayer(player: Player)
	player.CharacterAdded:Connect(combat.register)
	if player.Character then
		combat.register(player.Character)
	end
end
Players.PlayerAdded:Connect(onPlayer)
for _, player in Players:GetPlayers() do
	task.spawn(onPlayer, player)
end
```

```lua
--!strict
-- Client. `clipIds` maps clip names to the ids you published; `specs` comes from the VFX skill.
local Players = game:GetService("Players")

local AnimationPlayer = require(script.Parent.AnimationPlayer)
local CameraShake = require(script.Parent.CameraShake)
local CombatClient = require(script.Parent.CombatClient)
local Effects = require(script.Parent.Effects)
local Fighter = require(script.Parent.Fighter)
local Moves = require(script.Parent.Moves)
local Net = require(script.Parent.Net)
local VfxBuilder = require(script.Parent.VfxBuilder)
local VfxTimeline = require(script.Parent.VfxTimeline)

local function remote(name: string): RemoteEvent
	return Net.remote(name) :: RemoteEvent -- none of the combat remotes are unreliable
end

local clipIds: { [string]: Animation | string } = {}

local specs: { [string]: VfxTimeline.Spec } = {}
for name, data in Effects do
	specs[name] = VfxTimeline.specOf(VfxBuilder.build(data), data)
end

local players: { [Model]: AnimationPlayer.AnimationPlayer } = {}
local function animationsOf(character: Model): AnimationPlayer.AnimationPlayer?
	local known = players[character]
	if known then
		return known
	end
	local animator = character:FindFirstChildWhichIsA("Animator", true)
	if not animator then
		return nil
	end
	local created = AnimationPlayer.new(animator, clipIds)
	players[character] = created
	character.Destroying:Once(function()
		players[character] = nil
		created.destroy()
	end)
	return created
end

local combat = CombatClient.new(Moves.moves, Moves.openers, {
	clip = function(character: Model, clip: string, skip: number): AnimationTrack?
		local owner = Players:GetPlayerFromCharacter(character)
		if owner and owner ~= Players.LocalPlayer then
			return nil -- their own client plays it, and it replicates to us
		end
		local animations = animationsOf(character)
		local track = if animations then animations.play(clip, { fadeTime = 0.09 }) else nil
		if track and skip > 0 then
			track.TimePosition = skip
		end
		return track
	end,
	effect = function(name: string, origin: CFrame, skip: number)
		local spec = specs[name]
		if spec then
			VfxTimeline.play(spec, origin, { startAt = skip })
		end
	end,
	shake = CameraShake.add,
})

remote("CombatSwing").OnClientEvent:Connect(function(attacker: Model?, move: string, castTime: number)
	if attacker then -- nil when that character is not streamed in
		combat.onSwing(attacker, move, castTime)
	end
end)
remote("CombatLanded").OnClientEvent:Connect(function(attacker: Model?, victim: Model?, move: string, outcome: Fighter.Outcome, position: Vector3)
	if attacker and victim then
		combat.onLanded(attacker, victim, move, outcome, position)
	end
end)

local function press(input: string)
	combat.press(input) -- plays at once if allowed; the server decides for itself either way
	remote("CombatPress"):FireServer(input)
end

local function block(held: boolean)
	combat.setBlocking(held)
	remote("CombatBlock"):FireServer(held)
end

return table.freeze({ press = press, block = block })
```

Bind `press` and `block` to `InputAction` instances (`roblox-luau-programming`, `references/input-and-characters.md`).

## Animations replicate already

A clip played on a player's own `Animator` by their own client replicates to everyone. That is why `clip` above returns `nil` for other players: playing it again would double the swing. NPC clips play on every client here, so do not also play them on the server.

## Lag

- The attacker sees their swing at once and the damage one round trip later. Keep hit stop and spark on the server's confirmation: showing a hit that the server then rejects feels worse than a small delay.
- The server checks where everyone is now, while the attacker aimed at where the victim was. Generous depth (about half a stud) and several samples over the active window hide normal ping. Full rewinding is rarely worth it for melee; if you add it, cap it at 0.2 s.
- A parry is judged when the block message arrives, so high ping makes it harder. Widen the window a little before you reach for clocks sent by clients, which can be faked.

## NPCs

`combat.register(npc)` and `combat.press(npc, "Light")`. The same rules apply, so a guard-broken boss is stunned like a player. Give bosses their own `rules` (more guard, lower `maxStunned`) by running a second `CombatServer` only if they never fight the first one's characters; otherwise extend `register` to accept rules.

## Abilities

An ability is a move with a longer clip and its own cooldown. Keep the cooldown in `Cooldowns.luau` (programming skill) and check it before `combat.press`. Projectiles are not sweeps: simulate them on the server and call `fighter(victim).receive(move, fromBehind)` on contact.

## Exploits to expect

| Attempt | Why it fails here |
|---|---|
| Fires `CombatPress` 500 times | Rate limit, then `Fighter` allows one swing per cancel window |
| Claims a hit or a target | No remote accepts one |
| Holds block while attacking | A swing cannot start while blocking, and a swinging fighter is not blocking |
| Teleports beside a victim | Combat trusts positions; movement checks belong to the anti-cheat |
| Ignores knockback or stun movement | Their client owns their movement. Stun still blocks their attacks on the server; limit speed in the movement check |
