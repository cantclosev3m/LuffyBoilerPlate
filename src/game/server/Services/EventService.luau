--!strict
local ServerStorage     = game:GetService("ServerStorage")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RoundService  = require(ServerStorage.Server.Services.RoundService)
local RoundNetwork  = require(ReplicatedStorage.Shared.Round.RoundNetwork)

-- Auto-discover event modules from ServerStorage.Server.Events
local registry: { [string]: any } = {}
local eventsFolder = ServerStorage.Server:FindFirstChild("Events")
if eventsFolder then
	for _, module in eventsFolder:GetChildren() do
		if module:IsA("ModuleScript") then
			local def = (require :: any)(module)
			registry[def.id] = def
		end
	end
end

local scheduleThread: thread? = nil
local resolveActive: (() -> ())? = nil

local function pickEvent(configs: { any }): any?
	local total = 0
	for _, e in configs do total += e.weight end
	if total == 0 then return nil end
	local roll = math.random() * total
	local acc = 0
	for _, e in configs do
		acc += e.weight
		if roll <= acc then return e end
	end
	return nil
end

local function runEvent(eventConfig: any)
	local def = registry[eventConfig.id]
	if not def then
		warn("[EventService] No module for event:", eventConfig.id)
		return
	end

	RoundService.pauseForEvent()
	RoundNetwork.EventStarted:Server():FireAll(eventConfig.id)

	local thread = coroutine.running()
	local resolved = false

	local ctx = {
		resolve = function()
			if resolved then return end
			resolved = true
			resolveActive = nil
			task.spawn(coroutine.resume, thread)
		end,
	}

	if eventConfig.requiresPlayerAction then
		resolveActive = ctx.resolve
	end

	task.spawn(def.onStart, ctx)

	if not eventConfig.requiresPlayerAction and eventConfig.duration then
		local dur = math.random(eventConfig.duration.min, eventConfig.duration.max)
		task.delay(dur, function()
			if not resolved then ctx.resolve() end
		end)
	end

	coroutine.yield()

	if def.onEnd then task.spawn(def.onEnd) end

	RoundNetwork.EventEnded:Server():FireAll(eventConfig.id)
	RoundService.resumeFromEvent()
end

local function scheduleEvents()
	local config = RoundService.getDayConfig()
	if not config.events or #config.events == 0 then return end

	scheduleThread = task.spawn(function()
		while RoundService.getState() == "DAY_RUNNING" do
			local delay = math.random(30, 90)
			task.wait(delay)

			if RoundService.getState() ~= "DAY_RUNNING" then break end

			local clock = RoundService.getClockValue().Value
			if clock < 15 then break end

			-- Only pick events whose earliestTime has passed
			local eligible: { any } = {}
			local elapsed = RoundService.getDayConfig().clockDuration - clock
			for _, e in config.events do
				if elapsed >= e.earliestTime then
					table.insert(eligible, e)
				end
			end
			if #eligible == 0 then continue end

			local event = pickEvent(eligible)
			if event then
				runEvent(event)
				task.wait(20)
			end
		end
	end)
end

local function stopScheduling()
	if scheduleThread then
		task.cancel(scheduleThread)
		scheduleThread = nil
	end
end

local EventService = {}

function EventService.Init()
	-- Wire up client→server event-complete requests
	RoundNetwork.EventCompleteRequest:Server():On(function(_player)
		if resolveActive then
			resolveActive()
		end
	end)

	RoundService.onChange(function(new, old)
		if new == "DAY_RUNNING" and (old == "LOBBY" or old == "DAY_END") then
			scheduleEvents()
		elseif new == "DAY_CLEARING" or new == "DAY_END" or new == "GAME_OVER" or new == "GAME_WIN" then
			stopScheduling()
		end
	end)
end

function EventService.Start() end

return EventService
