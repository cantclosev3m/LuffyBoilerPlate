--!strict
-- DataVersioningService — exposes Roblox DataStore versioning for PlayerData.
-- Lives in server-shared so both lobby and game server can version/restore data.
--
-- Roblox creates at most one versioned backup per key per UTC hour (first write wins).
-- Versions expire 30 days after being superseded; the latest version never expires.
--
-- Usage:
--   DataVersioningService.listVersions(userId)              -- list recent versions
--   DataVersioningService.getVersionData(userId, versionId) -- read SaveData from a version
--   DataVersioningService.writeBack(userId, versionData)    -- restore offline player
local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RunContext = require(ReplicatedStorage.Shared.RunContext)
local Schema = require(ReplicatedStorage.Shared.PlayerData.Schema)

type SaveData = Schema.SaveData

local STORE_NAME = if RunContext.IsStudio then "PlayerData_Studio" else "PlayerData"
local KEY_PREFIX = "Player_"

export type VersionInfo = {
	version: string,
	createdTime: number,
	isDeleted: boolean,
}

export type VersionData = {
	data: SaveData,
	schemaVersion: number,
}

local DataVersioningService = {}

local function store()
	return DataStoreService:GetDataStore(STORE_NAME)
end

local function playerKey(userId: number): string
	return KEY_PREFIX .. tostring(userId)
end

-- List DataStore versions for a player, newest first (up to `limit`, default 10).
-- Returns ({ VersionInfo }, errorMessage?)
function DataVersioningService.listVersions(userId: number, limit: number?): ({ VersionInfo }, string?)
	local ok, result = pcall(function()
		return store():ListVersionsAsync(playerKey(userId), Enum.SortDirection.Descending, nil, nil, limit or 10)
	end)
	if not ok then return {}, tostring(result) end

	local versions: { VersionInfo } = {}
	for _, item in (result :: DataStoreVersionPages):GetCurrentPage() do
		table.insert(versions, {
			version = item.Version,
			createdTime = math.floor(item.CreatedTime / 1000),
			isDeleted = item.IsDeleted,
		})
	end
	return versions, nil
end

-- Retrieve the SaveData stored in a specific version.
-- Returns (VersionData?, errorMessage?)
function DataVersioningService.getVersionData(userId: number, versionId: string): (VersionData?, string?)
	local ok, rawData = pcall(function()
		local data, _keyInfo = store():GetVersionAsync(playerKey(userId), versionId)
		return data
	end)
	if not ok then return nil, tostring(rawData) end
	if rawData == nil then return nil, "Version not found or deleted" end

	-- DocumentService envelope: { data, dataSchemaVersion, isLocked, sessionLockId, lockTimestamp }
	if type(rawData) ~= "table" or type((rawData :: any).data) ~= "table" then
		return nil, "Version data is malformed — not a DocumentService envelope"
	end

	local envelope = rawData :: any
	local valid, verified = Schema.check(envelope.data)
	if not valid then
		return nil, "Version data failed schema check — may be from an incompatible schema version"
	end

	return {
		data = verified,
		schemaVersion = if type(envelope.dataSchemaVersion) == "number" then envelope.dataSchemaVersion else 0,
	}, nil
end

-- Write SaveData directly to DataStore for an OFFLINE player.
-- Resets the session lock so DocumentService opens cleanly on next join.
-- WARNING: if the player is active in another server, that server will eventually overwrite this.
-- Returns (success, errorMessage)
function DataVersioningService.writeBack(userId: number, versionData: VersionData): (boolean, string)
	local ok, err = pcall(function()
		store():UpdateAsync(playerKey(userId), function(_current: any)
			return {
				data = versionData.data,
				dataSchemaVersion = versionData.schemaVersion,
				isLocked = false,
			}
		end)
	end)
	if not ok then return false, tostring(err) end
	return true, "ok"
end

local initialized = false
function DataVersioningService.Init()
	if initialized then return end
	initialized = true
end
function DataVersioningService.Start() end

return DataVersioningService
