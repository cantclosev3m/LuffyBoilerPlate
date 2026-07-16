return {
	Name = "data-reset",
	Aliases = {},
	Description = "Reset a player's live data to defaults. Cache only — take a /data-snapshot first if you need a restore point.",
	Group = "DefaultAdmin",
	Args = {
		{ Type = "string", Name = "player", Description = "Player name" },
	},
}
