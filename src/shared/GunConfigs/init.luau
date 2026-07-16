--!strict

-- Add a new gun: create a sibling .luau file with the same shape,
-- then add one line here keyed by the exact name used in ViewModelGuns.
export type RecoilConfig = { vertical: number, horizontal: number, recovery: number }
export type SwayConfig = { amount: number, speed: number }
export type BobConfig = { amount: number, speed: number }

export type GunConfig = {
	displayName: string,
	damage: number,
	fireRate: number,
	magazineSize: number,
	reloadTime: number,
	range: number,
	automatic: boolean,
	recoil: RecoilConfig,
	sway: SwayConfig,
	bob: BobConfig,
}

return {
	["Desert Eagle"] = require(script.DesertEagle) :: GunConfig,
	["Minigun"] = require(script.Minigun) :: GunConfig,
	["Pistol"] = require(script.Pistol) :: GunConfig,
} :: { [string]: GunConfig }
