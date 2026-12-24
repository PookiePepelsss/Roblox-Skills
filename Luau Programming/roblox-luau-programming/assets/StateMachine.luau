--!strict
-- Explicit states with allowed transitions, for combat, rounds, NPCs, and menus. Replaces piles
-- of booleans (isAttacking, isStunned, canMove) that can contradict each other.
-- Each state may start work and return a cleanup that runs when the state ends for any reason.

export type State = {
	to: { string }, -- states this one may change to
	enter: ((from: string?) -> (() -> ())?)?,
	after: { seconds: number, to: string }?, -- automatic change unless something else happens first
}

export type StateMachine = {
	get: () -> string,
	can: (state: string) -> boolean,
	change: (state: string) -> boolean, -- false (and nothing happens) when not allowed
	force: (state: string) -> (), -- death, round reset: skips the allowed list
	destroy: () -> (),
}

export type Scheduler = {
	delay: (seconds: number, callback: () -> ()) -> any,
	cancel: (handle: any) -> (),
}

local taskScheduler: Scheduler = {
	delay = function(seconds: number, callback: () -> ()): any
		return task.delay(seconds, callback)
	end,
	cancel = function(handle: any)
		if handle ~= coroutine.running() then
			task.cancel(handle)
		end
	end,
}

local function new(states: { [string]: State }, initial: string, scheduler: Scheduler?): StateMachine
	local schedule = scheduler or taskScheduler
	for name, state in states do
		for _, target in state.to do
			assert(states[target], `StateMachine: {name} leads to unknown state {target}`)
		end
		if state.after then
			assert(states[state.after.to], `StateMachine: {name} times out to unknown state {state.after.to}`)
		end
	end
	assert(states[initial], `StateMachine: unknown initial state {initial}`)

	local current = initial
	local cleanup: (() -> ())? = nil
	local timer: any = nil
	local visit = 0 -- identifies one stay in a state, so a late timer cannot act on the next
	local destroyed = false

	local enterState: (state: string, from: string?) -> ()

	local function leave()
		if timer ~= nil then
			schedule.cancel(timer)
			timer = nil
		end
		local finish = cleanup
		cleanup = nil
		if finish then
			finish()
		end
	end

	function enterState(state: string, from: string?)
		current = state
		visit += 1
		local thisVisit = visit
		local definition = states[state]
		local timeout = definition.after
		if timeout then
			timer = schedule.delay(timeout.seconds, function()
				if not destroyed and visit == thisVisit then
					timer = nil
					leave()
					enterState(timeout.to, state)
				end
			end)
		end
		if definition.enter then
			local finish = definition.enter(from)
			if visit == thisVisit then
				cleanup = finish
			elseif finish then
				finish() -- enter() already moved on to another state
			end
		end
	end

	local function can(state: string): boolean
		return not destroyed and table.find(states[current].to, state) ~= nil
	end

	local function force(state: string)
		assert(states[state], `StateMachine: unknown state {state}`)
		if destroyed then
			return
		end
		local from = current
		leave()
		enterState(state, from)
	end

	enterState(initial, nil)

	return {
		get = function(): string
			return current
		end,
		can = can,
		change = function(state: string): boolean
			if not can(state) then
				return false
			end
			force(state)
			return true
		end,
		force = force,
		destroy = function()
			if not destroyed then
				leave()
				destroyed = true
			end
		end,
	}
end

return table.freeze({ new = new })
