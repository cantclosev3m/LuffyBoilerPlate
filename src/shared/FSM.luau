--!strict
-- Lightweight finite state machine.
--
-- local fsm = FSM.new({
--     initial = "IDLE",
--     transitions = {
--         { from = "IDLE",    to = "RUNNING" },
--         { from = "RUNNING", to = "PAUSED"  },
--         { from = "RUNNING", to = "IDLE"    },
--         { from = "PAUSED",  to = "RUNNING" },
--     },
--     states = {
--         RUNNING = { onEnter = function() print("started") end },
--         IDLE    = { onExit  = function() print("leaving idle") end },
--     },
-- })
--
-- fsm:to("RUNNING")   -- transitions; errors on invalid, returns false if guard blocked it
-- print(fsm.state)    -- "RUNNING"
--
-- local disconnect = fsm:onChange(function(new, old) print(old, "→", new) end)
-- disconnect()        -- stop listening

local FSM = {}
FSM.__index = FSM

type StateConfig = {
	onEnter: (() -> ())?,
	onExit: (() -> ())?,
}

type TransitionDef = {
	from: string,
	to: string,
	guard: (() -> boolean)?,
}

type Config = {
	initial: string,
	transitions: { TransitionDef },
	states: { [string]: StateConfig }?,
}

-- Private runtime fields, only accessed inside this module via cast
type FSMData = {
	state: string,
	_valid: { [string]: { [string]: TransitionDef } },
	_states: { [string]: StateConfig },
	_listeners: { (new: string, old: string) -> () },
}

-- Public interface for callers
export type FSM = {
	state: string,
	to: (self: FSM, newState: string) -> boolean,
	canTo: (self: FSM, state: string) -> boolean,
	onChange: (self: FSM, callback: (new: string, old: string) -> ()) -> (() -> ()),
}

function FSM.new(config: Config): FSM
	local valid: { [string]: { [string]: TransitionDef } } = {}
	for _, t in config.transitions do
		if not valid[t.from] then valid[t.from] = {} end
		valid[t.from][t.to] = t
	end

	local data: FSMData = {
		state = config.initial,
		_valid = valid,
		_states = (config.states or {}) :: { [string]: StateConfig },
		_listeners = {},
	}

	local initCfg = data._states[config.initial]
	if initCfg and initCfg.onEnter then
		initCfg.onEnter()
	end

	return setmetatable(data, FSM) :: any
end

function FSM:to(newState: string): boolean
	local d = (self :: any) :: FSMData
	local fromMap = d._valid[d.state]
	local transition = fromMap and fromMap[newState]

	if not transition then
		error(("[FSM] Invalid transition: %s → %s"):format(d.state, newState), 2)
	end

	if transition.guard and not transition.guard() then
		return false
	end

	local oldState = d.state

	local exitCfg = d._states[oldState]
	if exitCfg and exitCfg.onExit then
		task.spawn(exitCfg.onExit)
	end

	d.state = newState

	local enterCfg = d._states[newState]
	if enterCfg and enterCfg.onEnter then
		task.spawn(enterCfg.onEnter)
	end

	for _, cb in d._listeners do
		task.spawn(cb, newState, oldState)
	end

	return true
end

function FSM:canTo(state: string): boolean
	local d = (self :: any) :: FSMData
	local fromMap = d._valid[d.state]
	return fromMap ~= nil and fromMap[state] ~= nil
end

function FSM:onChange(callback: (new: string, old: string) -> ()): () -> ()
	local d = (self :: any) :: FSMData
	table.insert(d._listeners, callback)
	return function()
		local idx = table.find(d._listeners, callback)
		if idx then table.remove(d._listeners, idx) end
	end
end

return FSM
