local ServerStorage = game:GetService("ServerStorage")
local Players = game:GetService("Players")

local PlayerDataService = require(ServerStorage.ServerShared.Services.PlayerDataService)

return function(_context, playerName: string)
	local player = Players:FindFirstChild(playerName)
	if not player or not player:IsA("Player") then
		return 'Player "' .. playerName .. '" is not in the game'
	end

	local id = PlayerDataService.snapshot(player :: Player)
	if not id then
		return "Could not snapshot — data not loaded for " .. playerName
	end

	return ("Snapshot taken: %s\nRestore with: /data-rollback %s"):format(id, playerName)
end
