--!strict
-- Preset class configs. Everything here is a placeholder/preset - not final balance, and
-- nothing here is applied to the actual character (guns equipped, outfit worn, armor HP
-- affecting the Humanoid) yet. That's real gameplay mechanics, still to come; this module
-- only defines what a class IS, and ClassService/ClassController just persist + display
-- which one a player has equipped/owns.
--
-- Both weapon slots point at "Desert Eagle" for every class since it's the only gun in
-- src/shared/GunConfigs right now - swap in real distinct guns per class once they exist.

export type ClassOutfit = {
	DisplayName: string,
	-- Name of a Resources model implementing the morph/weld pattern the outfit would
	-- actually be applied with, once one exists. nil = no visual outfit hooked up yet.
	MorphModelName: string?,
}

export type FreeCost = { Type: "Free" }
export type CoinsCost = { Type: "Coins", Amount: number }
-- ProductId left nil until a real Creator Dashboard developer product exists for this
-- class - ClassService just won't register a purchase handler for it until then.
export type RobuxCost = { Type: "Robux", ProductId: number? }
export type ClassCost = FreeCost | CoinsCost | RobuxCost

export type ClassConfig = {
	DisplayName: string,
	PrimaryWeapon: string, -- key into Shared.GunConfigs
	SecondaryWeapon: string, -- key into Shared.GunConfigs
	ArmorHP: number,
	Outfit: ClassOutfit,
	Cost: ClassCost,
	-- rbxassetid:// for the idle animation shown on the class-preview viewport. nil falls
	-- back to a shared default (see ClassController) since none of these have a real
	-- per-class animation yet.
	AnimationId: string?,
}

local Classes: { [string]: ClassConfig } = {
	Rookie = {
		DisplayName = "Rookie",
		PrimaryWeapon = "Desert Eagle",
		SecondaryWeapon = "Desert Eagle",
		ArmorHP = 75,
		Outfit = { DisplayName = "Rookie Uniform", MorphModelName = nil },
		Cost = { Type = "Free" },
	},
	["Officer Senior"] = {
		DisplayName = "Officer Senior",
		PrimaryWeapon = "Desert Eagle",
		SecondaryWeapon = "Desert Eagle",
		ArmorHP = 90,
		Outfit = { DisplayName = "Senior Officer Uniform", MorphModelName = nil },
		Cost = { Type = "Coins", Amount = 500 },
	},
	["Officer Elite"] = {
		DisplayName = "Officer Elite",
		PrimaryWeapon = "Desert Eagle",
		SecondaryWeapon = "Desert Eagle",
		ArmorHP = 100,
		Outfit = { DisplayName = "Elite Officer Uniform", MorphModelName = nil },
		Cost = { Type = "Coins", Amount = 1500 },
	},
	["SWAT Elite"] = {
		DisplayName = "SWAT Elite",
		PrimaryWeapon = "Desert Eagle",
		SecondaryWeapon = "Desert Eagle",
		ArmorHP = 120,
		Outfit = { DisplayName = "SWAT Armor", MorphModelName = nil },
		Cost = { Type = "Coins", Amount = 3000 },
	},
	Hozmot = {
		DisplayName = "Hozmot",
		PrimaryWeapon = "Desert Eagle",
		SecondaryWeapon = "Desert Eagle",
		ArmorHP = 110,
		Outfit = { DisplayName = "Hozmot Gear", MorphModelName = nil },
		Cost = { Type = "Robux", ProductId = nil },
	},
	Army = {
		DisplayName = "Army",
		PrimaryWeapon = "Desert Eagle",
		SecondaryWeapon = "Desert Eagle",
		ArmorHP = 130,
		Outfit = { DisplayName = "Army Fatigues", MorphModelName = nil },
		Cost = { Type = "Coins", Amount = 5000 },
	},
	["Special Forces"] = {
		DisplayName = "Special Forces",
		PrimaryWeapon = "Desert Eagle",
		SecondaryWeapon = "Desert Eagle",
		ArmorHP = 140,
		Outfit = { DisplayName = "Special Forces Kit", MorphModelName = nil },
		Cost = { Type = "Robux", ProductId = nil },
	},
	Spetsnaz = {
		DisplayName = "Spetsnaz",
		PrimaryWeapon = "Desert Eagle",
		SecondaryWeapon = "Desert Eagle",
		ArmorHP = 150,
		Outfit = { DisplayName = "Spetsnaz Kit", MorphModelName = nil },
		Cost = { Type = "Robux", ProductId = nil },
	},
}

return Classes
