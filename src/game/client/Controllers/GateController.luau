--!strict
-- Handles client-side feedback for gate and jail decisions.
-- The actual gate/jail logic is server-authoritative (ClickDetector / ProximityPrompt).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RoundNetwork = require(ReplicatedStorage.Shared.Round.RoundNetwork)

local GateController = {}

function GateController.Init()
	RoundNetwork.GateResult:Client():On(function(result: any)
		local correct: boolean = result.correct
		local delta: number    = result.delta

		-- TODO: show feedback UI (green +10, red -20, etc.)
		print(string.format("[Gate] %s | %+d pts",
			if correct then "Correct" else "Infected got through!", delta))
	end)

	RoundNetwork.JailResult:Client():On(function(result: any)
		local correct: boolean = result.correct
		local delta: number    = result.delta

		print(string.format("[Jail] %s | %+d pts",
			if correct then "Infected caught!" else "Innocent jailed!", delta))
	end)
end

function GateController.Start() end

return GateController
