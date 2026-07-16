local ServerStorage = game:GetService("ServerStorage")
local Players = game:GetService("Players")

local PlayerDataService = require(ServerStorage.ServerShared.Services.PlayerDataService)

return function(_context, targetName: string, sourceId: number)
	local target = Players:FindFirstChild(targetName)
	if not target or not target:IsA("Player") then
		return 'Player "' .. targetName .. '" is not in the game'
	end
	local targetPlayer = target :: Player

	if not PlayerDataService.get(targetPlayer) then
		return "Data not loaded yet for " .. targetName .. " — try again in a moment"
	end

	if targetPlayer.UserId == sourceId then
		return "Target is already that player"
	end

	-- Source can be online or offline — readExternal handles both, never modifies anything
	local sourceData = PlayerDataService.readExternal(sourceId)
	if not sourceData then
		return ("Could not read data for UserId %d — they may never have joined or the DataStore is unavailable"):format(sourceId)
	end

	-- Snapshot target first so the admin can undo with /data-rollback
	local snapId = PlayerDataService.snapshot(targetPlayer)

	-- Apply to target's live cache only — zero DataStore writes for anyone
	PlayerDataService.update(targetPlayer, function(_)
		local new = table.clone(sourceData)
		new.Purchases = table.clone(sourceData.Purchases)
		new.OwnedPasses = table.clone(sourceData.OwnedPasses)
		return new
	end)

	local undoHint = if snapId
		then ("\n  Undo: /data-rollback %d"):format(targetPlayer.UserId)
		else "\n  (Warning: could not auto-snapshot — manual restore required)"

	return ("Now viewing UserId %d's data as %s (no data was modified for anyone)%s"):format(
		sourceId, targetName, undoHint
	)
end
