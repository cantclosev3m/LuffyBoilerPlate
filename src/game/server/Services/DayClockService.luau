--!strict
local ServerStorage = game:GetService("ServerStorage")

local RoundService = require(ServerStorage.Server.Services.RoundService)

local thread: thread? = nil

local DayClockService = {}

local function stop()
	local currentThread = thread
	thread = nil

	if currentThread ~= nil then
		local ok, err = pcall(task.cancel, currentThread)
		if not ok and not string.find(err or "", "cannot cancel thread", 1, true) then
			warn(("DayClockService could not cancel thread: %s"):format(err or "unknown error"))
		end
	end
end

local function tick()
	stop()

	local clockValue = RoundService.getClockValue()
	thread = task.spawn(function()
		while clockValue.Value > 0 do
			task.wait(1)
			if RoundService.getState() ~= "DAY_RUNNING" then
				break
			end
			clockValue.Value = math.max(0, clockValue.Value - 1)
			if clockValue.Value == 0 then
				RoundService.clockExpired()
				break
			end
		end
	end)
end

function DayClockService.Init()
	RoundService.onChange(function(new, old)
		if new == "DAY_RUNNING" then
			local freshDay = old == "LOBBY" or old == "DAY_END"
			if freshDay then
				RoundService.getClockValue().Value = RoundService.getDayConfig().clockDuration
			end
			tick()
		elseif
			new == "EVENT_PAUSED"
			or new == "DAY_CLEARING"
			or new == "DAY_END"
			or new == "GAME_OVER"
			or new == "GAME_WIN"
		then
			stop()
		end
	end)
end

function DayClockService.Start() end

return DayClockService
