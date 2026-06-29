local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DebugNetwork = require(ReplicatedStorage.Shared.Debug.DebugNetwork)
local EntityRegistry = require(ReplicatedStorage.Shared.Debug.EntityRegistry)
local DebugInspectorService = require(game.ServerStorage.GameServer.Services.DebugInspectorService)

return function(context, target: string?)
	local player = context.Executor

	-- No target → click-to-inspect mode
	if not target or target == "" then
		DebugNetwork.ToClient:FireClient(player, { type = "EnterClickMode" })
		return "Click an entity in the world to inspect it"
	end

	local entity, name = EntityRegistry.find(target)
	if not entity or not name then
		return ('Could not find "%s". Try a player name, NPC name, or registered entity ID.'):format(target)
	end

	DebugInspectorService.openForPlayer(player, entity, name)
	return "Inspecting " .. name
end
