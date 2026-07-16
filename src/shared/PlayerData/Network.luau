--!strict
local Shared = game.ReplicatedStorage.Shared
local Network = require(Shared.Network)

-- Server → Client: full data pushed once when the document opens.
local DataInit = Network.Event("PlayerData.Init", function(data)
	assert(type(data) == "table", "table expected for PlayerData.Init")
	return data
end)

-- Server → Client: full data replacement pushed after every cache update.
local DataUpdate = Network.Event("PlayerData.Update", function(data)
	assert(type(data) == "table", "table expected for PlayerData.Update")
	return data
end)

return {
	DataInit = DataInit,
	DataUpdate = DataUpdate,
}
