--!strict
-- Owns the client-side FSM, fed by ValueObjects in ReplicatedStorage.
-- All other client controllers subscribe here instead of watching ReplicatedStorage directly.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local FSM       = require(ReplicatedStorage.Shared.FSM)
local DayConfig = require(ReplicatedStorage.Shared.Round.DayConfig)

local roundFolder = ReplicatedStorage:WaitForChild("Round")
local stateValue  = roundFolder:WaitForChild("State")  :: StringValue
local dayValue    = roundFolder:WaitForChild("Day")    :: IntValue
local clockValue  = roundFolder:WaitForChild("Clock")  :: NumberValue

local fsm: FSM.FSM

local GameController = {}

function GameController.getState(): DayConfig.GameState
	return fsm.state :: DayConfig.GameState
end

function GameController.getDay(): number
	return dayValue.Value
end

function GameController.getClockValue(): NumberValue
	return clockValue
end

function GameController.onChange(cb: (new: DayConfig.GameState, old: DayConfig.GameState) -> ()): () -> ()
	return fsm:onChange(function(new, old)
		cb(new :: DayConfig.GameState, old :: DayConfig.GameState)
	end)
end

function GameController.Init()
	fsm = FSM.new({
		initial = stateValue.Value,
		transitions = {
			{ from = "LOBBY",        to = "DAY_RUNNING"  },
			{ from = "DAY_RUNNING",  to = "EVENT_PAUSED" },
			{ from = "DAY_RUNNING",  to = "DAY_CLEARING" },
			{ from = "EVENT_PAUSED", to = "DAY_RUNNING"  },
			{ from = "EVENT_PAUSED", to = "DAY_CLEARING" },
			{ from = "DAY_CLEARING", to = "DAY_END"      },
			{ from = "DAY_END",      to = "DAY_RUNNING"  },
			{ from = "DAY_END",      to = "GAME_OVER"    },
			{ from = "DAY_END",      to = "GAME_WIN"     },
		},
	})

	stateValue:GetPropertyChangedSignal("Value"):Connect(function()
		if fsm:canTo(stateValue.Value) then
			fsm:to(stateValue.Value)
		end
	end)
end

function GameController.Start() end

return GameController
