return {
	Name = "data-impersonate",
	Aliases = { "dimp" },
	Description = "Copy any player's saved data (by UserId) into a live player's session for testing. Auto-snapshots first so /data-rollback can undo it. Never touches the source player's data.",
	Group = "DefaultAdmin",
	Args = {
		{ Type = "string",  Name = "target",   Description = "Name of the online player to load the impersonated data into" },
		{ Type = "integer", Name = "sourceId", Description = "UserId of the player to impersonate (online or offline — their data is never modified)" },
	},
}
