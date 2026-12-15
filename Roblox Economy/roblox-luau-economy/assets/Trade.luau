--!strict
-- Server-side trade state machine with escrow locks.
-- Offers can change only while open; any change clears both acceptances; commit re-validates
-- ownership and applies both sides through Ledger.applyPair with no yield in between.

local HttpService = game:GetService("HttpService")

local Ledger = require(script.Parent.Ledger)

export type Offer = {
	balances: { [string]: number }, -- currency -> amount given (positive)
	stacks: { [string]: number }, -- kind -> count given (positive)
	items: { string }, -- unique item ids given
}

export type Trade = {
	id: string,
	players: { Player }, -- exactly two
	offers: { [Player]: Offer },
	accepted: { [Player]: boolean },
	state: "open" | "committed" | "cancelled",
}

-- Item id -> trade id. An item can sit in one open trade at a time.
local lockedItems: { [string]: string } = {}

local function emptyOffer(): Offer
	return { balances = {}, stacks = {}, items = {} }
end

local function releaseLocks(trade: Trade)
	for _, offer in trade.offers do
		for _, itemId in offer.items do
			if lockedItems[itemId] == trade.id then
				lockedItems[itemId] = nil
			end
		end
	end
end

local function open(first: Player, second: Player): Trade
	assert(first ~= second, "cannot trade with yourself")
	return {
		id = HttpService:GenerateGUID(false),
		players = { first, second },
		offers = { [first] = emptyOffer(), [second] = emptyOffer() },
		accepted = { [first] = false, [second] = false },
		state = "open",
	}
end

local function isPositiveWhole(value: number): boolean
	return value == value and value > 0 and value % 1 == 0 and value < 2 ^ 52
end

-- Replaces a player's offer after checking they own everything in it right now.
-- `offer` must already be schema-validated (types) by the network layer.
local function setOffer(trade: Trade, player: Player, offer: Offer, wallet: Ledger.Wallet): (boolean, string?)
	if trade.state ~= "open" or trade.offers[player] == nil then
		return false, "trade not open for this player"
	end
	for currency, amount in offer.balances do
		if not isPositiveWhole(amount) or (wallet.balances[currency] or 0) < amount then
			return false, "cannot offer that currency amount"
		end
	end
	for kind, count in offer.stacks do
		if not isPositiveWhole(count) or (wallet.stacks[kind] or 0) < count then
			return false, "cannot offer that many"
		end
	end
	local seen: { [string]: boolean } = {}
	for _, itemId in offer.items do
		if wallet.items[itemId] == nil or seen[itemId] then
			return false, "item not owned"
		end
		local holder = lockedItems[itemId]
		if holder ~= nil and holder ~= trade.id then
			return false, "item is in another trade"
		end
		seen[itemId] = true
	end
	-- Swap escrow locks: release the old offer's items, lock the new ones.
	for _, itemId in trade.offers[player].items do
		if lockedItems[itemId] == trade.id then
			lockedItems[itemId] = nil
		end
	end
	for _, itemId in offer.items do
		lockedItems[itemId] = trade.id
	end
	trade.offers[player] = offer
	for participant in trade.accepted do
		trade.accepted[participant] = false -- any change requires both to accept again
	end
	return true, nil
end

local function cancel(trade: Trade)
	if trade.state == "open" then
		trade.state = "cancelled"
		releaseLocks(trade)
	end
end

-- Builds one side's ledger change: lose what you offer, gain what the other side offers.
local function changeFor(give: Offer, receive: Offer, receiverItems: { Ledger.ItemRecord }): Ledger.Change
	local balances: { [string]: number } = {}
	for currency, amount in give.balances do
		balances[currency] = (balances[currency] or 0) - amount
	end
	for currency, amount in receive.balances do
		balances[currency] = (balances[currency] or 0) + amount
	end
	local stacks: { [string]: number } = {}
	for kind, count in give.stacks do
		stacks[kind] = (stacks[kind] or 0) - count
	end
	for kind, count in receive.stacks do
		stacks[kind] = (stacks[kind] or 0) + count
	end
	return {
		reason = "trade",
		balances = balances,
		stacks = stacks,
		removeItems = table.clone(give.items),
		addItems = receiverItems,
	}
end

-- Marks acceptance; when both have accepted, commits atomically in memory.
-- Returns "waiting", "committed", or a failure reason. The caller then persists (see trading.md).
local function accept(trade: Trade, player: Player, wallets: { [Player]: Ledger.Wallet }, limits: Ledger.Limits): string
	if trade.state ~= "open" or trade.accepted[player] == nil then
		return "trade not open"
	end
	trade.accepted[player] = true
	local first, second = trade.players[1], trade.players[2]
	if not (trade.accepted[first] and trade.accepted[second]) then
		return "waiting"
	end
	local firstWallet, secondWallet = wallets[first], wallets[second]
	if not firstWallet or not secondWallet then
		cancel(trade)
		return "player data not loaded"
	end
	local firstOffer, secondOffer = trade.offers[first], trade.offers[second]
	-- Item records travel with ownership; copy them before either side changes.
	local toSecond: { Ledger.ItemRecord } = {}
	for _, itemId in firstOffer.items do
		toSecond[#toSecond + 1] = firstWallet.items[itemId]
	end
	local toFirst: { Ledger.ItemRecord } = {}
	for _, itemId in secondOffer.items do
		toFirst[#toFirst + 1] = secondWallet.items[itemId]
	end
	local ok, reason = Ledger.applyPair(
		firstWallet,
		changeFor(firstOffer, secondOffer, toFirst),
		secondWallet,
		changeFor(secondOffer, firstOffer, toSecond),
		trade.id,
		limits
	)
	if not ok then
		cancel(trade)
		return reason or "trade failed"
	end
	trade.state = "committed"
	releaseLocks(trade)
	return "committed"
end

-- Call on PlayerRemoving for any open trade the player is in.
local function onPlayerLeft(trade: Trade, player: Player)
	if trade.offers[player] ~= nil then
		cancel(trade)
	end
end

return table.freeze({
	open = open,
	setOffer = setOffer,
	accept = accept,
	cancel = cancel,
	onPlayerLeft = onPlayerLeft,
})
