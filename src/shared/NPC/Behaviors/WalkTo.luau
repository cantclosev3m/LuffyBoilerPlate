--!strict
local NPC = require(script.Parent.Parent.NPC)
local Nav = require(script.Parent.Parent.Nav)

return function(target: Vector3 | BasePart): NPC.Behavior
	return {
		name = "WalkTo",
		run = function(state, complete, isCancelled, onCancel)
			if isCancelled() then
				complete()
				return
			end
			local pos = if typeof(target) == "Vector3" then target else (target :: BasePart).Position
			local disconnect = onCancel(function()
				Nav.stop(state)
			end)
			Nav.moveDirect(state, pos)
			disconnect()
			complete()
		end,
	}
end
