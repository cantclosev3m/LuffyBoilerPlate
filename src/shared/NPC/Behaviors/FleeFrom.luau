--!strict
local NPC = require(script.Parent.Parent.NPC)

-- Steers directly away from a threat using Humanoid:MoveTo (no pathfinding).
-- getThreat returns the current threat model, or nil if gone.
-- Exits when the threat is gone or safeDistance is reached.
return function(getThreat: () -> Model?, fleeStep: number, safeDistance: number): NPC.Behavior
	return {
		name = "FleeFrom",
		run = function(state, complete, isCancelled)
			state.humanoid.WalkSpeed = 24

			while not isCancelled() do
				local threat = getThreat()
				if not threat then break end

				local myPos = state.hrp.Position
				local threatPos = threat:GetPivot().Position
				local diff = myPos - threatPos

				if diff.Magnitude >= safeDistance then break end

				local dir = diff.Magnitude > 0 and diff.Unit or Vector3.new(1, 0, 0)
				state.humanoid:MoveTo(myPos + dir * fleeStep)

				local arrived = false
				local conn = state.humanoid.MoveToFinished:Connect(function()
					arrived = true
				end)
				while not arrived and not isCancelled() do
					task.wait(0.1)
				end
				conn:Disconnect()
			end

			state.humanoid.WalkSpeed = 16
			complete()
		end,
	}
end
