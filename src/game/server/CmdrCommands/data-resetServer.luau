local ServerStorage = game:GetService("ServerStorage")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local PlayerDataService = require(ServerStorage.ServerShared.Services.PlayerDataService)
local Schema = require(ReplicatedStorage.Shared.PlayerData.Schema)

return function(_context, playerName: string)
	local player = Players:FindFirstChild(playerName)
	if not player or not player:IsA("Player") then
		return 'Player "' .. playerName .. '" is not in the game'
	end

	if not PlayerDataService.get(player :: Player) then
		return "Data not loaded yet for " .. playerName
	end

	PlayerDataService.update(player :: Player, function(_)
		local new = table.clone(Schema.default)
		new.Purchases = table.clone(Schema.default.Purchases)
		new.OwnedPasses = table.clone(Schema.default.OwnedPasses)
		return new
	end)

	return ("Reset %s to defaults (cache only — rejoin or use a save trigger to persist)"):format(playerName)
end
