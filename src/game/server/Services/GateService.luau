--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Queue              = require(ReplicatedStorage.Shared.NPC.Queue)
local RoundService       = require(ServerStorage.Server.Services.RoundService)
local NPCSpawnerService  = require(ServerStorage.Server.Services.NPCSpawnerService)
local ScoringService     = require(ServerStorage.Server.Services.ScoringService)

local QUEUE_ID = "main"

local function isRoundActive(): boolean
	local state = RoundService.getState()
	return state == "DAY_RUNNING" or state == "DAY_CLEARING"
end

local GateService = {}

function GateService.Init()
	local gatePart = workspace:WaitForChild("Gate") :: BasePart

	local cd: ClickDetector
	local existingCd = gatePart:FindFirstChildOfClass("ClickDetector")
	if existingCd then
		cd = existingCd
	else
		local newCd = Instance.new("ClickDetector")
		newCd.Parent = gatePart
		cd = newCd
	end

	cd.MouseClick:Connect(function(player: Player)
		if not isRoundActive() then return end

		-- Same rule as ButtonStationService.onAccept: no scoring (or release) until the
		-- front NPC has physically finished walking to slot 1 — otherwise mashing the gate
		-- farms points off NPCs that are still on their way up the queue.
		if not Queue.isFrontReady(QUEUE_ID) then return end

		local model, entry = NPCSpawnerService.getAtGateFront()
		if not (model and entry) then return end

		ScoringService.onGateResult(player, entry.infected)
		Queue.releaseGate(QUEUE_ID)
	end)
end

function GateService.Start() end

return GateService
