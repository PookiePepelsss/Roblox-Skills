--!strict
-- The look and feel of combat on each client: clips, effects, hit stop, lunges, knockback.
-- The local player's moves start on the button press; everyone else's start on the server's
-- event, skipped ahead by the time it took to arrive. Nothing here decides a hit.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Fighter = require(script.Parent.Fighter)
local slide = require(script.Parent.Slide)

export type Presentation = {
	-- Plays a clip on a character from `skip` seconds in; returns the track (or nil).
	clip: (character: Model, clip: string, skip: number) -> AnimationTrack?,
	-- Plays an effect; `skip` is how long ago it should have started.
	effect: (name: string, origin: CFrame, skip: number) -> (),
	shake: (strength: number) -> (),
	-- Called for sounds and UI. result: "hit", "blocked", "parried", "guardBroken".
	feedback: ((result: string, victim: Model, damage: number, combo: number) -> ())?,
}

export type CombatClient = {
	press: (input: string) -> boolean, -- predicted start; send the input to the server either way
	setBlocking: (held: boolean) -> (),
	onSwing: (attacker: Model, move: string, castTime: number) -> (), -- wire to the server event
	onLanded: (attacker: Model, victim: Model, move: string, outcome: Fighter.Outcome, position: Vector3) -> (),
	stop: () -> (),
}

type Playing = { track: AnimationTrack?, token: number }

local function rootOf(character: Model): BasePart?
	local root = character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

-- The point on the floor under a character, facing its way: where move effects are authored.
local function feet(root: BasePart): CFrame
	local humanoid = if root.Parent then root.Parent:FindFirstChildOfClass("Humanoid") else nil
	local height = root.Size.Y / 2 + (if humanoid then humanoid.HipHeight else 2)
	return root.CFrame * CFrame.new(0, -height, 0)
end

local function new(moves: { [string]: Fighter.Move }, openers: { [string]: string }, show: Presentation, rules: Fighter.Rules?): CombatClient
	local localPlayer = Players.LocalPlayer
	local mine = Fighter.new(moves, openers, os.clock, rules)
	local playing: { [Model]: Playing } = {}

	local function isMine(character: Model): boolean
		return localPlayer.Character == character
	end

	local function start(attacker: Model, move: Fighter.Move, skip: number)
		local root = rootOf(attacker)
		if not root or skip >= move.length then
			return
		end
		local known = playing[attacker]
		local entry: Playing = known or { track = nil, token = 0 }
		if not known then
			playing[attacker] = entry
			attacker.Destroying:Once(function()
				playing[attacker] = nil
			end)
		end
		entry.token += 1
		local token = entry.token
		entry.track = show.clip(attacker, move.clip, skip)

		local function at(seconds: number, action: (late: number) -> ())
			local delay = seconds - skip
			if delay <= 0 then
				action(-delay)
			else
				task.delay(delay, function()
					if entry.token == token and root:IsDescendantOf(workspace) then
						action(0)
					end
				end)
			end
		end

		for _, effect in move.effects do
			at(effect.at, function(late: number)
				local offset = effect.offset
				local place = if offset then CFrame.new(offset[1], offset[2], offset[3]) else CFrame.identity
				show.effect(effect.name, feet(root) * place, late)
			end)
		end
		local lunge = move.lunge
		if lunge and isMine(attacker) then
			at(lunge.startAt, function(late: number)
				local seconds = lunge.endAt - lunge.startAt - late
				if seconds > 0 then
					slide(root, root.CFrame.LookVector, lunge.distance, seconds)
				end
			end)
		end
	end

	local function freeze(track: AnimationTrack?, seconds: number)
		if track and track.IsPlaying and track.Speed > 0 then
			local speed = track.Speed
			track:AdjustSpeed(0)
			task.delay(seconds, function()
				if track.IsPlaying then
					track:AdjustSpeed(speed)
				end
			end)
		end
	end

	-- An interrupted swing stops at once, and its later effects never play.
	local function cutShort(character: Model)
		local entry = playing[character]
		if entry then
			entry.token += 1
			if entry.track then
				entry.track:Stop(0.05)
			end
			entry.track = nil
		end
	end

	local buffered = RunService.Heartbeat:Connect(function()
		local swing = mine.update()
		local character = localPlayer.Character
		if swing and character then
			start(character, swing.move, 0)
		end
	end)

	return {
		press = function(input: string): boolean
			local swing = mine.press(input)
			local character = localPlayer.Character
			if swing and character then
				start(character, swing.move, 0)
			end
			return swing ~= nil
		end,

		setBlocking = function(held: boolean)
			mine.setBlocking(held)
		end,

		onSwing = function(attacker: Model, name: string, castTime: number)
			local move = moves[name]
			if move and not isMine(attacker) then -- ours already started on the press
				start(attacker, move, math.max(0, workspace:GetServerTimeNow() - castTime))
			end
		end,

		onLanded = function(attacker: Model, victim: Model, name: string, outcome: Fighter.Outcome, position: Vector3)
			local move = moves[name]
			local attackerRoot, victimRoot = rootOf(attacker), rootOf(victim)
			if not move or not attackerRoot or not victimRoot then
				return
			end
			if outcome.result == "hit" or outcome.result == "guardBroken" then
				cutShort(victim)
			elseif outcome.result == "parried" then
				cutShort(attacker)
			end
			local entry = playing[attacker]
			freeze(if entry then entry.track else nil, move.hitStop)

			if outcome.result == "hit" and move.reaction ~= "" then
				local reaction = show.clip(victim, move.reaction, 0)
				freeze(reaction, move.hitStop)
			end
			if move.hitEffect ~= "" and outcome.result ~= "parried" then
				local toward = CFrame.lookAt(position, position + attackerRoot.CFrame.LookVector)
				-- Effects are authored from the ground; the spark sits 3 studs above it.
				show.effect(move.hitEffect, toward * CFrame.new(0, -3, 0), 0)
			end
			if isMine(attacker) or isMine(victim) then
				show.shake(move.shake * (if outcome.result == "hit" then 1 else 0.5))
			end

			if isMine(victim) then
				if outcome.result == "hit" or outcome.result == "guardBroken" then
					mine.stagger(outcome.stun) -- keep the prediction honest: no swinging while stunned
				end
				if outcome.result ~= "parried" then
					slide(victimRoot, victimRoot.Position - attackerRoot.Position, move.push * (if outcome.result == "blocked" then 0.5 else 1), 0.18)
				end
			elseif isMine(attacker) and outcome.result == "parried" then
				mine.stagger(outcome.stun)
			end
			if show.feedback then
				show.feedback(outcome.result, victim, outcome.damage, outcome.combo)
			end
		end,

		stop = function()
			buffered:Disconnect()
			table.clear(playing)
		end,
	}
end

return table.freeze({ new = new })
