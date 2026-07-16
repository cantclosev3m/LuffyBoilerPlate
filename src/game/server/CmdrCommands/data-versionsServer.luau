local ServerStorage = game:GetService("ServerStorage")

local DataVersioningService = require(ServerStorage.ServerShared.Services.DataVersioningService)

return function(_context, userId: number)
	local versions, err = DataVersioningService.listVersions(userId, 10)
	if err then
		return "Failed to list versions: " .. err
	end
	if #versions == 0 then
		return ("No versions found for UserId %d\n(player may never have joined, all versions expired, or DataStore unavailable)"):format(userId)
	end

	local lines = { ("Versions for UserId %d (newest first):"):format(userId) }
	for i, v in versions do
		local t = os.date("%Y-%m-%d %H:%M UTC", v.createdTime)
		local deleted = if v.isDeleted then "  [DELETED]" else ""
		table.insert(lines, ("  %d. %s  |  %s%s"):format(i, t, v.version, deleted))
	end
	table.insert(lines, "\nRestore: /data-restore " .. userId .. " <versionId>")
	return table.concat(lines, "\n")
end
