--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local FSM = require(ReplicatedStorage.Shared.FSM)
local DayConfig = require(ReplicatedStorage.Shared.Round.DayConfig)
local RoundNetwork = require(ReplicatedStorage.Shared.Round.RoundNetwork)
local Days = require(ReplicatedStorage.Config.Days)

export type GameState = DayConfig.GameState

-- Value objects in ReplicatedStorage.Round — clients watch these directly
local roundFolder: Folder
local stateValue: StringValue
local dayValue: IntValue
local clockValue: NumberValue

local fsm: FSM.FSM
local currentDay = 0
local clockExpiredDuringEvent = false
local pendingCallbacks: { (new: GameState, old: GameState) -> () } = {}

local RoundService = {}

-- ── Public reads ─────────────────────────────────────────────────────────────

function RoundService.getState(): GameState
	if not fsm then
		return "LOBBY" :: GameState
	end
	return fsm.state :: GameState
end

function RoundService.getDay(): number
	return currentDay
end

function RoundService.getDayConfig(): DayConfig.DayConfig
	return Days[currentDay]
end

function RoundService.hasNextDay(): boolean
	return currentDay < #Days
end

function RoundService.onChange(cb: (new: GameState, old: GameState) -> ()): () -> ()
	if not fsm then
		table.insert(pendingCallbacks, cb)
		return function()
			local idx = table.find(pendingCallbacks, cb)
			if idx then
				table.remove(pendingCallbacks, idx)
			end
		end
	end

	return fsm:onChange(function(new, old)
		cb(new :: GameState, old :: GameState)
	end)
end

function RoundService.getClockValue(): NumberValue
	return clockValue
end

-- ── Signals called by other services ─────────────────────────────────────────

function RoundService.clockExpired()
	if fsm.state == "EVENT_PAUSED" then
		clockExpiredDuringEvent = true
	elseif fsm:canTo("DAY_CLEARING") then
		fsm:to("DAY_CLEARING")
	end
end

function RoundService.pauseForEvent()
	if fsm:canTo("EVENT_PAUSED") then
		fsm:to("EVENT_PAUSED")
	end
end

function RoundService.resumeFromEvent()
	if clockExpiredDuringEvent then
		clockExpiredDuringEvent = false
		if fsm:canTo("DAY_CLEARING") then
			fsm:to("DAY_CLEARING")
		end
	elseif fsm:canTo("DAY_RUNNING") then
		fsm:to("DAY_RUNNING")
	end
end

function RoundService.allNPCsCleared()
	if fsm:canTo("DAY_END") then
		fsm:to("DAY_END")
	end
end

function RoundService.advanceDay(passed: boolean)
	if not passed then
		if fsm:canTo("GAME_OVER") then
			fsm:to("GAME_OVER")
		end
		return
	end

	currentDay += 1

	if currentDay > #Days then
		if fsm:canTo("GAME_WIN") then
			fsm:to("GAME_WIN")
		end
		return
	end

	if fsm:canTo("DAY_RUNNING") then
		fsm:to("DAY_RUNNING")
	end
end

-- ── Init / Start ─────────────────────────────────────────────────────────────

function RoundService.Init()
	fsm = FSM.new({
		initial = "LOBBY",
		transitions = {
			{ from = "LOBBY", to = "DAY_RUNNING" },
			{ from = "DAY_RUNNING", to = "EVENT_PAUSED" },
			{ from = "DAY_RUNNING", to = "DAY_CLEARING" },
			{ from = "EVENT_PAUSED", to = "DAY_RUNNING" },
			{ from = "EVENT_PAUSED", to = "DAY_CLEARING" },
			{ from = "DAY_CLEARING", to = "DAY_END" },
			{ from = "DAY_END", to = "DAY_RUNNING" },
			{ from = "DAY_END", to = "GAME_OVER" },
			{ from = "DAY_END", to = "GAME_WIN" },
		},
	})

	-- Create persistent value objects for clients
	roundFolder = Instance.new("Folder")
	roundFolder.Name = "Round"
	roundFolder.Parent = ReplicatedStorage

	stateValue = Instance.new("StringValue")
	stateValue.Name = "State"
	stateValue.Value = "LOBBY"
	stateValue.Parent = roundFolder

	dayValue = Instance.new("IntValue")
	dayValue.Name = "Day"
	dayValue.Value = 0
	dayValue.Parent = roundFolder

	clockValue = Instance.new("NumberValue")
	clockValue.Name = "Clock"
	clockValue.Value = 0
	clockValue.Parent = roundFolder

	for _, callback in pendingCallbacks do
		fsm:onChange(function(new, old)
			callback(new :: GameState, old :: GameState)
		end)
	end
	table.clear(pendingCallbacks)

	fsm:onChange(function(new, old)
		stateValue.Value = new
		dayValue.Value = currentDay

		local config = Days[currentDay]
		if new == "DAY_RUNNING" and config and config.onDayStart then
			task.spawn(config.onDayStart)
		end

		-- The very first day has no prior day to show "catching up" from - ScoringService
		-- only ever fires DayProgression for day N -> N+1 transitions after a day is
		-- actually completed, so day 0 -> 1 needs its own trigger here. DayProgressionUI
		-- handles previousDay = 0 fine on its own (bar fills from 0, Day 1's box unlocks
		-- straight out of Locked, no "previous day flips green" beat). The delay is a quiet
		-- breather before the popup pops up (mirrors DAY_START_BREATHER in ScoringService for
		-- later days), and comfortably covers the client's DayProgressionController connecting
		-- after the place loads, since remotes fired before a listener connects are just dropped.
		if new == "DAY_RUNNING" and old == "LOBBY" then
			local startingDay = currentDay
			task.delay(7, function()
				for _, player in Players:GetPlayers() do
					RoundNetwork.DayProgression:Server():Fire(player, {
						previousDay = 0,
						newDay = startingDay,
						cashEarned = 0,
						nextDayHint = nil,
					})
				end
			end)
		end
	end)
end

function RoundService.Start()
	currentDay = 1
	clockExpiredDuringEvent = false
	fsm:to("DAY_RUNNING")
end

return RoundService
