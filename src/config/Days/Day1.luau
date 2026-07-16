--!strict
local DayConfig = require(script.Parent.Parent.Parent.Shared.Round.DayConfig)

return {
	day = 1,
	clockDuration = 10,
	spawnInterval = { min = 6, max = 10 },
	infectedChance = 0.2,
	scoreThreshold = 0.5,
	npcPool = {
		{ npcType = "Civilian", weight = 6 },
		{ npcType = "Worker", weight = 2 },
	},
	events = {
		{ id = "PowerOutage", weight = 1, earliestTime = 60, duration = { min = 12, max = 20 } },
	},
	goalDescription = "Reach a checkpoint score of 10",
	nextDayHint = "More infected may appear, and scientists start coming through.",
} :: DayConfig.DayConfig
