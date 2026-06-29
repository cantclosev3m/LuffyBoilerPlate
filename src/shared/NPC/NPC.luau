--!strict
local RunService = game:GetService("RunService")

type PlanFrame = { plan: { Behavior }, index: number }
type Watcher = {
	condition: (State) -> boolean,
	response: (State) -> (),
	_conn: RBXScriptConnection?,  -- non-nil if this watcher has its own signal driver
}

-- onCancel and lock are execution-scoped: they capture the current generation
-- and become no-ops if called from a stale (already-cancelled) task.
export type Behavior = {
	name: string,
	-- Optional: return live debug fields shown under the behavior name in the inspector.
	-- Use UpdateMode = "continuous" for fields that change frequently (progress, timers).
	getDebugFields: (() -> { DebugField })?,
	run: (
		state: State,
		complete: () -> (),
		isCancelled: () -> boolean,
		onCancel: (callback: () -> ()) -> (() -> ()),
		lock: () -> (() -> ())
	) -> (),
}

export type Plan = { Behavior }

export type Config = {
	watcherDriver: RBXScriptSignal?,
	pathSettings: { [string]: any }?,
}

export type State = {
	npc: Model,
	humanoid: Humanoid,
	hrp: BasePart,
	blackboard: { [string]: any },
	data: { [string]: any },
	_stack: { PlanFrame },
	_generation: number,
	_fireCancel: (() -> ())?,
	_watchers: { Watcher },
	_watcherDriver: RBXScriptSignal?,
	_watcherSetup: boolean,
	_watcherConn: RBXScriptConnection?,
	_currentBehavior: string,
	_changed: BindableEvent,
	_navStopped: boolean,
	_path: Path?,
	_pathSettings: { [string]: any }?,
	_lockCount: number,
	_queuedInterrupt: { plan: Plan, resumeAfter: boolean? }?,
	_currentBehaviorObj: Behavior?,
	_debugContributors: { { id: string, fields: () -> { DebugField } } },
	_destroyed: boolean,
	_ancestryConn: RBXScriptConnection?,
}

local function traceErr(e: any): string
	return debug.traceback(tostring(e), 2)
end

-- Forward declare so addToPool can reference NPC.stepWatchers
local NPC = {}

local _pool: { State } = {}
local _poolConn: RBXScriptConnection? = nil
local WATCHER_RATE = 0.2

local function addToPool(state: State)
	table.insert(_pool, state)
	if _poolConn then return end
	local elapsed = 0
	_poolConn = RunService.Heartbeat:Connect(function(dt: number)
		elapsed += dt
		if elapsed < WATCHER_RATE then return end
		elapsed -= WATCHER_RATE
		-- Iterate backward so in-loop removals don't skip entries
		for i = #_pool, 1, -1 do
			NPC.stepWatchers(_pool[i])
		end
	end)
end

local function removeFromPool(state: State)
	local i = table.find(_pool, state)
	if i then table.remove(_pool, i) end
	if #_pool == 0 and _poolConn then
		_poolConn:Disconnect()
		_poolConn = nil
	end
end

local function fireCancel(state: State)
	local fn = state._fireCancel
	state._fireCancel = nil
	if fn then fn() end
end

-- Disconnect the pool/driver when no pool-based watchers remain.
local function stopWatcherDriver(state: State)
	for _, w in state._watchers do
		if not w._conn then return end
	end
	if state._watcherConn then
		state._watcherConn:Disconnect()
		state._watcherConn = nil
	else
		removeFromPool(state)
	end
	state._watcherSetup = false
end

function NPC.create(model: Model, config: Config?): State
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	assert(humanoid, model:GetFullName() .. " has no Humanoid")

	local hrp = model:FindFirstChild("HumanoidRootPart")
	assert(hrp and hrp:IsA("BasePart"), model:GetFullName() .. " has no HumanoidRootPart")

	local state: State = {
		npc = model,
		humanoid = humanoid :: Humanoid,
		hrp = hrp :: BasePart,
		blackboard = {},
		data = {},
		_stack = {},
		_generation = 0,
		_fireCancel = nil,
		_watchers = {},
		_watcherDriver = config and config.watcherDriver,
		_watcherSetup = false,
		_watcherConn = nil,
		_currentBehavior = "None",
		_changed = Instance.new("BindableEvent"),
		_navStopped = false,
		_path = nil,
		_pathSettings = config and config.pathSettings,
		_lockCount = 0,
		_queuedInterrupt = nil,
		_currentBehaviorObj = nil,
		_debugContributors = {},
		_destroyed = false,
		_ancestryConn = nil,
	}

	state._ancestryConn = model.AncestryChanged:Connect(function()
		if not model:IsDescendantOf(game) then
			NPC.destroy(state)
		end
	end)

	return state
end

-- Permanently shut down this NPC. Safe to call multiple times.
function NPC.destroy(state: State)
	if state._destroyed then return end
	NPC.stop(state)    -- cancel + clear stack before marking destroyed
	state._destroyed = true
	removeFromPool(state)
	if state._watcherConn then
		state._watcherConn:Disconnect()
		state._watcherConn = nil
	end
	if state._ancestryConn then
		state._ancestryConn:Disconnect()
		state._ancestryConn = nil
	end
	for _, w in state._watchers do
		if w._conn then w._conn:Disconnect() end
	end
	table.clear(state._watchers)
	table.clear(state._debugContributors)
	table.clear(state.blackboard)
	table.clear(state.data)
	state._changed:Destroy()
end

-- Start a fresh plan, discarding any existing plan stack.
function NPC.run(state: State, plan: Plan)
	if state._destroyed then return end
	state._lockCount = 0
	state._queuedInterrupt = nil
	state._generation += 1
	fireCancel(state)
	state._stack = { { plan = plan, index = 1 } }
	NPC._runNext(state)
end

-- Pause the current plan and run newPlan.
-- If resumeAfter is true, the paused plan resumes and restarts its interrupted behavior once newPlan finishes.
-- If the current behavior holds a lock, the interrupt is queued and fires when all locks release.
-- Only the newest queued interrupt is retained — it supersedes any previous request.
function NPC.interrupt(state: State, newPlan: Plan, resumeAfter: boolean?)
	if state._destroyed then return end
	if state._lockCount > 0 then
		state._queuedInterrupt = { plan = newPlan, resumeAfter = resumeAfter }
		return
	end
	state._generation += 1
	fireCancel(state)
	if not resumeAfter then
		state._stack = {}
	end
	table.insert(state._stack, { plan = newPlan, index = 1 })
	NPC._runNext(state)
end


function NPC.stop(state: State)
	if state._destroyed then return end
	state._lockCount = 0
	state._queuedInterrupt = nil
	state._generation += 1
	fireCancel(state)
	state._stack = {}
	state._currentBehavior = "None"
	state._changed:Fire()
end

-- Add a watcher. condition(state) is checked when driver fires (or on the shared
-- Heartbeat pool if no driver is given). Returns a removal/disconnect function.
-- Pass a signal as driver to go fully event-driven (no polling at all).
function NPC.addWatcher(
	state: State,
	condition: (State) -> boolean,
	response: (State) -> (),
	driver: RBXScriptSignal?
): () -> ()
	if state._destroyed then return function() end end

	local watcher: Watcher = { condition = condition, response = response, _conn = nil }
	table.insert(state._watchers, watcher)

	if driver then
		-- This watcher fires on its own signal, bypasses the shared pool entirely
		watcher._conn = driver:Connect(function()
			local condOk: boolean, result: any = xpcall(condition, traceErr, state)
			if not condOk then warn("[NPC] watcher condition error:\n" .. tostring(result)); return end
			if result then
				local respOk: boolean, err: any = xpcall(response, traceErr, state)
				if not respOk then warn("[NPC] watcher response error:\n" .. tostring(err)) end
			end
		end)
	elseif not state._watcherSetup then
		state._watcherSetup = true
		if state._watcherDriver then
			state._watcherConn = state._watcherDriver:Connect(function()
				NPC.stepWatchers(state)
			end)
		else
			addToPool(state)
		end
	end

	return function()
		local wasSignalDriven = watcher._conn ~= nil
		if watcher._conn then
			watcher._conn:Disconnect()
			watcher._conn = nil
		end
		local i = table.find(state._watchers, watcher)
		if i then
			table.remove(state._watchers, i)
			if not wasSignalDriven then
				stopWatcherDriver(state)
			end
		end
	end
end

-- Step all pool-based watchers once. Signal-driven watchers skip this entirely.
function NPC.stepWatchers(state: State)
	for _, w in state._watchers do
		if w._conn then continue end  -- has its own signal driver, not our job
		local condOk: boolean, condResult: any = xpcall(w.condition, traceErr, state)
		if not condOk then warn("[NPC] watcher condition error:\n" .. tostring(condResult)); continue end
		if condResult then
			local respOk: boolean, respErr: any = xpcall(w.response, traceErr, state)
			if not respOk then warn("[NPC] watcher response error:\n" .. tostring(respErr)) end
			break
		end
	end
end

-- Register a debug field contributor from an external system (Queue, Scanner, etc.).
-- The system owns what fields it exposes — NPC setup code never needs to know.
-- Registering with an existing id replaces it (safe to call repeatedly).
function NPC.addDebugContributor(state: State, id: string, fields: () -> { DebugField })
	for _, c in state._debugContributors do
		if c.id == id then
			c.fields = fields
			return
		end
	end
	table.insert(state._debugContributors, { id = id, fields = fields })
end

export type DebugField = {
	Name: string,
	Value: string,
	Category: string?,
	UpdateMode: string?,
}

-- Returns a debug provider ready to pass to DebugInspectorService.attachProvider.
-- extraFields is an optional callback returning NPC-specific fields to append.
function NPC.createDebugProvider(state: State, extraFields: (() -> { DebugField })?)
	return {
		GetDebugFields = function(): { DebugField }
			local fields: { DebugField } = {
				{ Name = "Behavior",   Value = state._currentBehavior,             Category = "AI" },
				{ Name = "StackDepth", Value = tostring(#state._stack),            Category = "AI" },
				{ Name = "Generation", Value = tostring(state._generation),        Category = "AI" },
				{ Name = "Watchers",   Value = tostring(#state._watchers),         Category = "AI" },
				{ Name = "Position",   Value = tostring(state.hrp.Position),       Category = "Movement", UpdateMode = "continuous" },
				{ Name = "WalkSpeed",  Value = tostring(state.humanoid.WalkSpeed), Category = "Movement" },
			}
			-- Live fields from the currently running behavior (e.g. waypoint progress, timers)
			local obj = state._currentBehaviorObj
			if obj and obj.getDebugFields then
				for _, f in obj.getDebugFields() do
					table.insert(fields, f)
				end
			end
			-- Fields contributed by external systems (Queue, Scanner, etc.)
			for _, contributor in state._debugContributors do
				local ok: boolean, result: any = xpcall(contributor.fields, traceErr)
				if ok then
					for _, f in result do table.insert(fields, f) end
				end
			end
			if extraFields then
				for _, f in extraFields() do
					table.insert(fields, f)
				end
			end
			return fields
		end,
		Changed = state._changed.Event,
	}
end

function NPC._runNext(state: State)
	-- Pop any exhausted plan frames
	while #state._stack > 0 do
		local top = state._stack[#state._stack]
		if top.index <= #top.plan then break end
		table.remove(state._stack)
	end

	if #state._stack == 0 then
		state._currentBehavior = "None"
		state._currentBehaviorObj = nil
		state._changed:Fire()
		return
	end

	local frame = state._stack[#state._stack]
	local behavior = frame.plan[frame.index]
	local gen = state._generation
	state._currentBehavior = behavior.name
	state._currentBehaviorObj = behavior
	state._changed:Fire()

	-- Execution-scoped cancel callbacks. A stale task calling onCancel after
	-- this generation ends will have its callback fire immediately rather than
	-- polluting the next behavior's cleanup list.
	local callbacks: { () -> () } = {}

	local function onCancel(callback: () -> ()): () -> ()
		if state._generation ~= gen then
			callback()
			return function() end
		end
		table.insert(callbacks, callback)
		return function()
			local i = table.find(callbacks, callback)
			if i then table.remove(callbacks, i) end
		end
	end

	state._fireCancel = function()
		local cbs = callbacks
		callbacks = {}
		for _, fn in cbs do
			local ok: boolean, err: any = xpcall(fn, traceErr)
			if not ok then warn("[NPC] cancel callback error:\n" .. tostring(err)) end
		end
	end

	-- Execution-scoped lock. Stale tokens (wrong gen) are no-ops.
	-- Nested locks are safe: all tokens must release before queued interrupt fires.
	-- Queued interrupt is discarded on natural complete() — condition may be stale by then.
	local function lock(): () -> ()
		if state._generation ~= gen then return function() end end
		state._lockCount += 1
		local released = false
		return function()
			if released then return end
			released = true
			if state._generation ~= gen then return end
			state._lockCount -= 1
			if state._lockCount == 0 and state._queuedInterrupt then
				local queued = state._queuedInterrupt
				state._queuedInterrupt = nil
				NPC.interrupt(state, queued.plan, queued.resumeAfter)
			end
		end
	end

	local completed = false
	local function complete()
		if completed then return end
		completed = true
		if state._generation ~= gen then return end
		state._lockCount = 0
		state._queuedInterrupt = nil
		frame.index += 1
		NPC._runNext(state)
	end

	local function isCancelled()
		return state._generation ~= gen
	end

	task.spawn(function()
		local ok: boolean, err: any = xpcall(behavior.run, traceErr, state, complete, isCancelled, onCancel, lock)
		if not ok then
			warn(`[NPC] behavior "{behavior.name}" error:\n{tostring(err)}`)
			if state._generation == gen then
				NPC.stop(state)
			end
		end
	end)
end

return NPC
