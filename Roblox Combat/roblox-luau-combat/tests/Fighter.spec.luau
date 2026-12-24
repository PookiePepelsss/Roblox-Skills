--!strict
-- Combat rules without Roblox: Vector3 fields are unused here, so plain stand-ins are fine.
local Fighter = require("./Fighter")
local TestKit = require("./TestKit")
local describe, it, expect = TestKit.describe, TestKit.it, TestKit.expect

local function move(name: string, overrides: { [string]: any }?): Fighter.Move
	local base: { [string]: any } = {
		name = name,
		clip = name,
		activeFrom = 0.2,
		activeTo = 0.3,
		cancel = 0.4,
		length = 0.7,
		boxSize = 0,
		boxOffset = 0,
		damage = 10,
		stun = 0.5,
		push = 1,
		hitStop = 0.05,
		blockStun = 0.1,
		guardDamage = 40,
		unblockable = false,
		effects = {},
		hitEffect = "",
		reaction = "",
		shake = 0,
		next = {},
	}
	for key, value in overrides or {} do
		base[key] = value
	end
	return base :: any
end

local moves = {
	One = move("One", { next = { Light = "Two", Heavy = "Slam" } }),
	Two = move("Two"),
	Slam = move("Slam", { unblockable = true }),
}

local function setup()
	local clock = { time = 100 }
	local fighter = Fighter.new(moves, { Light = "One", Heavy = "Slam" }, function(): number
		return clock.time
	end)
	return fighter, clock
end

local function nameOf(swing: Fighter.Swing?): string?
	return if swing then swing.move.name else nil
end

describe("combos", function()
	it("starts the opener and refuses to restart it by mashing", function()
		local fighter = setup()
		expect(nameOf(fighter.press("Light"))).toBe("One")
		expect(fighter.press("Light")).toBeNil()
		expect(fighter.state()).toBe("attacking")
	end)

	it("buffers an early press and starts it exactly when allowed", function()
		local fighter, clock = setup()
		fighter.press("Light")
		clock.time += 0.25
		expect(fighter.press("Light")).toBeNil()
		clock.time += 0.1
		expect(fighter.update()).toBeNil()
		clock.time += 0.06
		expect(nameOf(fighter.update())).toBe("Two")
		expect(fighter.update()).toBeNil()
	end)

	it("forgets a press that came too early", function()
		local fighter, clock = setup()
		fighter.press("Light")
		clock.time += 0.05
		fighter.press("Light")
		clock.time += 0.4
		expect(fighter.update()).toBeNil()
	end)

	it("branches on the button and resets after a pause", function()
		local fighter, clock = setup()
		fighter.press("Light")
		clock.time += 0.45
		expect(nameOf(fighter.press("Heavy"))).toBe("Slam")
		clock.time += 5
		expect(nameOf(fighter.press("Light"))).toBe("One")
	end)

	it("makes a finished combo wait out its full recovery", function()
		local fighter, clock = setup()
		fighter.press("Light")
		clock.time += 0.45
		fighter.press("Light")
		clock.time += 0.45 -- past Two's cancel time, but Two has no follow-up
		expect(fighter.press("Light")).toBeNil()
		clock.time += 0.3
		expect(nameOf(fighter.press("Light"))).toBe("One")
	end)
end)

describe("being hit", function()
	it("interrupts the swing, so its hitbox must not land", function()
		local fighter = setup()
		local swing = fighter.press("Light") :: Fighter.Swing
		expect(fighter.isCurrent(swing.id)).toBe(true)
		local outcome = fighter.receive(moves.One, false)
		expect(outcome.result).toBe("hit")
		expect(fighter.isCurrent(swing.id)).toBe(false)
		expect(fighter.state()).toBe("stunned")
		expect(fighter.press("Light")).toBeNil()
	end)

	it("scales damage within one combo and starts over in the next", function()
		local fighter, clock = setup()
		expect(fighter.receive(moves.One, false).damage).toBeNear(10)
		clock.time += 0.3
		local second = fighter.receive(moves.One, false)
		expect(second.damage).toBeNear(8.5)
		expect(second.combo).toBe(2)
		clock.time += 2
		expect(fighter.receive(moves.One, false).damage).toBeNear(10)
	end)

	it("lets the victim go after too long, with time to escape", function()
		local fighter, clock = setup()
		local immune = false
		local stunnedFor = 0
		for _ = 1, 40 do
			local outcome = fighter.receive(moves.One, false)
			if outcome.result == "immune" then
				immune = true
				break
			end
			clock.time += 0.2
			stunnedFor += 0.2
		end
		expect(immune).toBe(true)
		expect(stunnedFor <= 3.4).toBe(true)
	end)
end)

describe("defending", function()
	it("blocks from the front, not from behind", function()
		local fighter, clock = setup()
		fighter.setBlocking(true)
		clock.time += 0.5
		expect(fighter.receive(moves.One, false).result).toBe("blocked")
		expect(fighter.receive(moves.One, true).result).toBe("hit")
	end)

	it("cannot block an unblockable move", function()
		local fighter, clock = setup()
		fighter.setBlocking(true)
		clock.time += 0.5
		expect(fighter.receive(moves.Slam, false).result).toBe("hit")
	end)

	it("parries on a fresh raise, but not by tapping block", function()
		local fighter, clock = setup()
		fighter.setBlocking(true)
		clock.time += 0.1
		expect(fighter.receive(moves.One, false).result).toBe("parried")
		fighter.setBlocking(false)
		clock.time += 0.05
		fighter.setBlocking(true)
		clock.time += 0.05
		expect(fighter.receive(moves.One, false).result).toBe("blocked")
	end)

	it("breaks the guard, then refills it", function()
		local fighter, clock = setup()
		fighter.setBlocking(true)
		clock.time += 0.5
		fighter.receive(moves.One, false)
		fighter.receive(moves.One, false)
		expect(fighter.guard()).toBeNear(20)
		expect(fighter.receive(moves.One, false).result).toBe("guardBroken")
		expect(fighter.state()).toBe("stunned")
		expect(fighter.guard()).toBeNear(100)
	end)

	it("regenerates guard only after a pause", function()
		local fighter, clock = setup()
		fighter.setBlocking(true)
		clock.time += 0.5
		fighter.receive(moves.One, false)
		clock.time += 1.5
		expect(fighter.guard()).toBeNear(60)
		clock.time += 1
		expect(fighter.guard()).toBeNear(85)
	end)

	it("holds the blocker for the block stun, even after letting go", function()
		local fighter, clock = setup()
		fighter.setBlocking(true)
		clock.time += 0.5
		fighter.receive(moves.One, false)
		fighter.setBlocking(false)
		expect(fighter.press("Light")).toBeNil()
		expect(fighter.state()).toBe("blocking")
		clock.time += 0.11
		expect(nameOf(fighter.update())).toBe("One")
	end)

	it("cannot attack while holding block, nor block mid-swing", function()
		local fighter, clock = setup()
		fighter.setBlocking(true)
		clock.time += 0.5
		expect(fighter.press("Light")).toBeNil()
		fighter.setBlocking(false)
		clock.time += 1
		fighter.press("Light")
		fighter.setBlocking(true)
		clock.time += 0.1
		expect(fighter.receive(moves.One, false).result).toBe("hit")
	end)
end)

local result = TestKit.run()
assert(result.failed == 0, `{result.failed} Fighter tests failed`)
