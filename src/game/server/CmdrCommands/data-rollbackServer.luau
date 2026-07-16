local ServerStorage = game:GetService("ServerStorage")
local Players = game:GetService("Players")

local PlayerDataService = require(ServerStorage.ServerShared.Services.PlayerDataService)
local DataVersioningService = require(ServerStorage.ServerShared.Services.DataVersioningService)

return function(_context, userId: number, snapshotId: string?)
	local onlinePlayer: Player? = Players:GetPlayerByUserId(userId)

	if onlinePlayer and PlayerDataService.get(onlinePlayer) then
		local ok, msg = PlayerDataService.rollback(onlinePlayer :: Player, snapshotId)
		if ok then
			return ("Rolled back %s to snapshot %s"):format((onlinePlayer :: Player).Name, msg)
		end
		local snaps = PlayerDataService.listSnapshots(onlinePlayer :: Player)
		local hint = if #snaps > 0
			then "\nAvailable snapshots:\n  " .. table.concat(snaps, "\n  ")
			else "\nNo snapshots this session. Use /data-snapshot first, or /data-versions to restore a DataStore version."
		return "Rollback failed: " .. msg .. hint
	end

	-- Offline path: restore to the previous DataStore version automatically
	local versions, listErr = DataVersioningService.listVersions(userId, 2)
	if listErr then
		return ("Failed to list versions for UserId %d: %s"):format(userId, listErr)
	end
	if #versions < 2 then
		return ("UserId %d has no previous DataStore version to roll back to"):format(userId)
	end

	local prev = versions[2]
	local versionData, getErr = DataVersioningService.getVersionData(userId, prev.version)
	if not versionData then
		return ("Could not read previous version %s: %s"):format(prev.version, getErr or "unknown")
	end

	local ok, writeErr = DataVersioningService.writeBack(userId, versionData)
	if not ok then
		return ("Failed to restore UserId %d: %s"):format(userId, writeErr)
	end

	local t = os.date("%Y-%m-%d %H:%M UTC", prev.createdTime)
	return ("Rolled back UserId %d (offline) to DataStore version from %s — takes effect on next join"):format(userId, t)
end
