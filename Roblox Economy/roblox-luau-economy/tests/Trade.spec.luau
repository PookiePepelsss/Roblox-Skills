--!strict
-- Trade state machine: scams, double offers, escrow, expiry. Players are plain tables here.
local Ledger = require("./Ledger")
local TestKit = require("./TestKit")
local Trade = require("./Trade")
local describe, it, expect = TestKit.describe, TestKit.it, TestKit.expect

local limits: Ledger.Limits = { maxBalance = 1e9, maxStack = 999, keepApplied = 100, keepRecent = 20 }
local nextId = 0

type Setup = { a: any, b: any, wallets: { [any]: Ledger.Wallet }, trade: any }

local function setup(lifetime: number?): Setup
	nextId += 1
	local a, b = { name = "a" } :: any, { name = "b" } :: any
	local walletA, walletB = Ledger.newWallet(), Ledger.newWallet()
	Ledger.apply(walletA, "seed", { reason = "seed", balances = { Coins = 100 }, addItems = { Ledger.newItem("Sword", "seed", `sword{nextId}`) } }, limits)
	Ledger.apply(walletB, "seed", { reason = "seed", balances = { Coins = 500 } }, limits)
	local trade = Trade.open(a, b, lifetime or 60, `trade{nextId}`)
	return { a = a, b = b, wallets = { [a] = walletA, [b] = walletB }, trade = trade :: any }
end

local function offer(coins: number?, items: { string }?): any
	return { balances = if coins then { Coins = coins } else {}, stacks = {}, items = items or {} }
end

describe("Trade", function()
	it("moves both sides exactly once", function()
		local s = setup()
		local sword = next(s.wallets[s.a].items) :: string
		expect((Trade.setOffer(s.trade, s.a, offer(nil, { sword }), s.wallets[s.a]))).toBe(true)
		expect((Trade.setOffer(s.trade, s.b, offer(200), s.wallets[s.b]))).toBe(true)
		expect(Trade.accept(s.trade, s.a, s.trade.revision, s.wallets, limits)).toBe("waiting")
		expect(Trade.accept(s.trade, s.b, s.trade.revision, s.wallets, limits)).toBe("committed")
		expect(s.wallets[s.a].balances.Coins).toBe(300)
		expect(s.wallets[s.b].balances.Coins).toBe(300)
		expect(s.wallets[s.a].items[sword]).toBeNil()
		expect(s.wallets[s.b].items[sword]).toBeTruthy()
		expect(Trade.accept(s.trade, s.b, s.trade.revision, s.wallets, limits)).toBe("trade not open")
	end)

	it("refuses an accept for an offer the player has not seen", function()
		local s = setup()
		local sword = next(s.wallets[s.a].items) :: string
		Trade.setOffer(s.trade, s.a, offer(nil, { sword }), s.wallets[s.a])
		Trade.setOffer(s.trade, s.b, offer(200), s.wallets[s.b])
		local seen = s.trade.revision
		-- The scam: take the sword back and accept, just before the victim's click arrives.
		Trade.setOffer(s.trade, s.a, offer(1), s.wallets[s.a])
		Trade.accept(s.trade, s.a, s.trade.revision, s.wallets, limits)
		expect(Trade.accept(s.trade, s.b, seen, s.wallets, limits)).toBe("offer changed")
		expect(s.wallets[s.b].balances.Coins).toBe(500)
		Trade.cancel(s.trade)
	end)

	it("allows one open trade per player", function()
		local s = setup()
		local third = { name = "c" } :: any
		local second, reason = Trade.open(s.a, third, 60, "other")
		expect(second).toBeNil()
		expect(reason).toBe("a player is already trading")
		Trade.cancel(s.trade)
		local later = Trade.open(s.a, third, 60, "other2")
		expect(later).toBeTruthy()
		Trade.cancel(later :: any)
	end)

	it("fails safely when the coins were spent after the offer", function()
		local s = setup()
		Trade.setOffer(s.trade, s.b, offer(500), s.wallets[s.b])
		Ledger.apply(s.wallets[s.b], "shop", { reason = "shop", balances = { Coins = -400 } }, limits)
		Trade.accept(s.trade, s.a, s.trade.revision, s.wallets, limits)
		expect(Trade.accept(s.trade, s.b, s.trade.revision, s.wallets, limits)).toBe("insufficient Coins")
		expect(s.wallets[s.a].balances.Coins).toBe(100)
		expect(s.wallets[s.b].balances.Coins).toBe(100)
	end)

	it("rejects offers of things not owned, negative, or fractional", function()
		local s = setup()
		expect((Trade.setOffer(s.trade, s.a, offer(101), s.wallets[s.a]))).toBe(false)
		expect((Trade.setOffer(s.trade, s.a, offer(-5), s.wallets[s.a]))).toBe(false)
		expect((Trade.setOffer(s.trade, s.a, offer(0.5), s.wallets[s.a]))).toBe(false)
		expect((Trade.setOffer(s.trade, s.a, offer(0 / 0), s.wallets[s.a]))).toBe(false)
		expect((Trade.setOffer(s.trade, s.a, offer(nil, { "nope" }), s.wallets[s.a]))).toBe(false)
		Trade.cancel(s.trade)
	end)

	it("cancels when it expires and frees both players", function()
		local s = setup(-1)
		Trade.sweep()
		expect(s.trade.state).toBe("cancelled")
		local again = Trade.open(s.a, s.b, 60, "again")
		expect(again).toBeTruthy()
		Trade.cancel(again :: any)
	end)

	it("cancels when a player leaves", function()
		local s = setup()
		Trade.onPlayerLeft(s.trade, s.a)
		expect(s.trade.state).toBe("cancelled")
	end)
end)

local result = TestKit.run()
assert(result.failed == 0, `{result.failed} Trade tests failed`)
