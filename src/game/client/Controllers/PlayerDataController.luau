--!strict
-- PlayerDataController — client-side player data cache.
-- The server pushes full data on load (DataInit) and after every server-side update (DataUpdate).
-- All reads are local and synchronous; writes must go through the server.
--
-- Usage:
--   local data = PlayerDataController.get()        -- nil until data arrives from server
--   local data = PlayerDataController.await()      -- yields until loaded, then returns data
--   PlayerDataController.Changed:Connect(function(newData) ... end)
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local PDNetwork = require(Shared.PlayerData.Network)
local Schema = require(Shared.PlayerData.Schema)

export type SaveData = Schema.SaveData

local currentData: SaveData? = nil
local isLoaded = false
local changedEvent = Instance.new("BindableEvent")

local PlayerDataController = {}

-- Fires with the new SaveData on every server push (DataInit + DataUpdate).
PlayerDataController.Changed = changedEvent.Event

-- Returns the current cached data, or nil if not yet received from the server.
function PlayerDataController.get(): SaveData?
	return currentData
end

-- Yields until the server sends the initial data, then returns it.
function PlayerDataController.await(): SaveData
	while not isLoaded do task.wait() end
	return currentData :: SaveData
end

function PlayerDataController.Init()
	PDNetwork.DataInit:Client():On(function(data: any)
		currentData = data :: SaveData
		isLoaded = true
		changedEvent:Fire(currentData)
	end)

	PDNetwork.DataUpdate:Client():On(function(data: any)
		currentData = data :: SaveData
		changedEvent:Fire(currentData)
	end)
end

function PlayerDataController.Start() end

return PlayerDataController
