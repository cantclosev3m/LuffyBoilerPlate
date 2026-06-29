--!strict
local NPC = require(script.Parent.Parent.NPC)
local Nav = require(script.Parent.Parent.Nav)
local Queue = require(script.Parent.Parent.Queue)

-- Waits in the queue read from blackboard.currentQueue.
-- Purely event-driven: sets up signal connections then returns.
-- Completes when the NPC reaches the front and the gate opens (or immediately if ungated).
return function(): NPC.Behavior
	return {
		name = "WaitInQueue",
		run = function(state, complete, isCancelled, onCancel)
			if isCancelled() then complete(); return end
			local queueId: string? = state.blackboard.currentQueue
			if not queueId then complete(); return end
			local id: string = queueId

			local done = false
			local conns: { RBXScriptConnection } = {}
			local cancelDisc: (() -> ())? = nil

			local function finish()
				if done then return end
				done = true
				for _, c in conns do c:Disconnect() end
				if cancelDisc then cancelDisc() end
				Nav.stop(state)
				complete()
			end

			local slotSig = Queue.onSlotChanged(id)
			if slotSig then
				table.insert(conns, slotSig:Connect(function(npc: Model, newSlot: number)
					if npc ~= state.npc or done then return end
					state.blackboard.currentSlot = newSlot
					Nav.stop(state)
					local pos = Queue.slotPosition(id, newSlot)
					if not pos then return end
					-- task.spawn so we don't block whoever called Queue.leave()
					task.spawn(function()
						Nav.moveTo(state, pos)
						if newSlot == 1 and not Queue.isGated(id) then
							Queue.leave(id, state.npc)
							state.blackboard.currentQueue = nil
							state.blackboard.currentSlot = nil
							finish()
						end
					end)
				end))
			end

			local gateSig = Queue.onGateOpened(id)
			if gateSig then
				table.insert(conns, gateSig:Connect(function()
					if done or not Queue.isAtFront(id, state.npc) then return end
					Queue.leave(id, state.npc)
					state.blackboard.currentQueue = nil
					state.blackboard.currentSlot = nil
					finish()
				end))
			end

			cancelDisc = onCancel(function()
				Queue.leave(id, state.npc)
				state.blackboard.currentQueue = nil
				state.blackboard.currentSlot = nil
				finish()
			end)

			-- Already at the front on entry (e.g. empty ungated queue)
			if state.blackboard.currentSlot == 1 and not Queue.isGated(id) then
				Queue.leave(id, state.npc)
				state.blackboard.currentQueue = nil
				state.blackboard.currentSlot = nil
				finish()
			end
		end,
	}
end
