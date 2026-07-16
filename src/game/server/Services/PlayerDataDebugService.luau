--!strict
-- Wires PlayerDataService (server-shared) into the game server's debug inspector.
-- Game-server-only — the lobby does not have a debug inspector.
local ServerStorage = game:GetService("ServerStorage")

local PlayerDataService = require(ServerStorage.ServerShared.Services.PlayerDataService)
local DebugInspectorService = require(ServerStorage.Server.Services.DebugInspectorService)

PlayerDataService.onDocumentOpened(function(player: Player, changed: RBXScriptSignal)
	DebugInspectorService.attachProvider(player, {
		GetDebugFields = function()
			return PlayerDataService.getDebugFields(player) or {}
		end,
		Changed = changed,
	})
end)

PlayerDataService.onDocumentClosed(function(player: Player)
	DebugInspectorService.detachAll(player)
end)

local PlayerDataDebugService = {}
function PlayerDataDebugService.Init() end
function PlayerDataDebugService.Start() end
return PlayerDataDebugService
