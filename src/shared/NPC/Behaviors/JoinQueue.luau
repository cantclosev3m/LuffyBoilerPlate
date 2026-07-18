--!strict
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local NPC   = require(script.Parent.Parent.NPC)
local Nav   = require(script.Parent.Parent.Nav)
local Queue = require(script.Parent.Parent.Queue)

local PROXIMITY = 3
local FLAT = Vector3.new(1, 0, 1)

-- Quick enough that the turn reads as the NPC settling into place, slow enough not to snap.
local FACE_TWEEN = TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

-- Unified queue behavior. Fully event/signal driven — no polling loops.
-- run() returns after wiring up connections; complete() is called later by finish().
--
-- Entry walk  : Heartbeat pre-issues the next checkpoint MoveTo before the
--               humanoid decelerates — smooth continuous movement.
-- Wait phase  : slotChanged → humanoid:MoveTo to new slot directly.
--               gateOpened  → release after NPC reaches slot 1 AND waits minGateWait.
--
-- minGateWait : seconds the NPC must be standing at slot 1 before releasing.
--               Default 0 = release immediately once arrived and gate opens.
return function(queueId: string, minGateWait: number?): NPC.Behavior
	local minWait = minGateWait or 0

	return {
		name = "Queue(" .. queueId .. ")",
		run = function(state, complete, isCancelled, onCancel)
			if isCancelled() then complete(); return end
			Queue.registerDebug(state)

			local slot = Queue.join(queueId, state.npc)
			if not slot then
				state.blackboard.queueFull = true
				complete()
				return
			end

			state.blackboard.currentQueue = queueId
			state.blackboard.currentSlot  = slot

			if isCancelled() then
				Queue.leave(queueId, state.npc)
				state.blackboard.currentQueue = nil
				state.blackboard.currentSlot  = nil
				complete()
				return
			end

			local targetSlot       = slot
			local inEntryWalk      = true
			local walkIdx          = Queue.slotCount(queueId)
			local arrivedAtFront   = false
			local frontArrivalTime = 0

			local conns: { RBXScriptConnection } = {}
			local heartbeatConn: RBXScriptConnection?
			local delayThread: thread?
			local facingTween: Tween?
			local finished = false

			-- Must run before any new MoveTo: the tween writes the root CFrame every frame,
			-- so left alive it would pin the NPC in place and fight the walk.
			local function stopFacing()
				if facingTween then
					facingTween:Cancel()
					facingTween = nil
				end
			end

			-- Turn in place to face the queue's onward direction. Only called once the
			-- humanoid has stopped at its slot, so pinning the position for the tween's
			-- duration is safe.
			local function faceNextWaypoint(atSlot: number)
				local dir = Queue.slotFacing(queueId, atSlot)
				if not dir then return end
				stopFacing()
				local pos = state.hrp.Position
				local tween = TweenService:Create(state.hrp, FACE_TWEEN, {
					CFrame = CFrame.lookAt(pos, pos + dir),
				})
				facingTween = tween
				tween:Play()
			end

			local function cleanup()
				for _, c in conns do c:Disconnect() end
				table.clear(conns)
				stopFacing()
				if heartbeatConn then
					heartbeatConn:Disconnect()
					heartbeatConn = nil
				end
				if delayThread then
					task.cancel(delayThread)
					delayThread = nil
				end
			end

			-- finish(cancelled) — single exit point.
			-- No BindableEvent needed: run() returns after setup and complete() is
			-- called from here, which is safe because run() is already task.spawn'd.
			local function finish(cancelled: boolean)
				if finished then return end
				finished = true
				cleanup()
				if cancelled then Nav.stop(state) end
				Queue.leave(queueId, state.npc)
				state.blackboard.currentQueue = nil
				state.blackboard.currentSlot  = nil
				complete()
			end

			onCancel(function()
				finish(true)
			end)

			-- Called once the NPC has arrived within PROXIMITY of slot 1.
			-- Ungated: releases immediately. Gated: arms the gate handler.
			local function onArrivedAtFront()
				if finished then return end
				arrivedAtFront   = true
				frontArrivalTime = tick()
				-- Published to the queue so gate/station presses can tell a physically
				-- present front NPC from one that merely owns slot 1 while still walking.
				Queue.markFrontArrived(queueId, state.npc)
				if not Queue.isGated(queueId) then
					finish(false)
				end
			end

			-- Gate clicked: release only when NPC is at front, has arrived, and
			-- has waited minWait seconds. The delayed thread is tracked so it can
			-- be cancelled if the NPC is interrupted or despawned before it fires.
			local gateSig = Queue.onGateOpened(queueId)
			if gateSig then
				table.insert(conns, gateSig:Connect(function()
					if finished or not Queue.isAtFront(queueId, state.npc) then return end
					if not arrivedAtFront then return end
					local elapsed = tick() - frontArrivalTime
					if elapsed >= minWait then
						finish(false)
					else
						delayThread = task.delay(minWait - elapsed, function()
							delayThread = nil
							if not finished and Queue.isAtFront(queueId, state.npc) then
								finish(false)
							end
						end)
					end
				end))
			end

			-- Slot shifted: update target; in wait phase, walk directly to new slot.
			-- Tracks arrival at slot 1 via MoveToFinished (checks reached boolean).
			local slotSig = Queue.onSlotChanged(queueId)
			if slotSig then
				table.insert(conns, slotSig:Connect(function(npc: Model, newSlot: number)
					if npc ~= state.npc or finished then return end
					targetSlot = newSlot
					state.blackboard.currentSlot = newSlot
					arrivedAtFront = false

					if not inEntryWalk then
						local pos = Queue.slotPosition(queueId, newSlot)
						if pos then
							stopFacing()
							state.humanoid:MoveTo(pos)
							task.spawn(function()
								local reached = state.humanoid.MoveToFinished:Wait()
								-- targetSlot check: a further shift re-issued MoveTo, and
								-- its own thread owns the eventual arrival.
								if not reached or finished or targetSlot ~= newSlot then
									return
								end
								if newSlot == 1 then
									onArrivedAtFront()
								end
								-- Re-check: on an ungated queue onArrivedAtFront finishes the
								-- behavior, and a tween started after cleanup would leak and
								-- pin the NPC against the next behavior's walk.
								if not finished then
									faceNextWaypoint(newSlot)
								end
							end)
						end
					end
				end))
			end

			local function endEntryWalk()
				inEntryWalk = false
				if heartbeatConn then
					heartbeatConn:Disconnect()
					heartbeatConn = nil
				end
				if targetSlot == 1 then
					onArrivedAtFront()
				end
				-- The final MoveTo to the target slot is still in flight here (endEntryWalk
				-- fires on proximity); face the queue direction once the walk actually stops.
				task.spawn(function()
					local reached = state.humanoid.MoveToFinished:Wait()
					if reached and not finished then
						faceNextWaypoint(targetSlot)
					end
				end)
			end

			local function issueCheckpoint()
				local pos = Queue.slotPosition(queueId, walkIdx)
				if pos then state.humanoid:MoveTo(pos) end
			end

			heartbeatConn = RunService.Heartbeat:Connect(function()
				if finished or not inEntryWalk then return end
				if walkIdx < targetSlot then endEntryWalk(); return end
				local pos = Queue.slotPosition(queueId, walkIdx)
				if not pos then return end
				if (state.hrp.Position * FLAT - pos * FLAT).Magnitude < PROXIMITY then
					walkIdx -= 1
					if walkIdx < targetSlot then
						endEntryWalk()
					else
						issueCheckpoint()
					end
				end
			end)

			issueCheckpoint()
			-- run() returns here. finish() → complete() fires from a signal handler later.
		end,
	}
end
