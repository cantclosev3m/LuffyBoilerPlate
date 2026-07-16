--!strict
local NPC = require(script.Parent.NPC)

export type QueueConfig = {
	id: string,
	slots: { Vector3 | BasePart },
	gated: boolean?,
}

type Slot = {
	position: Vector3,
	occupant: Model?,
}

type QueueData = {
	slots: { Slot },
	gated: boolean,
	slotChanged: BindableEvent,
	gateOpened: BindableEvent,
}

local queues: { [string]: QueueData } = {}

local Queue = {}

function Queue.register(config: QueueConfig)
	local slots: { Slot } = {}
	for _, s in config.slots do
		local pos = if typeof(s) == "Vector3" then s else (s :: BasePart).Position
		table.insert(slots, { position = pos, occupant = nil })
	end
	queues[config.id] = {
		slots = slots,
		gated = config.gated or false,
		slotChanged = Instance.new("BindableEvent"),
		gateOpened = Instance.new("BindableEvent"),
	}
end

-- Join the queue. Returns the slot number, or nil if the queue is full / not found.
function Queue.join(id: string, npc: Model): number?
	local q = queues[id]
	if not q then return nil end
	local lastOccupied = 0
	for i, slot in q.slots do
		if slot.occupant then lastOccupied = i end
	end
	local next = lastOccupied + 1
	if next > #q.slots then return nil end
	q.slots[next].occupant = npc
	return next
end

-- Leave the queue and shift everyone behind the NPC forward by one slot.
function Queue.leave(id: string, npc: Model)
	local q = queues[id]
	if not q then return end
	local found: number? = nil
	for i, slot in q.slots do
		if slot.occupant == npc then found = i; break end
	end
	if not found then return end
	q.slots[found].occupant = nil
	for i = found + 1, #q.slots do
		local behind = q.slots[i].occupant
		if behind then
			q.slots[i].occupant = nil
			q.slots[i - 1].occupant = behind
			q.slotChanged:Fire(behind, i - 1)
		end
	end
end

-- Open the gate, releasing the NPC at slot 1.
function Queue.releaseGate(id: string)
	local q = queues[id]
	if q then q.gateOpened:Fire() end
end

function Queue.isAtFront(id: string, npc: Model): boolean
	local q = queues[id]
	return q ~= nil and q.slots[1] ~= nil and q.slots[1].occupant == npc
end

function Queue.isGated(id: string): boolean
	local q = queues[id]
	return q ~= nil and q.gated
end

function Queue.slotPosition(id: string, slot: number): Vector3?
	local q = queues[id]
	if not q or not q.slots[slot] then return nil end
	return q.slots[slot].position
end

function Queue.slotOf(id: string, npc: Model): number?
	local q = queues[id]
	if not q then return nil end
	for i, slot in q.slots do
		if slot.occupant == npc then return i end
	end
	return nil
end

function Queue.slotCount(id: string): number
	local q = queues[id]
	return if q then #q.slots else 0
end

-- Returns true if there is at least one empty slot available.
function Queue.hasRoom(id: string): boolean
	local q = queues[id]
	if not q then return false end
	local lastOccupied = 0
	for i, slot in q.slots do
		if slot.occupant then lastOccupied = i end
	end
	return lastOccupied < #q.slots
end

-- Signal fires with (npc: Model, newSlot: number) when a slot change occurs.
function Queue.onSlotChanged(id: string): RBXScriptSignal?
	local q = queues[id]
	return if q then q.slotChanged.Event else nil
end

-- Signal fires with no args when the gate is opened.
function Queue.onGateOpened(id: string): RBXScriptSignal?
	local q = queues[id]
	return if q then q.gateOpened.Event else nil
end

-- Self-registers Queue debug fields onto the NPC inspector.
-- Call once per NPC that uses queues — safe to call multiple times (idempotent).
-- After this, clicking the NPC in the inspector shows its queue slot automatically.
function Queue.registerDebug(state: NPC.State)
	NPC.addDebugContributor(state, "Queue", function()
		return {
			{ Name = "Queue", Value = tostring(state.blackboard.currentQueue or "—"), Category = "Queue" },
			{ Name = "Slot",  Value = tostring(state.blackboard.currentSlot  or "—"), Category = "Queue" },
		}
	end)
end

type DebugField = { Name: string, Value: string, Category: string?, UpdateMode: string? }

-- Returns a debug provider compatible with DebugInspectorService.
-- destroy() should be called when inspection is no longer needed.
function Queue.createDebugProvider(id: string): { GetDebugFields: () -> { DebugField }, Changed: RBXScriptSignal, destroy: () -> () }
	local changed = Instance.new("BindableEvent")
	local q = queues[id]

	if not q then
		return {
			GetDebugFields = function() return { { Name = "Error", Value = "queue '" .. id .. "' not registered", Category = "Queue" } } end,
			Changed = changed.Event,
			destroy = function() changed:Destroy() end,
		}
	end

	local conn1 = q.slotChanged.Event:Connect(function() changed:Fire() end)
	local conn2 = q.gateOpened.Event:Connect(function() changed:Fire() end)

	return {
		GetDebugFields = function(): { DebugField }
			local occupied = 0
			for _, slot in q.slots do
				if slot.occupant then occupied += 1 end
			end

			local fields: { DebugField } = {
				{ Name = "Occupants", Value = occupied .. "/" .. #q.slots, Category = "Queue" },
				{ Name = "Gated",     Value = tostring(q.gated),           Category = "Queue" },
			}

			for i, slot in q.slots do
				table.insert(fields, {
					Name     = "Slot " .. i,
					Value    = if slot.occupant then slot.occupant.Name else "—",
					Category = "Queue",
				})
			end

			return fields
		end,
		Changed = changed.Event,
		destroy = function()
			conn1:Disconnect()
			conn2:Disconnect()
			changed:Destroy()
		end,
	}
end

return Queue
