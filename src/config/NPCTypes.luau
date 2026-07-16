--!strict
export type NPCTypeConfig = {
	walkSpeed: number,
	canBeJailed: boolean,
}

local NPCTypes: { [string]: NPCTypeConfig } = {
	Civilian = {
		walkSpeed = 14,
		canBeJailed = true,
	},
	Worker = {
		walkSpeed = 12,
		canBeJailed = true,
	},
	Scientist = {
		walkSpeed = 11,
		canBeJailed = true,
	},
	VIP = {
		walkSpeed = 16,
		canBeJailed = false,
	},
	Smuggler = {
		walkSpeed = 10,
		canBeJailed = true,
	},
}

return NPCTypes
