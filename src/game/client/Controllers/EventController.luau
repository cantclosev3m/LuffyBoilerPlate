--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RoundNetwork = require(ReplicatedStorage.Shared.Round.RoundNetwork)

-- Auto-discover client event modules from the sibling Events/ folder
local registry: { [string]: any } = {}
local eventsFolder = script.Parent:FindFirstChild("Events")
if eventsFolder then
	for _, module in eventsFolder:GetChildren() do
		if module:IsA("ModuleScript") then
			local def = (require :: any)(module)
			registry[def.id] = def
		end
	end
end

local EventController = {}

function EventController.Init()
	RoundNetwork.EventStarted:Client():On(function(eventId: any)
		local def = registry[tostring(eventId)]
		if def and def.onStart then
			task.spawn(def.onStart)
		end
	end)

	RoundNetwork.EventEnded:Client():On(function(eventId: any)
		local def = registry[tostring(eventId)]
		if def and def.onEnd then
			task.spawn(def.onEnd)
		end
	end)
end

function EventController.Start() end

return EventController
