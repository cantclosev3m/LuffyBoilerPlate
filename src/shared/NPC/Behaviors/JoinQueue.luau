--!strict
local NPC = require(script.Parent.Parent.NPC)
local Nav = require(script.Parent.Parent.Nav)
local Queue = require(script.Parent.Parent.Queue)

-- Claims the next open slot in the queue and walks to it.
-- Writes currentQueue and currentSlot to blackboard for WaitInQueue to read.
return function(queueId: string): NPC.Behavior
	return {
		name = "JoinQueue(" .. queueId .. ")",
		run = function(state, complete, isCancelled, onCancel)
			if isCancelled() then complete(); return end
			Queue.registerDebug(state)  -- self-registers; NPC setup never needs to know

			local slot = Queue.join(queueId, state.npc)
			if not slot then
				state.blackboard.queueFull = true
				complete()
				return
			end

			state.blackboard.currentQueue = queueId
			state.blackboard.currentSlot = slot

			local pos = Queue.slotPosition(queueId, slot)
			if not pos or isCancelled() then
				Queue.leave(queueId, state.npc)
				state.blackboard.currentQueue = nil
				state.blackboard.currentSlot = nil
				complete()
				return
			end

			local disconnect = onCancel(function()
				Queue.leave(queueId, state.npc)
				state.blackboard.currentQueue = nil
				state.blackboard.currentSlot = nil
				Nav.stop(state)
			end)

			Nav.moveTo(state, pos)
			disconnect()
			complete()
		end,
	}
end
