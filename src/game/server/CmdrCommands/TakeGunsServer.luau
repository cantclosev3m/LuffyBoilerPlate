local GunConfigs = require(game.ReplicatedStorage.Shared.GunConfigs)

return function(context)
	local player = context.Executor
	local removed = 0

	local char = player.Character
	if char then
		for _, child in char:GetChildren() do
			if child:IsA("Tool") and GunConfigs[child.Name] then
				child:Destroy()
				removed += 1
			end
		end
	end

	for _, child in player.Backpack:GetChildren() do
		if child:IsA("Tool") and GunConfigs[child.Name] then
			child:Destroy()
			removed += 1
		end
	end

	return if removed > 0 then "Removed " .. removed .. " gun(s)." else "No guns to remove."
end
