--!strict
-- Session-locked records on one DataStore key, with every dependency injected so the locking
-- rules can be unit-tested. PlayerData.luau wires it to Roblox.
--
-- The lock holds a token that is unique per session, not per server: a player who leaves and
-- rejoins the same server gets a new token, so the old session's save and the new load can
-- never both believe they own the record.

export type Lock = { token: string, time: number }
export type Record = { data: { [string]: any }?, lock: Lock?, [string]: any }

export type Store = {
	UpdateAsync: (self: any, key: string, transform: (old: any) -> any) -> any,
}

export type Config = {
	store: Store,
	lockSeconds: number, -- a lock older than this belongs to a dead server
	attempts: number, -- tries per request
	now: () -> number, -- os.time in production
	wait: (seconds: number) -> (), -- task.wait in production
}

export type Outcome = "ok" | "locked" | "lost" | "failed"

export type SessionStore = {
	-- Takes the lock and returns the stored data (nil for a new player).
	acquire: (key: string, token: string) -> (Outcome, { [string]: any }?),
	-- Writes data only while `token` still owns the record. "lost" means another session took
	-- over: stop using this session's data.
	save: (key: string, token: string, data: { [string]: any }, release: boolean) -> Outcome,
	-- Gives the lock back without writing data (load abandoned, data unreadable).
	unlock: (key: string, token: string) -> (),
}

local function new(config: Config): SessionStore
	local store = config.store

	local function retry(operation: () -> ()): boolean
		for attempt = 1, config.attempts do
			local ok, err = pcall(operation)
			if ok then
				return true
			end
			warn(`[SessionStore] attempt {attempt}/{config.attempts} failed: {err}`)
			if attempt < config.attempts then
				config.wait(math.min(2 ^ attempt, 30) + math.random())
			end
		end
		return false
	end

	local function acquire(key: string, token: string): (Outcome, { [string]: any }?)
		local blocked = false
		local data: { [string]: any }? = nil
		local ok = retry(function()
			store:UpdateAsync(key, function(old: Record?): Record?
				-- Transforms can run more than once: set every flag on every run.
				blocked = false
				data = nil
				local now = config.now()
				local lock = if old then old.lock else nil
				if lock and lock.token ~= token and now - lock.time < config.lockSeconds then
					blocked = true
					return nil -- cancels the write; the other session's record is untouched
				end
				local record: Record = old or {}
				record.lock = { token = token, time = now }
				data = record.data
				return record
			end)
		end)
		if not ok then
			return "failed", nil
		end
		return if blocked then "locked" else "ok", data
	end

	local function save(key: string, token: string, data: { [string]: any }, release: boolean): Outcome
		local lost = false
		local ok = retry(function()
			store:UpdateAsync(key, function(old: Record?): Record?
				lost = false
				local lock = if old then old.lock else nil
				-- No lock is as bad as someone else's: another session may have loaded, saved,
				-- and left since ours expired, and its data is newer than ours.
				if not old or not lock or lock.token ~= token then
					lost = true
					return nil
				end
				old.data = data
				old.lock = if release then nil else { token = token, time = config.now() }
				return old
			end)
		end)
		if not ok then
			return "failed"
		end
		return if lost then "lost" else "ok"
	end

	local function unlock(key: string, token: string)
		retry(function()
			store:UpdateAsync(key, function(old: Record?): Record?
				local lock = if old then old.lock else nil
				if not old or not lock or lock.token ~= token then
					return nil
				end
				old.lock = nil
				return old
			end)
		end)
	end

	return { acquire = acquire, save = save, unlock = unlock }
end

return table.freeze({ new = new })
