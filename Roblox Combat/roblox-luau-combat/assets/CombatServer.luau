--!strict
-- Runs combat on the server: decides which move starts, when its hitbox is live, who it hits,
-- and what that does. Clients only send a button name and whether block is held.
-- Works the same for players and NPCs: anything with a Humanoid can be registered.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Fighter = require(script.Parent.Fighter)
local Hitbox = require(script.Parent.Hitbox)
local slide = require(script.Parent.Slide)

export type Events = {
	-- Tell clients a move began (send castTime so late clients can catch up).
	swing: (attacker: Model, move: string, castTime: number) -> (),
	-- Tell clients how a hit landed. `position` is where to play the spark.
	landed: (attacker: Model, victim: Model, move: string, outcome: Fighter.Outcome, position: Vector3) -> (),
	-- Teams, safe zones, spawn protection. Return false to ignore a target.
	canHit: ((attacker: Model, victim: Model) -> boolean)?,
}

export type CombatServer = {
	register: (character: Model) -> (), -- on CharacterAdded, and for each NPC
	press: (character: Model, input: string) -> (),
	block: (character: Model, held: boolean) -> (),
	fighter: (character: Model) -> Fighter.Fighter?,
	stop: () -> (),
}

type Entry = { fighter: Fighter.Fighter, humanoid: Humanoid, root: BasePart, died: RBXScriptConnection, gone: RBXScriptConnection }

local function new(moves: { [string]: Fighter.Move }, openers: { [string]: string }, events: Events, rules: Fighter.Rules?): CombatServer
	local entries: { [Model]: Entry } = {}

	local function remove(character: Model)
		local entry = entries[character]
		if entry then
			entries[character] = nil
			entry.died:Disconnect()
			entry.gone:Disconnect()
		end
	end

	local function isBehind(attacker: BasePart, victim: BasePart): boolean
		local toAttacker = (attacker.Position - victim.Position) * Vector3.new(1, 0, 1)
		return toAttacker.Magnitude > 0.1 and victim.CFrame.LookVector:Dot(toAttacker.Unit) < -0.2
	end

	-- Player characters are moved by their own client (see CombatClient); NPCs from here.
	local function push(attacker: BasePart, victim: Model, victimRoot: BasePart, studs: number)
		if Players:GetPlayerFromCharacter(victim) == nil then
			slide(victimRoot, victimRoot.Position - attacker.Position, studs, 0.18)
		end
	end

	local function onContact(attacker: Model, entry: Entry, move: Fighter.Move, victim: Model, humanoid: Humanoid)
		local target = entries[victim]
		if not target then
			return
		end
		local outcome = target.fighter.receive(move, isBehind(entry.root, target.root))
		if outcome.result == "immune" then
			return
		elseif outcome.result == "parried" then
			entry.fighter.stagger(outcome.stun)
		elseif outcome.damage > 0 then
			humanoid:TakeDamage(outcome.damage)
		end
		if outcome.result == "hit" or outcome.result == "blocked" then
			push(entry.root, victim, target.root, move.push * (if outcome.result == "blocked" then 0.5 else 1))
		end
		local position = target.root.Position:Lerp(entry.root.Position, 0.25)
		events.landed(attacker, victim, move.name, outcome, position)
	end

	-- Runs in its own thread; checks after each wait that this swing is still the current one.
	local function run(character: Model, entry: Entry, swing: Fighter.Swing)
		local move = swing.move
		events.swing(character, move.name, workspace:GetServerTimeNow())
		local lunge = move.lunge
		if lunge and Players:GetPlayerFromCharacter(character) == nil then
			task.delay(lunge.startAt, function()
				if entry.fighter.isCurrent(swing.id) then
					slide(entry.root, entry.root.CFrame.LookVector, lunge.distance, lunge.endAt - lunge.startAt)
				end
			end)
		end
		task.wait(move.activeFrom)
		if entries[character] ~= entry or not entry.fighter.isCurrent(swing.id) then
			return -- hit, parried, or gone before the blade got there
		end
		Hitbox.sweep(character, {
			size = move.boxSize,
			offset = CFrame.new(move.boxOffset),
			seconds = move.activeTo - move.activeFrom,
			samples = math.max(3, math.round((move.activeTo - move.activeFrom) * 40)),
			canHit = function(victim: Model): boolean
				if not entry.fighter.isCurrent(swing.id) or entries[victim] == nil then
					return false
				end
				return events.canHit == nil or events.canHit(character, victim)
			end,
		}, function(victim: Model, humanoid: Humanoid)
			onContact(character, entry, move, victim, humanoid)
		end)
	end

	-- One loop for every fighter: buffered presses start on the first tick they are allowed.
	local heartbeat = RunService.Heartbeat:Connect(function()
		for character, entry in entries do
			local swing = entry.fighter.update()
			if swing then
				task.spawn(run, character, entry, swing)
			end
		end
	end)

	return {
		register = function(character: Model)
			remove(character)
			local humanoid = character:FindFirstChildOfClass("Humanoid") or character:WaitForChild("Humanoid", 10)
			local root = character:WaitForChild("HumanoidRootPart", 10)
			if not humanoid or not humanoid:IsA("Humanoid") or not root or not root:IsA("BasePart") then
				return
			end
			if not character:IsDescendantOf(workspace) then
				return -- left while we were waiting
			end
			entries[character] = {
				fighter = Fighter.new(moves, openers, os.clock, rules),
				humanoid = humanoid,
				root = root,
				died = humanoid.Died:Connect(function()
					remove(character)
				end),
				gone = character.Destroying:Connect(function()
					remove(character)
				end),
			}
		end,
		press = function(character: Model, input: string)
			local entry = entries[character]
			local swing = if entry then entry.fighter.press(input) else nil
			if entry and swing then
				task.spawn(run, character, entry, swing)
			end
		end,
		block = function(character: Model, held: boolean)
			local entry = entries[character]
			if entry then
				entry.fighter.setBlocking(held)
			end
		end,
		fighter = function(character: Model): Fighter.Fighter?
			local entry = entries[character]
			return if entry then entry.fighter else nil
		end,
		stop = function()
			heartbeat:Disconnect()
			for character in table.clone(entries) do
				remove(character)
			end
		end,
	}
end

return table.freeze({ new = new })
