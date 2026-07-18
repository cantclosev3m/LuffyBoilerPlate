--!strict
local Shared = script.Parent
local Network = require(Shared.Network)

-- Client → Server: fire a shot
local Fire = Network.Event("Gun.Fire", function(gunName, origin, direction)
	assert(type(gunName) == "string", "string expected for gunName")
	assert(typeof(origin) == "Vector3", "Vector3 expected for origin")
	assert(typeof(direction) == "Vector3", "Vector3 expected for direction")
	return gunName, origin, direction
end)

-- Client → Server: request a reload for the named gun
local RequestReload = Network.Event("Gun.RequestReload", function(gunName)
	assert(type(gunName) == "string", "string expected for gunName")
	return gunName
end)

-- Client → Server (Studio only): toggle a REAL Tool for the debug F-key equip, so the
-- authoritative fire/reload/ammo path works the same as production. Empty string unequips.
-- The server honours this only under RunContext.IsStudio.
local DebugEquip = Network.Event("Gun.DebugEquip", function(gunName)
	assert(type(gunName) == "string", "string expected for gunName")
	return gunName
end)

-- Server → Client: reload has been accepted; play the animation for this duration
local ReloadStart = Network.Event("Gun.ReloadStart", function(reloadTime)
	assert(type(reloadTime) == "number", "number expected for reloadTime")
	return reloadTime
end)

-- Server → Client: authoritative ammo count (after a shot or after reload completes)
local AmmoUpdate = Network.Event("Gun.AmmoUpdate", function(ammo)
	assert(type(ammo) == "number", "number expected for ammo")
	return ammo
end)

-- Server → All clients: show a hit effect at a world position
local HitEffect = Network.Event("Gun.HitEffect", function(position, normal)
	assert(typeof(position) == "Vector3", "Vector3 expected for position")
	assert(typeof(normal) == "Vector3", "Vector3 expected for normal")
	return position, normal
end)

-- Server → the shooter only: your shot damaged a humanoid. Drives the hitmarker.
--
-- Distinct from HitEffect, which goes to everyone and fires for any surface a shot lands on,
-- including walls. A hitmarker must only appear for the player who did the damage, and only
-- when something damageable was actually hit — so it needs its own event rather than a filter
-- on the broadcast one.
local Hit = Network.Event("Gun.Hit", function()
	return
end)

return {
	Fire = Fire,
	RequestReload = RequestReload,
	DebugEquip = DebugEquip,
	ReloadStart = ReloadStart,
	AmmoUpdate = AmmoUpdate,
	HitEffect = HitEffect,
	Hit = Hit,
}
