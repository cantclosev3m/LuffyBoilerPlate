return {
	Name = "data-set",
	Aliases = {},
	Description = "Set a top-level numeric field in a player's live data (e.g. data-set Player1 Coins 500)",
	Group = "DefaultAdmin",
	Args = {
		{ Type = "string", Name = "player", Description = "Player name" },
		{ Type = "string", Name = "field",  Description = 'Field name — settable fields: Coins' },
		{ Type = "string", Name = "value",  Description = "New numeric value" },
	},
}
