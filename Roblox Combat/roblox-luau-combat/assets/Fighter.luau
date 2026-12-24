--!strict
-- One character's combat state: combos, input buffering, blocking, parries, guard break, stun,
-- and the rules that stop infinite combos. No Roblox calls and an injected clock, so every rule
-- is unit-tested. The server owns the real one; clients may run a copy for instant feedback.

export type MoveEffect = { at: number, name: string, offset: { number }? }

export type Move = {
	name: string,
	clip: string,
	activeFrom: number,
	activeTo: number,
	cancel: number, -- the next move, a block, or a dash may start from here
	length: number,
	boxSize: Vector3,
	boxOffset: Vector3,
	damage: number,
	stun: number,
	push: number, -- studs the victim is moved
	hitStop: number,
	blockStun: number,
	guardDamage: number,
	unblockable: boolean,
	lunge: { startAt: number, endAt: number, distance: number }?,
	effects: { MoveEffect },
	hitEffect: string,
	reaction: string,
	shake: number,
	next: { [string]: string }, -- input -> follow-up move
}

export type Rules = {
	buffer: number, -- a press this long before it is allowed still counts
	chainWindow: number, -- after a move ends, how long its follow-ups stay available
	parryWindow: number, -- a block raised this recently parries
	parryCooldown: number, -- tapping block repeatedly does not keep parrying
	parryStun: number, -- what the attacker suffers
	guardMax: number,
	guardRegen: number, -- per second, after guardDelay without being hit
	guardDelay: number,
	guardBreakStun: number,
	comboScale: number, -- each further hit of one combo is multiplied by this again
	comboMinimum: number, -- but never below this share of its damage
	maxStunned: number, -- seconds of unbroken stun before the victim is let go
	escapeTime: number, -- invulnerable for this long after that
}

export type Outcome = {
	result: "hit" | "blocked" | "parried" | "guardBroken" | "immune",
	damage: number,
	stun: number, -- on the victim; for "parried", on the attacker
	combo: number, -- hits in this combo so far
}

export type Swing = { move: Move, id: number }

export type Fighter = {
	press: (input: string) -> Swing?, -- the swing to start now, or nil (it may be buffered)
	update: () -> Swing?, -- call every frame or tick: starts a buffered swing when allowed
	isCurrent: (id: number) -> boolean, -- false once that swing was interrupted or finished
	setBlocking: (blocking: boolean) -> (),
	receive: (move: Move, fromBehind: boolean) -> Outcome,
	stagger: (seconds: number) -> (), -- parried, grabbed, or hit by the environment
	state: () -> "free" | "attacking" | "blocking" | "stunned",
	guard: () -> number,
	reset: () -> (),
}

local defaults: Rules = table.freeze({
	buffer = 0.25,
	chainWindow = 0.35,
	parryWindow = 0.18,
	parryCooldown = 0.6,
	parryStun = 0.9,
	guardMax = 100,
	guardRegen = 25,
	guardDelay = 1.5,
	guardBreakStun = 1.4,
	comboScale = 0.85,
	comboMinimum = 0.35,
	maxStunned = 3,
	escapeTime = 0.8,
})

local function new(moves: { [string]: Move }, openers: { [string]: string }, clock: () -> number, rules: Rules?): Fighter
	local rule = rules or defaults

	local current: Move? = nil
	local startedAt = -math.huge
	local swingId = 0
	local buffered: { input: string, at: number }? = nil

	local wantsBlock = false
	local blockRaisedAt = -math.huge
	local lastParryTry = -math.huge
	local guard = rule.guardMax
	local guardHitAt = -math.huge
	local guardUpdatedAt = clock()
	local guardStunUntil = -math.huge -- after blocking a hit: stuck in block for a moment

	local stunnedUntil = -math.huge
	local stunnedSince = 0
	local immuneUntil = -math.huge
	local comboHits = 0

	local function isStunned(now: number): boolean
		return now < stunnedUntil
	end

	local function canAct(now: number): boolean
		return not isStunned(now) and (current == nil or now - startedAt >= (current :: Move).cancel)
	end

	local function isBlocking(now: number): boolean
		return (wantsBlock or now < guardStunUntil) and canAct(now)
	end

	local function refreshGuard(now: number)
		local from = math.max(guardUpdatedAt, guardHitAt + rule.guardDelay)
		if now > from then
			guard = math.min(rule.guardMax, guard + (now - from) * rule.guardRegen)
		end
		guardUpdatedAt = now
	end

	-- The follow-up while a combo is still open, otherwise the opener for this button.
	local function choose(input: string, now: number): Move?
		local previous = current
		if previous and now - startedAt <= previous.length + rule.chainWindow then
			local follow = previous.next[input]
			if follow then
				return moves[follow]
			end
			-- The combo ended here: restarting it must wait for the full recovery, or the last
			-- hit's stun would loop into the first forever.
			if now - startedAt < previous.length then
				return nil
			end
		end
		local opener = openers[input]
		return if opener then moves[opener] else nil
	end

	local function begin(move: Move, now: number): Swing
		current = move
		startedAt = now
		swingId += 1
		buffered = nil
		return { move = move, id = swingId }
	end

	local function interrupt()
		current = nil
		buffered = nil
		swingId += 1
	end

	local function stun(seconds: number, now: number)
		interrupt()
		if not isStunned(now) then
			stunnedSince = now
			comboHits = 0
		end
		stunnedUntil = math.max(stunnedUntil, now + seconds)
	end

	local function try(input: string, now: number): Swing?
		if wantsBlock or now < guardStunUntil or not canAct(now) then
			return nil
		end
		local move = choose(input, now)
		return if move then begin(move, now) else nil
	end

	return {
		press = function(input: string): Swing?
			local now = clock()
			local swing = try(input, now)
			if not swing then
				buffered = { input = input, at = now }
			end
			return swing
		end,

		update = function(): Swing?
			local waiting = buffered
			if not waiting then
				return nil
			end
			local now = clock()
			if now - waiting.at > rule.buffer then
				buffered = nil
				return nil
			end
			return try(waiting.input, now)
		end,

		isCurrent = function(id: number): boolean
			return id == swingId and current ~= nil and clock() - startedAt < (current :: Move).length
		end,

		setBlocking = function(blocking: boolean)
			local now = clock()
			if blocking and not wantsBlock then
				-- Only a fresh, unhurried raise can parry.
				blockRaisedAt = if now - lastParryTry >= rule.parryCooldown then now else -math.huge
				lastParryTry = now
			end
			wantsBlock = blocking
		end,

		receive = function(move: Move, fromBehind: boolean): Outcome
			local now = clock()
			if now < immuneUntil then
				return { result = "immune", damage = 0, stun = 0, combo = 0 }
			end
			refreshGuard(now)

			if isBlocking(now) and not fromBehind and not move.unblockable then
				if now - blockRaisedAt <= rule.parryWindow then
					return { result = "parried", damage = 0, stun = rule.parryStun, combo = 0 }
				end
				guard -= move.guardDamage
				guardHitAt = now
				if guard > 0 then
					guardStunUntil = now + move.blockStun
					return { result = "blocked", damage = 0, stun = move.blockStun, combo = 0 }
				end
				guard = rule.guardMax
				guardStunUntil = -math.huge
				stun(rule.guardBreakStun, now)
				return { result = "guardBroken", damage = 0, stun = rule.guardBreakStun, combo = 0 }
			end

			stun(move.stun, now)
			comboHits += 1
			local share = math.max(rule.comboMinimum, rule.comboScale ^ (comboHits - 1))
			local allowed = stunnedSince + rule.maxStunned
			if stunnedUntil >= allowed then
				stunnedUntil = allowed
				immuneUntil = allowed + rule.escapeTime
			end
			return { result = "hit", damage = move.damage * share, stun = math.max(0, stunnedUntil - now), combo = comboHits }
		end,

		stagger = function(seconds: number)
			stun(seconds, clock())
		end,

		state = function(): "free" | "attacking" | "blocking" | "stunned"
			local now = clock()
			if isStunned(now) then
				return "stunned"
			elseif isBlocking(now) then
				return "blocking"
			elseif current and now - startedAt < (current :: Move).length then
				return "attacking"
			end
			return "free"
		end,

		guard = function(): number
			refreshGuard(clock())
			return guard
		end,

		reset = function()
			interrupt()
			wantsBlock = false
			guard = rule.guardMax
			stunnedUntil = -math.huge
			immuneUntil = -math.huge
			guardStunUntil = -math.huge
			comboHits = 0
		end,
	}
end

return table.freeze({ new = new, defaults = defaults })
