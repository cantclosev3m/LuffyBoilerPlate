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
	["AWP_VM"] = require(script.AWP_VM) :: GunConfig,
	["Desert Eagle"] = require(script.DesertEagle) :: GunConfig,
	["M4_VM"] = require(script.M4_VM) :: GunConfig,
	["Minigun"] = require(script.Minigun) :: GunConfig,
	["Pistol"] = require(script.Pistol) :: GunConfig,
	["Revolver_VM"] = require(script.Revolver_VM) :: GunConfig,
	["SCAR_VM"] = require(script.SCAR_VM) :: GunConfig,
	["VM_Mp5"] = require(script.VM_Mp5) :: GunConfig,
	["VM_P90"] = require(script.VM_P90) :: GunConfig,
	["VM_vector"] = require(script.VM_vector) :: GunConfig,
} :: { [string]: GunConfig }
