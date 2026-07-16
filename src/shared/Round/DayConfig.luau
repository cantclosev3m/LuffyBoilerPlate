--!strict
export type GameState =
	"LOBBY"
	| "DAY_RUNNING"
	| "EVENT_PAUSED"
	| "DAY_CLEARING"
	| "DAY_END"
	| "GAME_OVER"
	| "GAME_WIN"

export type NPCSpawnEntry = {
	npcType: string,
	weight: number,
	forceInfected: boolean?,
}

export type ScheduledSpawn = {
	npcType: string,
	atRemaining: number,
	infected: boolean?,
}

export type EventConfig = {
	id: string,
	weight: number,
	earliestTime: number,
	duration: { min: number, max: number }?,
	requiresPlayerAction: boolean?,
}

export type DayConfig = {
	day: number,
	clockDuration: number,
	spawnInterval: { min: number, max: number },
	infectedChance: number,
	scoreThreshold: number,
	npcPool: { NPCSpawnEntry },
	events: { EventConfig },
	scheduledSpawns: { ScheduledSpawn }?,
	pointsMultiplier: number?,
	-- Shown on the Day Completed goal box. Falls back to a generic "Reach a score of N" in
	-- ScoringService if omitted. The bar/checkmark always track score vs scoreThreshold
	-- underneath regardless of this text.
	goalDescription: string?,
	-- Shown on the Day Completed "TOMORROW" warning box, describing what's coming in the
	-- NEXT day. Only shown if there is a next day (i.e. this isn't the last DayConfig) and
	-- the current day was passed. Falls back to a generic warning if omitted.
	nextDayHint: string?,
	onDayStart: (() -> ())?,
	onDayEnd: ((passed: boolean) -> ())?,
}

return {}
