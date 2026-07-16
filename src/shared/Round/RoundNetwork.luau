--!strict
local Network = require(game.ReplicatedStorage.Shared.Network)

local RoundNetwork = {}

-- Server → Client: one-shot event notifications
RoundNetwork.EventStarted = Network.Event("Round.EventStarted", function(eventId)
	assert(type(eventId) == "string", "string expected")
	return eventId
end)

RoundNetwork.EventEnded = Network.Event("Round.EventEnded", function(eventId)
	assert(type(eventId) == "string", "string expected")
	return eventId
end)

RoundNetwork.DayResults = Network.Event("Round.DayResults", function(results)
	assert(type(results) == "table", "table expected")
	return results
end)

RoundNetwork.DayProgression = Network.Event("Round.DayProgression", function(progression)
	assert(type(progression) == "table", "table expected")
	return progression
end)

RoundNetwork.GateResult = Network.Event("Round.GateResult", function(result)
	assert(type(result) == "table", "table expected")
	return result
end)

RoundNetwork.JailResult = Network.Event("Round.JailResult", function(result)
	assert(type(result) == "table", "table expected")
	return result
end)

-- Client → Server: player signals that the active event is resolved
RoundNetwork.EventCompleteRequest = Network.Event("Round.EventComplete", function()
	return
end)

return RoundNetwork
