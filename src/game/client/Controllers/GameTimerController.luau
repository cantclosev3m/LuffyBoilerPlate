--!strict
-- Drives the in-world "GameTimer" signs (physical clock props placed around the map,
-- CollectionService tag "GameTImer" - matches the tag actually applied in Studio, don't
-- "fix" the casing). Reads the round clock from GameController (never Round ValueObjects
-- directly, per convention) and ticks each sign's Time label on the client.
local CollectionService = game:GetService("CollectionService")

local GameController = require(script.Parent.GameController)

local TAG = "GameTImer"

local GameTimerController = {}

local labels: { [Instance]: TextLabel } = {}

local function formatTime(seconds: number): string
	local m = math.floor(seconds / 60)
	local s = seconds % 60
	return string.format("%d:%02d", m, s)
end

local function findTimeLabel(model: Instance): TextLabel?
	for _, descendant in model:GetDescendants() do
		if descendant.Name == "Time" and descendant:IsA("TextLabel") then
			return descendant
		end
	end
	return nil
end

local function setup(model: Instance)
	local label = findTimeLabel(model)
	if not label then
		warn(`[GameTimerController] {model:GetFullName()} is tagged {TAG} but has no descendant TextLabel named "Time"`)
		return
	end

	labels[model] = label
	label.Text = formatTime(GameController.getClockValue().Value)
end

local function teardown(model: Instance)
	labels[model] = nil
end

function GameTimerController.Init()
	for _, instance in CollectionService:GetTagged(TAG) do
		setup(instance)
	end
	CollectionService:GetInstanceAddedSignal(TAG):Connect(setup)
	CollectionService:GetInstanceRemovedSignal(TAG):Connect(teardown)

	GameController.getClockValue():GetPropertyChangedSignal("Value"):Connect(function()
		local text = formatTime(GameController.getClockValue().Value)
		for _, label in labels do
			label.Text = text
		end
	end)
end

function GameTimerController.Start() end

return GameTimerController
