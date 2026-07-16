return {
	Name = "data-versions",
	Aliases = { "dver" },
	Description = "List DataStore versions for a player by UserId. Roblox snapshots at most once per UTC hour.",
	Group = "DefaultAdmin",
	Args = {
		{ Type = "integer", Name = "userId", Description = "UserId of the player" },
	},
}
