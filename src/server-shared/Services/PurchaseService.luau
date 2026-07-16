--!strict
-- PurchaseService — handles developer products (ProcessReceipt) and game passes.
-- Lives in server-shared so both lobby and game server can handle purchases.
--
-- Register handlers BEFORE the service bootstraps (at require time):
--
--   PurchaseService.registerProduct(productId, function(player)
--       PlayerDataService.update(player, function(d)
--           local new = table.clone(d)
--           new.Coins += 100
--           return new
--       end)
--       return true
--   end)
--
--   PurchaseService.registerPass(passId, function(player)
--       -- fired once on join when the player owns this pass
--   end)
local Players = game:GetService("Players")
local MarketplaceService = game:GetService("MarketplaceService")
local ServerStorage = game:GetService("ServerStorage")

local PlayerDataService = require(ServerStorage.ServerShared.Services.PlayerDataService)

local productHandlers: { [number]: (player: Player) -> boolean } = {}
local passHandlers: { [number]: (player: Player) -> () } = {}

local PurchaseService = {}

function PurchaseService.registerProduct(productId: number, handler: (player: Player) -> boolean)
	productHandlers[productId] = handler
end

function PurchaseService.registerPass(passId: number, handler: (player: Player) -> ())
	passHandlers[passId] = handler
end

local function checkPassesForPlayer(player: Player)
	for passId, handler in passHandlers do
		task.spawn(function()
			local ok, owns = pcall(function()
				return MarketplaceService:UserOwnsGamePassAsync(player.UserId, passId)
			end)
			if not ok or not owns then return end

			local data = PlayerDataService.get(player)
			if not data then return end
			if data.OwnedPasses[passId] then return end

			PlayerDataService.update(player, function(d)
				local new = table.clone(d)
				new.OwnedPasses = table.clone(d.OwnedPasses)
				new.OwnedPasses[passId] = true
				return new
			end)
			handler(player)
		end)
	end
end

local initialized = false

function PurchaseService.Init()
	if initialized then return end
	initialized = true

	PlayerDataService.onPlayerDataLoaded(checkPassesForPlayer)

	MarketplaceService.ProcessReceipt = function(info)
		local playerId = info.PlayerId :: number
		local productId = info.ProductId :: number
		local receiptKey = "rcpt:" .. tostring(info.PurchaseId)

		local player = Players:GetPlayerByUserId(playerId)
		if not player then return Enum.ProductPurchaseDecision.NotProcessedYet end

		local data = PlayerDataService.get(player)
		if not data then return Enum.ProductPurchaseDecision.NotProcessedYet end

		if data.Purchases[receiptKey] then
			return Enum.ProductPurchaseDecision.PurchaseGranted
		end

		local handler = productHandlers[productId]
		if not handler then
			warn("[PurchaseService] No handler registered for product", productId)
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end

		local ok, granted = pcall(handler, player)
		if not ok or not granted then
			if not ok then warn("[PurchaseService] Handler error for product", productId, ":", granted) end
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end

		PlayerDataService.update(player, function(d)
			local new = table.clone(d)
			new.Purchases = table.clone(d.Purchases)
			new.Purchases[receiptKey] = 1
			return new
		end)

		local saved = PlayerDataService.save(player)
		if not saved then
			warn("[PurchaseService] Save failed after granting product", productId, "for", player.Name)
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end

		return Enum.ProductPurchaseDecision.PurchaseGranted
	end
end

function PurchaseService.Start() end

return PurchaseService
