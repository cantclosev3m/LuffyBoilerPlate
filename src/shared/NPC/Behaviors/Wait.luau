--!strict
local NPC = require(script.Parent.Parent.NPC)

return function(duration: number): NPC.Behavior
	return {
		name = "Wait(" .. duration .. "s)",
		run = function(_state, complete, isCancelled)
			local elapsed = 0
			while elapsed < duration and not isCancelled() do
				elapsed += task.wait(0.1)
			end
			complete()
		end,
	}
end
