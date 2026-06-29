--!strict
local Shared = script.Parent
local Network = require(Shared.Network)

-- Client → Server: player used a tool (primary action)
-- For tools that need richer networking (multiple events, typed data),
-- define a dedicated XxxNetwork module just like GunNetwork.
local Activate = Network.Event("Tool.Activate", function(toolName)
	assert(type(toolName) == "string", "string expected for toolName")
	return toolName
end)

return {
	Activate = Activate,
}
