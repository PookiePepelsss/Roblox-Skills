--!strict
-- Two-server and rejoin races for SessionStore, against the in-memory MockDataStore.
local MockDataStore = require("./MockDataStore")
local SessionStore = require("./SessionStore")
local TestKit = require("./TestKit")
local describe, it, expect = TestKit.describe, TestKit.it, TestKit.expect

type World = { store: any, sessions: SessionStore.SessionStore, clock: { time: number } }

local function newWorld(options: any?): World
	local store = MockDataStore.new(options)
	local clock = { time = 1000 }
	local sessions = SessionStore.new({
		store = store :: any,
		lockSeconds = 300,
		attempts = 3,
		now = function(): number
			return clock.time
		end,
		wait = function() end,
	})
	return { store = store, sessions = sessions, clock = clock }
end

describe("SessionStore", function()
	it("gives a new player no data and takes the lock", function()
		local world = newWorld()
		local outcome, data = world.sessions.acquire("P", "A")
		expect(outcome).toBe("ok")
		expect(data).toBeNil()
		expect(world.store.data.P.lock.token).toBe("A")
	end)

	it("round-trips data through release and a new session", function()
		local world = newWorld()
		world.sessions.acquire("P", "A")
		expect(world.sessions.save("P", "A", { coins = 5 }, true)).toBe("ok")
		local outcome, data = world.sessions.acquire("P", "B")
		expect(outcome).toBe("ok")
		expect((data :: any).coins).toBe(5)
	end)

	it("refuses a second session while the first is live", function()
		local world = newWorld()
		world.sessions.acquire("P", "A")
		expect((world.sessions.acquire("P", "B"))).toBe("locked")
		expect(world.store.data.P.lock.token).toBe("A")
	end)

	it("makes a rejoin on the same server wait for the old session's save", function()
		-- The dupe this prevents: the rejoin loads pre-save data while the old save is in flight.
		local world = newWorld()
		world.sessions.acquire("P", "server1:first")
		expect((world.sessions.acquire("P", "server1:second"))).toBe("locked")
		world.sessions.save("P", "server1:first", { coins = 0 }, true)
		local outcome, data = world.sessions.acquire("P", "server1:second")
		expect(outcome).toBe("ok")
		expect((data :: any).coins).toBe(0)
	end)

	it("takes over a stale lock", function()
		local world = newWorld()
		world.sessions.acquire("P", "A")
		world.clock.time += 301
		expect((world.sessions.acquire("P", "B"))).toBe("ok")
	end)

	it("never overwrites a session that took over", function()
		local world = newWorld()
		world.sessions.acquire("P", "A")
		world.clock.time += 301
		world.sessions.acquire("P", "B")
		expect(world.sessions.save("P", "A", { coins = 999 }, false)).toBe("lost")
		expect(world.store.data.P.data).toBeNil()
	end)

	it("never overwrites newer data after the other session already left", function()
		-- The lock is gone, but the record was written by a later session.
		local world = newWorld()
		world.sessions.acquire("P", "A")
		world.clock.time += 301
		world.sessions.acquire("P", "B")
		world.sessions.save("P", "B", { coins = 10 }, true)
		expect(world.sessions.save("P", "A", { coins = 999 }, true)).toBe("lost")
		expect(world.store.data.P.data.coins).toBe(10)
	end)

	it("refreshes the lock time on every save", function()
		local world = newWorld()
		world.sessions.acquire("P", "A")
		world.clock.time += 200
		world.sessions.save("P", "A", { coins = 1 }, false)
		world.clock.time += 200
		expect((world.sessions.acquire("P", "B"))).toBe("locked")
	end)

	it("retries transient failures and reports permanent ones", function()
		local world = newWorld()
		world.store:failNext(2)
		expect((world.sessions.acquire("P", "A"))).toBe("ok")
		world.store:failNext(3)
		expect(world.sessions.save("P", "A", { coins = 1 }, false)).toBe("failed")
	end)

	it("is correct when Roblox runs a transform twice", function()
		local world = newWorld({ repeatTransform = true })
		expect((world.sessions.acquire("P", "A"))).toBe("ok")
		expect(world.sessions.save("P", "A", { coins = 3 }, true)).toBe("ok")
		expect(world.store.data.P.lock).toBeNil()
	end)

	it("only lets the owner unlock", function()
		local world = newWorld()
		world.sessions.acquire("P", "A")
		world.sessions.unlock("P", "B")
		expect(world.store.data.P.lock.token).toBe("A")
		world.sessions.unlock("P", "A")
		expect(world.store.data.P.lock).toBeNil()
	end)

	it("keeps record fields it does not know about", function()
		local world = newWorld()
		world.store.data.P = { data = { coins = 1 }, tag = "keep" }
		world.sessions.acquire("P", "A")
		world.sessions.save("P", "A", { coins = 2 }, true)
		expect(world.store.data.P.tag).toBe("keep")
	end)
end)

if TestKit.run().failed > 0 then
	error("SessionStore tests failed")
end
