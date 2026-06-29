-- Command definition for "givegun".
-- Names with spaces must be quoted: givegun "Desert Eagle"
return {
	Name = "givegun",
	Aliases = { "gg" },
	Description = 'Equips a gun on yourself for testing. Quote names with spaces: givegun "Desert Eagle"',
	Group = "DefaultAdmin",
	Args = {
		{
			Type = "string",
			Name = "gun",
			Description = "Exact gun name from GunConfigs (case-sensitive)",
		},
	},
}
