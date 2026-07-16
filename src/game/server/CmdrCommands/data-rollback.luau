return {
	Name = "data-rollback",
	Aliases = { "drb" },
	Description = "Roll back a player's live data to the most recent snapshot, or a specific one by ID.",
	Group = "DefaultAdmin",
	Args = {
		{ Type = "integer", Name = "userId",     Description = "UserId of the player to roll back (works online or offline)" },
		{ Type = "string",  Name = "snapshotId", Description = "Snapshot ID for online players (omit for most recent; offline always restores previous DataStore version)", Optional = true },
	},
}
