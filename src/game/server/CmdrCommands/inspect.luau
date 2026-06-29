-- Command definition for "inspect".
-- /inspect <name>   — open inspector for a named entity
-- /inspect          — enter click-to-inspect mode (click anything in the world)
return {
	Name = "inspect",
	Aliases = { "i" },
	Description = "Opens the live runtime inspector. Omit target to enter click-to-inspect mode.",
	Group = "DefaultAdmin",
	Args = {
		{
			Type = "string",
			Name = "target",
			Description = "Entity name or ID (player, NPC, etc.)",
			Optional = true,
		},
	},
}
