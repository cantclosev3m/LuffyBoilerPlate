--!strict
local NPC = require(script.Parent.Parent.NPC)

-- Runs until cancelled. Use as a terminal resting state.
return function(): NPC.Behavior
	return {
		name = "Idle",
		run = function(_state, complete, isCancelled)
			while not isCancelled() do
				task.wait(0.5)
			end
			complete()
		end,
	}
end
