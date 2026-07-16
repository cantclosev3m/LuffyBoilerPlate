return {
	Name = "data-snapshot",
	Aliases = { "dsnap" },
	Description = "Take an in-memory snapshot of a player's live data. Use /data-rollback to restore.",
	Group = "DefaultAdmin",
	Args = {
		{ Type = "string", Name = "player", Description = "Player name" },
	},
}
