--!strict
local DayConfig = require(script.Parent.Parent.Parent.Shared.Round.DayConfig)

return {
	day = 3,
	clockDuration = 240,
	spawnInterval = { min = 3, max = 6 },
	infectedChance = 0.4,
	scoreThreshold = 400,
	npcPool = {
		{ npcType = "Civilian",  weight = 4 },
		{ npcType = "Worker",    weight = 3 },
		{ npcType = "Scientist", weight = 2 },
		{ npcType = "Smuggler",  weight = 1, forceInfected = true },
	},
	events = {
		{ id = "PowerOutage", weight = 1, earliestTime = 30, duration = { min = 10, max = 20 } },
	},
	scheduledSpawns = {
		{ npcType = "VIP", atRemaining = 120, infected = false },
	},
	goalDescription = "Reach a checkpoint score of 400",
	-- No nextDayHint: this is the last configured day, so ScoringService won't show the
	-- TOMORROW box regardless (hasNextDay is false once currentDay == #Days).
} :: DayConfig.DayConfig
