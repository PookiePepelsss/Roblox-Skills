--!strict
-- The only way balances and items change. Server-only.
-- A change is validated in full, then applied in one synchronous block (no yields),
-- and recorded by transaction id so a retried transaction is a no-op.

local HttpService = game:GetService("HttpService")

export type ItemRecord = {
	id: string, -- GUID; ownership moves, the id never repeats
	kind: string, -- catalog key, e.g. "Sword"
	createdAt: number, -- os.time()
	origin: string, -- transaction type that created it, for audits
}

export type Wallet = {
	balances: { [string]: number }, -- currency -> amount
	stacks: { [string]: number }, -- stackable kind -> count
	items: { [string]: ItemRecord }, -- unique items by id
	applied: { [string]: number }, -- transaction id -> os.time() when applied
	recent: { { id: string, at: number, reason: string } }, -- bounded history for audits
}

export type Change = {
	reason: string, -- transaction type: "shop:Sword", "trade", "receipt", "reward:daily"
	balances: { [string]: number }?, -- integer deltas
	stacks: { [string]: number }?, -- integer deltas
	addItems: { ItemRecord }?,
	removeItems: { string }?, -- item ids
}

export type Limits = {
	maxBalance: number,
	maxStack: number,
	keepApplied: number, -- how many transaction ids to remember (receipts need a long memory)
	keepRecent: number,
}

local function isWholeNumber(value: number): boolean
	return value == value and value % 1 == 0 and math.abs(value) < 2 ^ 52
end

local function newWallet(): Wallet
	return { balances = {}, stacks = {}, items = {}, applied = {}, recent = {} }
end

local function newItem(kind: string, origin: string): ItemRecord
	return { id = HttpService:GenerateGUID(false), kind = kind, createdAt = os.time(), origin = origin }
end

-- Checks the whole change against the wallet without modifying anything.
local function validate(wallet: Wallet, change: Change, limits: Limits): (boolean, string?)
	for currency, delta in change.balances or {} do
		if not isWholeNumber(delta) then
			return false, `bad delta for {currency}`
		end
		local result = (wallet.balances[currency] or 0) + delta
		if result < 0 then
			return false, `insufficient {currency}`
		end
		if result > limits.maxBalance then
			return false, `{currency} over limit`
		end
	end
	for kind, delta in change.stacks or {} do
		if not isWholeNumber(delta) then
			return false, `bad delta for {kind}`
		end
		local result = (wallet.stacks[kind] or 0) + delta
		if result < 0 then
			return false, `not enough {kind}`
		end
		if result > limits.maxStack then
			return false, `{kind} over limit`
		end
	end
	local removing: { [string]: boolean } = {}
	for _, itemId in change.removeItems or {} do
		if wallet.items[itemId] == nil or removing[itemId] then
			return false, "item not owned"
		end
		removing[itemId] = true
	end
	local adding: { [string]: boolean } = {}
	for _, item in change.addItems or {} do
		if wallet.items[item.id] ~= nil and not removing[item.id] then
			return false, "item id already present"
		end
		if adding[item.id] then
			return false, "duplicate item id in change"
		end
		adding[item.id] = true
	end
	return true, nil
end

local function forget(wallet: Wallet, limits: Limits)
	local recent = wallet.recent
	local excess = #recent - limits.keepRecent
	if excess > 0 then
		local count = #recent
		table.move(recent, excess + 1, count, 1) -- shift once instead of removing from the front repeatedly
		for index = count - excess + 1, count do
			recent[index] = nil
		end
	end
	local count = 0
	local oldestId: string? = nil
	local oldestAt = math.huge
	for id, at in wallet.applied do
		count += 1
		if at < oldestAt then
			oldestAt, oldestId = at, id
		end
	end
	if count > limits.keepApplied and oldestId then
		wallet.applied[oldestId] = nil
	end
end

-- Must not yield between validate and the end of the write: nothing here yields.
local function commit(wallet: Wallet, transactionId: string, change: Change, limits: Limits)
	for currency, delta in change.balances or {} do
		wallet.balances[currency] = (wallet.balances[currency] or 0) + delta
	end
	for kind, delta in change.stacks or {} do
		local result = (wallet.stacks[kind] or 0) + delta
		wallet.stacks[kind] = if result == 0 then nil else result
	end
	for _, itemId in change.removeItems or {} do
		wallet.items[itemId] = nil
	end
	for _, item in change.addItems or {} do
		wallet.items[item.id] = table.clone(item)
	end
	local now = os.time()
	wallet.applied[transactionId] = now
	wallet.recent[#wallet.recent + 1] = { id = transactionId, at = now, reason = change.reason }
	forget(wallet, limits)
end

-- Returns ok plus a reason. A transaction id that was already applied returns true, "duplicate".
local function apply(wallet: Wallet, transactionId: string, change: Change, limits: Limits): (boolean, string?)
	if wallet.applied[transactionId] then
		return true, "duplicate"
	end
	local ok, reason = validate(wallet, change, limits)
	if not ok then
		return false, reason
	end
	commit(wallet, transactionId, change, limits)
	return true, nil
end

-- Two wallets change together or not at all (trades, gifts). Both are validated before either changes.
local function applyPair(
	first: Wallet,
	firstChange: Change,
	second: Wallet,
	secondChange: Change,
	transactionId: string,
	limits: Limits
): (boolean, string?)
	assert(first ~= second, "applyPair needs two different wallets")
	local firstDone = first.applied[transactionId] ~= nil
	local secondDone = second.applied[transactionId] ~= nil
	if firstDone and secondDone then
		return true, "duplicate"
	end
	if firstDone ~= secondDone then
		return false, "half-applied transaction: investigate before retrying"
	end
	local ok, reason = validate(first, firstChange, limits)
	if not ok then
		return false, reason
	end
	ok, reason = validate(second, secondChange, limits)
	if not ok then
		return false, reason
	end
	commit(first, transactionId, firstChange, limits)
	commit(second, transactionId, secondChange, limits)
	return true, nil
end

return table.freeze({
	newWallet = newWallet,
	newItem = newItem,
	validate = validate,
	apply = apply,
	applyPair = applyPair,
})
