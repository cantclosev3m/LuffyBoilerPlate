--!strict
-- Discovers UIPurchaseButton-tagged buttons and prompts the matching MarketplaceService
-- purchase flow based on a ProductId (developer product) or GamePassId attribute. Owns
-- nothing about ownership or rewards - this is only "click button -> open Roblox's
-- purchase prompt". Actually granting a purchase happens server-side in
-- src/server-shared/Services/PurchaseService.luau via PurchaseService.registerProduct/
-- registerPass, which nobody has called yet for these buttons' real IDs.
--
-- Also fills in each button's icon slot (a sibling ImageLabel/ImageButton still showing
-- Roblox's placeholder texture) with the item's real MarketplaceService icon, once it has
-- a real id - same idea as ClassController's Robux price fetch.
local CollectionService = game:GetService("CollectionService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Marketplace = require(ReplicatedStorage.Shared.Marketplace)

local ShopController = {}

local TAG = "UIPurchaseButton"
local PRODUCT_ID_ATTRIBUTE = "ProductId"
local GAMEPASS_ID_ATTRIBUTE = "GamePassId"

local wired: { [Instance]: RBXScriptConnection } = {}

local function findIconSlot(button: Instance): (ImageLabel | ImageButton)?
	local parent = button.Parent
	if not parent then
		return nil
	end

	for _, sibling in parent:GetChildren() do
		if sibling == button then
			continue
		end
		if (sibling:IsA("ImageLabel") or sibling:IsA("ImageButton")) and sibling.Image == Marketplace.PLACEHOLDER_ICON then
			return sibling :: ImageLabel | ImageButton
		end
	end

	return nil
end

local function applyIconIfReady(button: Instance)
	local productId = button:GetAttribute(PRODUCT_ID_ATTRIBUTE)
	local gamePassId = button:GetAttribute(GAMEPASS_ID_ATTRIBUTE)

	local id: number
	local infoType: Enum.InfoType
	if type(productId) == "number" then
		id, infoType = productId, Enum.InfoType.Product
	elseif type(gamePassId) == "number" then
		id, infoType = gamePassId, Enum.InfoType.GamePass
	else
		return
	end

	local iconSlot = findIconSlot(button)
	if not iconSlot then
		return
	end

	Marketplace.ApplyIcon(iconSlot, id, infoType):catch(function(err)
		warn(`[ShopController] Failed to load icon for {button:GetFullName()}:`, err)
	end)
end

local function setup(button: Instance)
	if not button:IsA("GuiButton") then
		return
	end
	if wired[button] then
		return
	end

	applyIconIfReady(button)

	wired[button] = button.Activated:Connect(function()
		local player = Players.LocalPlayer
		local productId = button:GetAttribute(PRODUCT_ID_ATTRIBUTE)
		local gamePassId = button:GetAttribute(GAMEPASS_ID_ATTRIBUTE)

		if type(productId) == "number" then
			MarketplaceService:PromptProductPurchase(player, productId)
		elseif type(gamePassId) == "number" then
			MarketplaceService:PromptGamePassPurchase(player, gamePassId)
		else
			warn(`[ShopController] {button:GetFullName()} is tagged {TAG} but has no ProductId/GamePassId attribute set yet`)
		end
	end)
end

local function teardown(button: Instance)
	local connection = wired[button]
	if connection then
		connection:Disconnect()
		wired[button] = nil
	end
end

function ShopController.Init() end

function ShopController.Start()
	for _, instance in CollectionService:GetTagged(TAG) do
		setup(instance)
	end
	CollectionService:GetInstanceAddedSignal(TAG):Connect(setup)
	CollectionService:GetInstanceRemovedSignal(TAG):Connect(teardown)
end

return ShopController
