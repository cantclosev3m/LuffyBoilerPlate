--!strict
local DayConfig = require(script.Parent.Parent.Parent.Shared.Round.DayConfig)

return {
	day = 2,
	clockDuration = 200,
	spawnInterval = { min = 5, max = 8 },
	infectedChance = 0.3,
	scoreThreshold = 250,
	npcPool = {
		{ npcType = "Civilian",  weight = 5 },
		{ npcType = "Worker",    weight = 3 },
		{ npcType = "Scientist", weight = 1 },
	},
	events = {
		{ id = "PowerOutage", weight = 1, earliestTime = 40, duration = { min = 10, max = 18 } },
	},
	goalDescription = "Reach a checkpoint score of 250",
	nextDayHint = "Smugglers will try to sneak through, and a VIP is coming — don't turn them away.",
} :: DayConfig.DayConfig
