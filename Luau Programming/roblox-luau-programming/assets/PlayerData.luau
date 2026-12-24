--!strict
-- Player saving and loading on SessionStore: load once, hold in memory, autosave, save on leave
-- and shutdown, idempotent receipts. Server-only (ServerScriptService).
--
-- Edit three things for your game: the PlayerData type with newTemplate(), migrations, isValid().

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")

local SessionStore = require(script.Parent.SessionStore)

export type PlayerData = {
	schemaVersion: number,
	coins: number,
	inventory: { [string]: number },
	receipts: { [string]: number },
}

export type ReceiptInfo = {
	PurchaseId: string,
	PlayerId: number,
	ProductId: number,
}

type Session = {
	key: string,
	token: string,
	data: PlayerData,
	loaded: boolean,
	saving: boolean,
	autosave: thread?,
}

local store = SessionStore.new({
	store = DataStoreService:GetDataStore("PlayerData_v1") :: any,
	lockSeconds = 300,
	attempts = 5,
	now = function(): number
		return os.time()
	end,
	wait = function(seconds: number)
		task.wait(seconds)
	end,
})
local sessions: { [Player]: Session } = {}
local loadedEvent = Instance.new("BindableEvent")

-- migrations[n]: version n to n + 1
local migrations: { [number]: (data: { [string]: any }) -> () } = {
	[1] = function(data)
		data.coins = data.gold or 0
		data.gold = nil
	end,
}

local function latestVersion(): number
	return #migrations + 1
end

local function newTemplate(): PlayerData
	return {
		schemaVersion = latestVersion(),
		coins = 0,
		inventory = {},
		receipts = {},
	}
end

local function deepCopy(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local copy: { [any]: any } = {}
	for key, inner in value do
		copy[key] = deepCopy(inner)
	end
	return copy
end

-- Fills in fields added since the player last saved; keeps unknown fields.
local function reconcile(target: { [any]: any }, template: { [any]: any })
	for key, defaultValue in template do
		local current = target[key]
		if current == nil then
			target[key] = deepCopy(defaultValue)
		elseif type(defaultValue) == "table" and type(current) == "table" then
			reconcile(current, defaultValue)
		end
	end
end

local function migrate(data: { [string]: any }): boolean
	local version = data.schemaVersion
	if type(version) ~= "number" or version < 1 or version > latestVersion() then
		return false -- unknown or newer than this server understands: do not touch it
	end
	while version < latestVersion() do
		migrations[version](data)
		version += 1
		data.schemaVersion = version
	end
	return true
end

local function isValid(data: PlayerData): boolean
	local coins: any = data.coins
	if type(coins) ~= "number" or coins ~= coins or coins < 0 or coins > 1e12 then
		return false
	end
	if type(data.inventory) ~= "table" or type(data.receipts) ~= "table" then
		return false
	end
	for itemId: any, count: any in data.inventory do
		if type(itemId) ~= "string" or type(count) ~= "number" or count ~= count or count < 0 or count > 1e6 then
			return false
		end
	end
	return true
end

local function write(player: Player, session: Session, release: boolean): boolean
	if not session.loaded then
		return false
	end
	if not isValid(session.data) then
		warn(`[PlayerData] refusing to save invalid data for {session.key}`)
		if release then
			store.unlock(session.key, session.token)
		end
		return false
	end
	-- An in-flight save and the final save must not interleave. No signal exists for "request
	-- finished", so wait on the flag (short, bounded by request time).
	while session.saving do
		task.wait(0.1)
	end
	session.saving = true
	local outcome = store.save(session.key, session.token, deepCopy(session.data), release)
	session.saving = false

	if outcome == "lost" and not release then
		-- Another server owns this player now. Nothing earned here can be saved, so stop.
		session.loaded = false
		player:Kick("Your data was opened on another server. Please rejoin.")
	end
	return outcome == "ok"
end

local function releaseSession(player: Player)
	local session = sessions[player]
	if not session then
		return
	end
	sessions[player] = nil
	local autosave = session.autosave
	if autosave and autosave ~= coroutine.running() then
		-- Let a save that is already in flight finish; cancelling it would leave `saving` set.
		while session.saving do
			task.wait(0.1)
		end
		task.cancel(autosave)
	end
	write(player, session, true)
end

local function startAutosave(player: Player, session: Session)
	session.autosave = task.spawn(function()
		task.wait(math.random(10, 60)) -- stagger so servers do not save in lockstep
		while sessions[player] == session and session.loaded do
			write(player, session, false)
			task.wait(120 + math.random(0, 30))
		end
	end)
end

local function reject(player: Player, session: Session, message: string)
	sessions[player] = nil
	store.unlock(session.key, session.token)
	player:Kick(message)
end

local function onPlayerAdded(player: Player)
	if sessions[player] then
		return
	end
	local key = `Player_{player.UserId}`
	-- Reserve the slot before any yield so a duplicate event cannot start a second load.
	local session: Session = {
		key = key,
		token = `{game.JobId}:{HttpService:GenerateGUID(false)}`,
		data = newTemplate(),
		loaded = false,
		saving = false,
		autosave = nil,
	}
	sessions[player] = session

	local outcome, stored = store.acquire(key, session.token)
	for _ = 1, 6 do
		if outcome ~= "locked" or sessions[player] ~= session then
			break
		end
		task.wait(4) -- the previous session is usually about to release
		outcome, stored = store.acquire(key, session.token)
	end

	if sessions[player] ~= session then
		-- Left during the load; the lock may have been taken after PlayerRemoving ran.
		if outcome == "ok" then
			store.unlock(key, session.token)
		end
		return
	end
	if outcome ~= "ok" then
		sessions[player] = nil
		player:Kick("Could not load your data. Please rejoin in a minute.")
		return
	end

	local data: any = stored or newTemplate()
	if not migrate(data) then
		reject(player, session, "Your data could not be read. Please contact support.")
		return
	end
	reconcile(data, newTemplate() :: any)
	if not isValid(data) then
		reject(player, session, "Your data could not be read. Please contact support.")
		return
	end

	session.data = data
	session.loaded = true
	startAutosave(player, session)
	loadedEvent:Fire(player, data)
end

local PlayerData = {}

-- Nil until loaded. Read it each time you need it; do not keep the table across yields.
function PlayerData.get(player: Player): PlayerData?
	local session = sessions[player]
	return if session and session.loaded then session.data else nil
end

-- Saves now (after a trade or another change that must not be lost). Yields.
function PlayerData.saveNow(player: Player): boolean
	local session = sessions[player]
	return if session then write(player, session, false) else false
end

-- `grant` must not yield: the grant and the receipt entry then land together, and the single
-- write below persists both in one UpdateAsync.
function PlayerData.processReceipt(
	info: ReceiptInfo,
	grant: (player: Player, data: PlayerData, productId: number) -> boolean
): Enum.ProductPurchaseDecision
	local notYet = Enum.ProductPurchaseDecision.NotProcessedYet
	local player = Players:GetPlayerByUserId(info.PlayerId)
	local session = if player then sessions[player] else nil
	if not player or not session or not session.loaded then
		return notYet
	end
	if session.data.receipts[info.PurchaseId] == nil then
		if not grant(player, session.data, info.ProductId) then
			return notYet
		end
		session.data.receipts[info.PurchaseId] = os.time()
	end
	-- A retry after a failed write finds the receipt in memory and only re-attempts the save.
	return if write(player, session, false) then Enum.ProductPurchaseDecision.PurchaseGranted else notYet
end

function PlayerData.start()
	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(releaseSession)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end

	game:BindToClose(function()
		local pending = 0
		for player in table.clone(sessions) do
			pending += 1
			task.spawn(function()
				releaseSession(player)
				pending -= 1
			end)
		end
		local deadline = os.clock() + 25 -- BindToClose gives up at 30 s
		while pending > 0 and os.clock() < deadline do
			task.wait(0.1)
		end
	end)
end

PlayerData.loaded = loadedEvent.Event

return table.freeze(PlayerData)
