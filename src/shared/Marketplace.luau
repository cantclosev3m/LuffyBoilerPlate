--!strict
-- Cached, promise-based ownership and product-info lookups.
-- Results are memoised per (player × type × id) and cleaned up on PlayerRemoving.
local Packages = game.ReplicatedStorage.Packages
local Promise = require(Packages.Promise)

local Players = game:GetService("Players")
local MarketplaceService = game:GetService("MarketplaceService")

type Promise = typeof(Promise.new(function() end))

local ownership: { [Player]: { [string]: Promise } } = {}
local productInfoCache: { [string]: Promise } = {}

export type ProductInfo = {
	AssetId: number,
	AssetTypeId: number,
	Creator: { Id: number, Name: string },
	Description: string,
	IconImageAssetId: number,
	IsForSale: boolean,
	IsPublicDomain: boolean,
	Name: string,
	PriceInRobux: number,
	ProductId: number,
	ProductType: Enum.AssetType,
	Created: string,
	Updated: string,
}

local playerOwnsItem = Promise.promisify(function(player: Player, itemId: any, infoType: Enum.InfoType?)
	if infoType == Enum.InfoType.Subscription then
		local status = MarketplaceService:GetUserSubscriptionStatusAsync(player, itemId)
		return status.IsSubscribed
	elseif infoType == Enum.InfoType.GamePass then
		return MarketplaceService:UserOwnsGamePassAsync(player.UserId, itemId)
	elseif infoType == Enum.InfoType.Bundle then
		return MarketplaceService:PlayerOwnsBundle(player, itemId)
	elseif infoType == Enum.InfoType.Product then
		return false
	else
		return MarketplaceService:PlayerOwnsAsset(player, itemId)
	end
end)

local getProductInfo = Promise.promisify(function(id: number, infoType: Enum.InfoType?)
	return MarketplaceService:GetProductInfo(id, infoType)
end)

-- Returns a Promise<boolean> for whether the player owns the item.
-- Results are cached per player session; the cache is cleared on PlayerRemoving.
local function GetOwnership(player: Player, id: number, infoType: Enum.InfoType?): Promise
	local iType = infoType or Enum.InfoType.Asset
	local playerOwnership = ownership[player]
	if not playerOwnership then
		playerOwnership = {}
		ownership[player] = playerOwnership
	end

	local key = `{iType.Name}:{id}`
	local promise = playerOwnership[key]
	if not promise then
		local new = Promise.retry(playerOwnsItem, 5, player, id, iType)
		playerOwnership[key] = new
		new:catch(function()
			if playerOwnership[key] == new then playerOwnership[key] = nil end
		end)
		promise = new
	end
	return promise
end

-- Returns a Promise<ProductInfo> for the given asset/gamepass/product.
-- Results are cached globally (product info doesn't change between players).
local function GetProductInfo(id: number, infoType: Enum.InfoType?): Promise
	local iType = infoType or Enum.InfoType.Asset
	local key = `{iType.Name}:{id}`
	local promise = productInfoCache[key]
	if not promise then
		local new = Promise.retry(getProductInfo, 5, id, iType)
		productInfoCache[key] = new
		new:catch(function()
			if productInfoCache[key] == new then productInfoCache[key] = nil end
		end)
		promise = new
	end
	return promise
end

-- Every unfilled icon slot in the shop/class art currently shows this exact Roblox
-- built-in placeholder - a reliable, name-agnostic way for callers to find "the sibling
-- ImageLabel that still needs a real icon" without hardcoding per-layout naming.
local PLACEHOLDER_ICON = "rbxasset://textures/ui/GuiImagePlaceholder.png"

-- Convenience wrapper: fetches product info and sets `image.Image` to the real icon.
-- Works from client or server, same as GetProductInfo itself. Returns the same
-- Promise<ProductInfo> as GetProductInfo in case a caller wants to chain further.
local function ApplyIcon(image: ImageLabel | ImageButton, id: number, infoType: Enum.InfoType?): Promise
	return GetProductInfo(id, infoType):andThen(function(info: ProductInfo)
		image.Image = `rbxassetid://{info.IconImageAssetId}`
		return info
	end)
end

Players.PlayerRemoving:Connect(function(player)
	ownership[player] = nil
end)

return table.freeze({
	GetOwnership = GetOwnership,
	GetProductInfo = GetProductInfo,
	ApplyIcon = ApplyIcon,
	PLACEHOLDER_ICON = PLACEHOLDER_ICON,
})
