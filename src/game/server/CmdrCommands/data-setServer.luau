local ServerStorage = game:GetService("ServerStorage")
local Players = game:GetService("Players")

local PlayerDataService = require(ServerStorage.ServerShared.Services.PlayerDataService)

local SETTABLE: { [string]: true } = {
	Coins = true,
}

return function(_context, playerName: string, field: string, rawValue: string)
	local player = Players:FindFirstChild(playerName)
	if not player or not player:IsA("Player") then
		return 'Player "' .. playerName .. '" is not in the game'
	end

	local num = tonumber(rawValue)
	if not num then
		return 'Value must be a number, got: "' .. rawValue .. '"'
	end

	if not PlayerDataService.get(player :: Player) then
		return "Data not loaded yet for " .. playerName .. " — try again in a moment"
	end

	if not SETTABLE[field] then
		local keys = {}
		for k in SETTABLE do table.insert(keys, k) end
		table.sort(keys)
		return ('Unknown field "%s". Settable fields: %s'):format(field, table.concat(keys, ", "))
	end

	PlayerDataService.update(player :: Player, function(d)
		local new = table.clone(d)
		;(new :: any)[field] = num
		return new
	end)

	return ("Set %s.%s → %g"):format(playerName, field, num)
end
