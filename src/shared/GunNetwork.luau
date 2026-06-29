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

return {
	Fire = Fire,
	RequestReload = RequestReload,
	ReloadStart = ReloadStart,
	AmmoUpdate = AmmoUpdate,
	HitEffect = HitEffect,
}
