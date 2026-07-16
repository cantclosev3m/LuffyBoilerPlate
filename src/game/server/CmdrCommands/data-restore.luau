return {
	Name = "data-restore",
	Aliases = { "dres" },
	Description = "Restore a player's data to a specific DataStore version. Works for offline players. Get version IDs from /data-versions.",
	Group = "DefaultAdmin",
	Args = {
		{ Type = "integer", Name = "userId",    Description = "UserId of the player to restore" },
		{ Type = "string",  Name = "versionId", Description = "Version ID from /data-versions" },
	},
}
