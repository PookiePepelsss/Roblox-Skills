# Trading

## In-server protocol (`assets/Trade.luau`)

1. Server opens a trade between two loaded players on the same server (never cross-server trades without the protocol below).
2. Each side sets an offer through a validated remote; the server checks ownership now and locks offered items in escrow (an item can be in one open trade).
3. Any offer change clears both acceptances. Show a short countdown on the client before accept is enabled (social-engineering guard; UX only).
4. On the second accept, the server re-validates both wallets and applies both sides with `Ledger.applyPair` in one block with no yield.
5. Leaving, disconnecting, or a failed re-validation cancels and releases locks.

## Persisting a committed trade

DataStores have no multi-key transactions, so two players' records cannot be written atomically. Pick by the value at stake:

**Standard (most games).** Both records live in session-locked memory, so the commit is already consistent in memory. Mark both sessions dirty and save both immediately in parallel. The only gap is a server crash between the two writes (milliseconds). Record the trade id in both records (`applied`) and in an audit log, so a half-saved trade is detectable (one record has the id, the other does not) and fixable by an admin tool.

**High value (limited items, real-money markets): two-phase commit.**

1. `UpdateAsync` each player's record to add `pendingTrades[tradeId] = { change, partnerId }`.
2. Write a journal key `Trade_<tradeId>` with `{ state = "committed" }` via `UpdateAsync`. This write is the commit point.
3. Apply both changes in memory (`Ledger.applyPair`) and save both records, removing the pending entry.
4. On every load: for each `pendingTrades` entry not in `applied`, read `Trade_<id>`. Committed: apply the stored change with `Ledger.apply` (idempotent by id). Missing: drop the pending entry (the trade never committed).

Every step is idempotent, so a crash at any point resolves to "both sides" or "neither side". It costs about five writes per trade; budget accordingly.

**One-way gifts** (no exchange): save the giver's removal before the receiver's gain. A crash between them loses the item (recoverable from the audit log) instead of duplicating it.

## Failure cases to test (hand to `roblox-luau-testing`)

- Offer an item, then trade it in a second trade: second offer rejected.
- Offer, the other side accepts, change offer: acceptances reset.
- Leave between accepts: trade cancelled, locks released.
- Item removed by another transaction after it was offered: commit re-validation fails, nothing changes.
- Same trade id applied twice: duplicate, no change.
- Crash simulation at each persistence step (two-phase): totals across both players unchanged.
