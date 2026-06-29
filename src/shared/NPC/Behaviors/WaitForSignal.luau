--!strict
local NPC = require(script.Parent.Parent.NPC)

-- Waits until signal fires. Exits immediately on cancel.
-- label is optional and only used for the behavior name shown in the inspector.
return function(signal: RBXScriptSignal, label: string?): NPC.Behavior
	return {
		name = "WaitForSignal(" .. (label or "?") .. ")",
		run = function(state, complete, isCancelled, onCancel)
			if isCancelled() then complete(); return end
			local done = false
			local conn: RBXScriptConnection? = nil
			local disconnect: (() -> ())? = nil

			local function finish()
				if done then return end
				done = true
				if conn then conn:Disconnect() end
				if disconnect then disconnect() end
				complete()
			end

			conn = signal:Connect(finish)
			disconnect = onCancel(finish)
		end,
	}
end
