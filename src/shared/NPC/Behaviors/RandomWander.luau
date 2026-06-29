--!strict
local NPC = require(script.Parent.Parent.NPC)

-- Picks random points within radius and walks to them using Humanoid:MoveTo (no pathfinding).
return function(radius: number): NPC.Behavior
	return {
		name = "RandomWander",
		run = function(state, complete, isCancelled)
			while not isCancelled() do
				local angle = math.random() * math.pi * 2
				local origin = state.hrp.Position
				local target = origin + Vector3.new(
					math.cos(angle) * radius,
					0,
					math.sin(angle) * radius
				)

				state.humanoid:MoveTo(target)

				local arrived = false
				local conn = state.humanoid.MoveToFinished:Connect(function()
					arrived = true
				end)
				while not arrived and not isCancelled() do
					task.wait(0.1)
				end
				conn:Disconnect()

				if not isCancelled() then
					task.wait(0.5 + math.random())
				end
			end

			complete()
		end,
	}
end
