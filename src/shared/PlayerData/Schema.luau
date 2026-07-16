--!strict

export type SaveData = {
	Coins: number,
	-- Keys are either "rcpt:<purchaseId>" (idempotency guard) or "<productId>" (grant count).
	Purchases: { [string]: number },
	OwnedPasses: { [number]: boolean },
	-- Key into src/config/Classes.luau
	EquippedClass: string,
	-- Keys into src/config/Classes.luau the player has unlocked (Coins purchase or Robux
	-- product grant) - Free classes are seeded true by default, everything else starts
	-- absent/false until bought.
	OwnedClasses: { [string]: boolean },
}

local DEFAULT: SaveData = {
	Coins = 0,
	Purchases = {},
	OwnedPasses = {},
	EquippedClass = "Rookie",
	OwnedClasses = { Rookie = true },
}

-- Each entry migrates from version (i-1) to version i.
-- backwardsCompatible = false means old servers cannot load migrated data.
-- Current schema version = #MIGRATIONS (starts at 0).
type Migration = { backwardsCompatible: boolean, migrate: (data: any) -> any }
local MIGRATIONS: { Migration } = {
	{
		backwardsCompatible = true,
		migrate = function(data)
			data.EquippedClass = "Rookie"
			return data
		end,
	},
	{
		backwardsCompatible = true,
		migrate = function(data)
			data.OwnedClasses = { Rookie = true }
			return data
		end,
	},
}

local function check(value: unknown): (boolean, SaveData)
	if type(value) ~= "table" then return false, DEFAULT end
	local v = value :: any
	if type(v.Coins) ~= "number" then return false, DEFAULT end
	if type(v.Purchases) ~= "table" then return false, DEFAULT end
	if type(v.OwnedPasses) ~= "table" then return false, DEFAULT end
	if type(v.EquippedClass) ~= "string" then return false, DEFAULT end
	if type(v.OwnedClasses) ~= "table" then return false, DEFAULT end
	return true, v :: SaveData
end

return {
	default = DEFAULT,
	migrations = MIGRATIONS,
	check = check,
}
