local ServerStorage = game:GetService("ServerStorage")
local Players = game:GetService("Players")

local DataVersioningService = require(ServerStorage.ServerShared.Services.DataVersioningService)
local PlayerDataService = require(ServerStorage.ServerShared.Services.PlayerDataService)

return function(_context, userId: number, versionId: string)
	local versionData, err = DataVersioningService.getVersionData(userId, versionId)
	if not versionData then
		return "Could not read version: " .. (err or "unknown error")
	end

	local onlinePlayer: Player? = nil
	for _, p in Players:GetPlayers() do
		if p.UserId == userId then
			onlinePlayer = p
			break
		end
	end

	if onlinePlayer and PlayerDataService.get(onlinePlayer) then
		local snapId = PlayerDataService.snapshot(onlinePlayer)
		PlayerDataService.update(onlinePlayer, function(_)
			return versionData.data
		end)
		local undoNote = if snapId
			then ("\n  Undo with: /data-rollback %s"):format((onlinePlayer :: Player).Name)
			else ""
		return ("Restored UserId %d (online) to DataStore version %s%s"):format(userId, versionId, undoNote)
	end

	local ok, writeErr = DataVersioningService.writeBack(userId, versionData)
	if not ok then
		return "Failed to write back to DataStore: " .. writeErr
	end

	return ("Restored UserId %d (offline) to DataStore version %s — takes effect on next join"):format(userId, versionId)
end
