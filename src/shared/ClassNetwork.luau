--!strict
local Shared = script.Parent
local Network = require(Shared.Network)

-- Client → Server: player requests equipping a class by its Classes.luau key.
-- Server validates against src/config/Classes.luau before persisting - the client sending
-- a bogus/unowned/unpurchased id just gets ignored, nothing is trusted here.
local EquipClass = Network.Event("Class.Equip", function(classId)
	assert(type(classId) == "string", "Expected string for classId")
	return classId
end)

-- Client → Server: player requests buying a class whose Cost.Type is "Coins". Server
-- re-validates the cost/balance itself - Robux-cost classes go through
-- MarketplaceService:PromptProductPurchase instead, handled by PurchaseService same as
-- the shop.
local PurchaseClassWithCoins = Network.Event("Class.PurchaseWithCoins", function(classId)
	assert(type(classId) == "string", "Expected string for classId")
	return classId
end)

return {
	EquipClass = EquipClass,
	PurchaseClassWithCoins = PurchaseClassWithCoins,
}
