--!strict
-- PlayerDataService — manages session-locked player data documents via DocumentService.
-- Lives in server-shared so both the lobby and game server can access player data.
--
-- Usage:
--   PlayerDataService.get(player)              -- SaveData? (nil until loaded)
--   PlayerDataService.update(player, fn)       -- mutate cache; fn must return a new table
--   PlayerDataService.save(player)             -- force DataStore write (yields)
--   PlayerDataService.snapshot(player)         -- in-memory snapshot; returns snapId
--   PlayerDataService.rollback(player, id?)    -- restore snapshot; no auto-save
--   PlayerDataService.listSnapshots(player)    -- { "snapId @ HH:MM:SS" }
--   PlayerDataService.readExternal(userId)     -- read any player's data by UserId (yields)
--   PlayerDataService.getDebugFields(player)   -- debug field list for inspector panels
--
-- Hooks (register before Init / at require time):
--   PlayerDataService.reflectToValue("Coins", "IntValue", "leaderstats")
--   PlayerDataService.onPlayerDataLoaded(function(player) end)
--   PlayerDataService.onDocumentOpened(function(player, changed: RBXScriptSignal) end)
--   PlayerDataService.onDocumentClosed(function(player) end)
local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Shared = ReplicatedStorage.Shared
local RunContext = require(Shared.RunContext)
local Schema = require(Shared.PlayerData.Schema)
local PDNetwork = require(Shared.PlayerData.Network)
local DocumentService = require(ServerStorage.ServerPackages.documentservice)

type SaveData = Schema.SaveData
type DebugField = { Name: string, Value: string, Category: string?, UpdateMode: string? }

local STORE_NAME = if RunContext.IsStudio then "PlayerData_Studio" else "PlayerData"

-- ── Reflector system ─────────────────────────────────────────────────────────

type ReflectorConfig = {
	field: string,
	class: string,
	folder: string,
	name: string,
}

type PlayerReflector = {
	obj: Instance,
	field: string,
	last: any,
}

local reflectorConfigs: { ReflectorConfig } = {}
local playerReflectors: { [Player]: { PlayerReflector } } = {}

local function setupReflectors(player: Player, data: SaveData)
	if #reflectorConfigs == 0 then return end
	local perPlayer: { PlayerReflector } = {}
	for _, config in reflectorConfigs do
		local folder: Folder
		local existingFolder = player:FindFirstChild(config.folder)
		if existingFolder and existingFolder:IsA("Folder") then
			folder = existingFolder :: Folder
		else
			folder = Instance.new("Folder")
			folder.Name = config.folder
			folder.Parent = player
		end
		local obj: Instance
		local existingObj = folder:FindFirstChild(config.name)
		if existingObj then
			obj = existingObj
		else
			local newObj = Instance.new(config.class :: any) :: Instance
			newObj.Name = config.name
			obj = newObj
		end
		local val = (data :: any)[config.field]
		;(obj :: any).Value = val
		obj.Parent = folder
		table.insert(perPlayer, { obj = obj, field = config.field, last = val })
	end
	playerReflectors[player] = perPlayer
end

local function updateReflectors(player: Player, data: SaveData)
	local perPlayer = playerReflectors[player]
	if not perPlayer then return end
	for _, r in perPlayer do
		local newVal = (data :: any)[r.field]
		if r.last ~= newVal then
			r.last = newVal
			;(r.obj :: any).Value = newVal
		end
	end
end

-- ── Core state ───────────────────────────────────────────────────────────────

local store: any
local readOnlyStore: any
local documents: { [Player]: any } = {}
local changedBindable: { [Player]: BindableEvent } = {}
local snapshots: { [Player]: { { id: string, data: SaveData, ts: number } } } = {}
local loadedCallbacks: { (player: Player) -> () } = {}
local openedCallbacks: { (player: Player, changed: RBXScriptSignal) -> () } = {}
local closedCallbacks: { (player: Player) -> () } = {}

local PlayerDataService = {}

-- ── Document lifecycle ───────────────────────────────────────────────────────

local function openDocument(player: Player)
	local key = "Player_" .. player.UserId
	local doc = store:GetDocument(key)

	local result = doc:Open()
	if not result.success and result.reason == "SessionLockedError" then
		warn("[PlayerDataService] Stealing session lock for", player.Name)
		doc:Steal()
		result = doc:Open()
	end

	if not player:IsDescendantOf(game) then
		if result.success then task.spawn(function() doc:Close() end) end
		return
	end

	if not result.success then
		warn("[PlayerDataService] Failed to open document for", player.Name, ":", result.reason)
		player:Kick("Failed to load your data (" .. tostring(result.reason) .. "). Please rejoin.")
		return
	end

	documents[player] = doc
	setupReflectors(player, doc:GetCache())

	local bindable = Instance.new("BindableEvent")
	changedBindable[player] = bindable

	doc:GetCacheChangedSignal():Connect(function(newData: SaveData)
		updateReflectors(player, newData)
		PDNetwork.DataUpdate:Server():Fire(player, newData)
		bindable:Fire()
	end)

	PDNetwork.DataInit:Server():Fire(player, doc:GetCache())

	for _, cb in loadedCallbacks do task.spawn(cb, player) end
	for _, cb in openedCallbacks do task.spawn(cb, player, bindable.Event) end
end

local function closeDocument(player: Player)
	local doc = documents[player]
	if not doc then return end

	for _, cb in closedCallbacks do task.spawn(cb, player) end

	documents[player] = nil
	snapshots[player] = nil
	playerReflectors[player] = nil

	local bindable = changedBindable[player]
	if bindable then
		changedBindable[player] = nil
		bindable:Destroy()
	end

	local result = doc:Close()
	if not result.success then
		warn("[PlayerDataService] Close failed for", player.Name, ":", result.reason)
	end
end

-- ── Bootstrap ────────────────────────────────────────────────────────────────

local initialized = false

function PlayerDataService.Init()
	if initialized then return end
	initialized = true

	local ds = DataStoreService:GetDataStore(STORE_NAME) :: any
	store = DocumentService.DocumentStore.new({
		dataStore = ds,
		check = Schema.check,
		default = Schema.default,
		migrations = Schema.migrations,
		lockSessions = true,
	})
	readOnlyStore = DocumentService.DocumentStore.new({
		dataStore = ds,
		check = Schema.check,
		default = Schema.default,
		migrations = Schema.migrations,
		lockSessions = false,
	})

	Players.PlayerAdded:Connect(function(player) task.spawn(openDocument, player) end)
	Players.PlayerRemoving:Connect(function(player) task.spawn(closeDocument, player) end)
	for _, player in Players:GetPlayers() do task.spawn(openDocument, player) end
end

function PlayerDataService.Start() end

-- ── Public API ───────────────────────────────────────────────────────────────

-- Mirror a schema field to a ValueObject on the Player. Call before Init().
--   PlayerDataService.reflectToValue("Coins", "IntValue", "leaderstats")
--   → player.leaderstats.Coins (IntValue), kept in sync with the cache
--   → "leaderstats" folder shows in the Roblox leaderboard UI
--   → client listens: player.leaderstats.Coins:GetPropertyChangedSignal("Value")
function PlayerDataService.reflectToValue(field: string, class: string, folder: string?, name: string?)
	table.insert(reflectorConfigs, {
		field = field,
		class = class,
		folder = folder or "leaderstats",
		name = name or field,
	})
end

-- Fired once after each player's document opens. Callback receives (player).
function PlayerDataService.onPlayerDataLoaded(callback: (player: Player) -> ())
	table.insert(loadedCallbacks, callback)
end

-- Fired once after each player's document opens. Callback receives (player, changed).
-- `changed` fires whenever the cache is updated — use it to drive live debug panels.
function PlayerDataService.onDocumentOpened(callback: (player: Player, changed: RBXScriptSignal) -> ())
	table.insert(openedCallbacks, callback)
end

-- Fired just before a player's document closes (on PlayerRemoving).
function PlayerDataService.onDocumentClosed(callback: (player: Player) -> ())
	table.insert(closedCallbacks, callback)
end

-- Returns debug fields for the player's current data (for inspector panels).
-- Includes reflected ValueObject info. Returns nil if data is not loaded.
function PlayerDataService.getDebugFields(player: Player): { DebugField }?
	local doc = documents[player]
	if not doc then return nil end
	local data = doc:GetCache()

	local passCount = 0
	for _ in data.OwnedPasses do passCount += 1 end
	local purchaseCount = 0
	for _ in data.Purchases do purchaseCount += 1 end
	local ownedClassCount = 0
	for _ in data.OwnedClasses do ownedClassCount += 1 end

	local fields: { DebugField } = {
		{ Name = "Coins",         Value = tostring(data.Coins),         Category = "Wallet",       UpdateMode = "continuous" },
		{ Name = "Passes",        Value = tostring(passCount),          Category = "Marketplace" },
		{ Name = "Purchases",     Value = tostring(purchaseCount),      Category = "Marketplace" },
		{ Name = "EquippedClass", Value = data.EquippedClass,           Category = "Classes" },
		{ Name = "OwnedClasses",  Value = tostring(ownedClassCount),    Category = "Classes" },
	}
	for _, config in reflectorConfigs do
		table.insert(fields, {
			Name  = config.folder .. "." .. config.name,
			Value = tostring((data :: any)[config.field]),
			Category = "ValueObjects",
			UpdateMode = "continuous",
		})
	end
	return fields
end

-- Current cached SaveData, or nil if not yet loaded.
function PlayerDataService.get(player: Player): SaveData?
	local doc = documents[player]
	return if doc then doc:GetCache() else nil
end

-- Mutate the cache. fn receives the frozen cache and must return a new table.
-- Cache-only; DocumentService autosave + Close handle DataStore persistence.
function PlayerDataService.update(player: Player, fn: (data: SaveData) -> SaveData)
	local doc = documents[player]
	if not doc then
		warn("[PlayerDataService] update: no open document for", player.Name)
		return
	end
	doc:SetCache(fn(doc:GetCache()))
end

-- Force an immediate DataStore write. Yields. Returns true on success.
function PlayerDataService.save(player: Player): boolean
	local doc = documents[player]
	if not doc then return false end
	local result = doc:Save()
	if not result.success then
		warn("[PlayerDataService] save failed for", player.Name, ":", result.reason)
	end
	return result.success
end

-- Take an in-memory snapshot of the current cache. Returns the snapshot ID.
function PlayerDataService.snapshot(player: Player): string?
	local doc = documents[player]
	if not doc then return nil end
	local data = doc:GetCache()
	local id = "snap_" .. string.format("%.0f", os.clock() * 1000)
	if not snapshots[player] then snapshots[player] = {} end
	table.insert(snapshots[player], {
		id = id,
		ts = os.time(),
		data = {
			Coins = data.Coins,
			Purchases = table.clone(data.Purchases),
			OwnedPasses = table.clone(data.OwnedPasses),
			EquippedClass = data.EquippedClass,
			OwnedClasses = table.clone(data.OwnedClasses),
		},
	})
	return id
end

-- Roll back to a named snapshot, or the most recent one if snapshotId is nil.
-- Returns (success, snapId | errorMessage). Does NOT auto-save.
function PlayerDataService.rollback(player: Player, snapshotId: string?): (boolean, string)
	local doc = documents[player]
	if not doc then return false, "No open document" end
	local snaps = snapshots[player]
	if not snaps or #snaps == 0 then return false, "No snapshots available" end
	local snap
	if snapshotId then
		for _, s in snaps do
			if s.id == snapshotId then snap = s; break end
		end
		if not snap then return false, 'Snapshot "' .. snapshotId .. '" not found' end
	else
		snap = snaps[#snaps]
	end
	doc:SetCache(snap.data)
	return true, snap.id
end

-- Human-readable snapshot list, newest last.
function PlayerDataService.listSnapshots(player: Player): { string }
	local snaps = snapshots[player]
	if not snaps then return {} end
	local result = {}
	for _, s in snaps do
		table.insert(result, s.id .. " @ " .. os.date("%H:%M:%S", s.ts))
	end
	return result
end

-- Read any player's data by UserId without touching their session.
-- Returns the live cache if they're in this server; otherwise opens read-only from DataStore.
-- Yields. Returns nil on failure.
function PlayerDataService.readExternal(userId: number): SaveData?
	for player, doc in documents do
		if player.UserId == userId then return doc:GetCache() end
	end
	local key = "Player_" .. userId
	local doc = readOnlyStore:GetDocument(key)
	local result = doc:Open()
	if not result.success then
		warn("[PlayerDataService] readExternal failed for UserId", userId, ":", result.reason)
		return nil
	end
	local data = doc:GetCache()
	task.spawn(function() doc:Close() end)
	return data
end

return PlayerDataService
