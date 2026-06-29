local GunConfigs = require(game.ReplicatedStorage.Shared.GunConfigs)

return function(context, gunName: string)
	local config = GunConfigs[gunName]
	if not config then
		local names = {}
		for name in GunConfigs do
			table.insert(names, name)
		end
		table.sort(names)
		return 'Unknown gun "' .. gunName .. '". Available: ' .. table.concat(names, ", ")
	end

	local player = context.Executor
	local char = player.Character
	if not char then
		return "No character — try again after spawning."
	end

	-- Clear any existing gun tools so only one is equipped at a time.
	for _, child in char:GetChildren() do
		if child:IsA("Tool") and GunConfigs[child.Name] then
			child:Destroy()
		end
	end
	for _, child in player.Backpack:GetChildren() do
		if child:IsA("Tool") and GunConfigs[child.Name] then
			child:Destroy()
		end
	end

	local tool = Instance.new("Tool")
	tool.Name = gunName
	tool.RequiresHandle = false
	tool.Parent = char -- parent to character = immediately equipped

	return "Equipped " .. gunName .. " [" .. config.magazineSize .. " rounds, " .. (if config.automatic then "auto" else "semi") .. "]"
end
