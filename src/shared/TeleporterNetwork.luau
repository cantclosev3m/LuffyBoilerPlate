local Shared = script.Parent
local Network = require(Shared.Network)

-- Server → Client: push state to a specific player
local StateUpdate = Network.Event("Teleporter.StateUpdate", function(data)
	assert(type(data) == "table", "Expected table for state data")
	return data
end)

-- Client → Server: player selects a party size (1–4)
local SelectPartySize = Network.Event("Teleporter.SelectPartySize", function(size)
	assert(type(size) == "number", "Expected number for party size")
	return size
end)

-- Client → Server: player manually leaves the queue (no payload)
local LeaveQueue = Network.Event("Teleporter.LeaveQueue", function() end)

-- Client → Server: player wants to leave the current place and go back to the Lobby
-- (no payload). Not part of the party-queue flow above - just a direct one-way teleport.
local ReturnToLobby = Network.Event("Teleporter.ReturnToLobby", function() end)

return {
	StateUpdate = StateUpdate,
	SelectPartySize = SelectPartySize,
	LeaveQueue = LeaveQueue,
	ReturnToLobby = ReturnToLobby,
}
