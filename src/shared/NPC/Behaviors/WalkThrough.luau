--!strict
local NPC = require(script.Parent.Parent.NPC)
local Nav = require(script.Parent.Parent.Nav)

return function(targets: { Vector3 | BasePart }): NPC.Behavior
	local current = 0

	return {
		name = "WalkThrough(" .. #targets .. "pts)",
		getDebugFields = function()
			return {
				{ Name = "Waypoint", Value = current .. "/" .. #targets, Category = "Behavior", UpdateMode = "continuous" },
			}
		end,
		run = function(state, complete, isCancelled, onCancel)
			if isCancelled() then complete(); return end
			local disconnect = onCancel(function() Nav.stop(state) end)
			for i, target in targets do
				if isCancelled() then break end
				current = i
				local pos = if typeof(target) == "Vector3" then target else (target :: BasePart).Position
				Nav.moveTo(state, pos)
			end
			disconnect()
			complete()
		end,
	}
end
