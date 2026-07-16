--!strict
-- Validates class-equip/purchase requests against src/config/Classes.luau and persists via
-- PlayerDataService. Owns nothing about UI - ClassController (client) is what talks to
-- this, same split as ShopController/PurchaseService.
local ServerStorage = game:GetService("ServerStorage")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local PlayerDataService = require(ServerStorage.ServerShared.Services.PlayerDataService)
local PurchaseService = require(ServerStorage.ServerShared.Services.PurchaseService)
local ClassNetwork = require(ReplicatedStorage.Shared.ClassNetwork)
local Classes = require(ReplicatedStorage.Config.Classes)
local Schema = require(ReplicatedStorage.Shared.PlayerData.Schema)

type SaveData = Schema.SaveData

local ClassService = {}

local function ownsClass(data: SaveData, classId: string): boolean
	return data.OwnedClasses[classId] == true
end

local function grantClass(player: Player, classId: string)
	PlayerDataService.update(player, function(data)
		local new = table.clone(data)
		new.OwnedClasses = table.clone(data.OwnedClasses)
		new.OwnedClasses[classId] = true
		return new
	end)
end

function ClassService.Init()
	-- Register Robux-cost classes with PurchaseService as they get real product ids -
	-- every ProductId is a nil placeholder right now, so this registers nothing yet.
	for classId, config in Classes do
		if config.Cost.Type == "Robux" then
			local cost = config.Cost :: Classes.RobuxCost
			if cost.ProductId then
				PurchaseService.registerProduct(cost.ProductId, function(player: Player)
					grantClass(player, classId)
					return true
				end)
			end
		end
	end

	ClassNetwork.EquipClass:Server():On(function(player: Player, classId: string)
		if not Classes[classId] then
			warn(`[ClassService] {player.Name} requested unknown class "{classId}"`)
			return
		end

		local data = PlayerDataService.get(player)
		if not data then
			return
		end

		if not ownsClass(data, classId) then
			warn(`[ClassService] {player.Name} tried to equip unowned class "{classId}"`)
			return
		end

		PlayerDataService.update(player, function(d)
			local new = table.clone(d)
			new.EquippedClass = classId
			return new
		end)
	end)

	ClassNetwork.PurchaseClassWithCoins:Server():On(function(player: Player, classId: string)
		local config = Classes[classId]
		if not config then
			warn(`[ClassService] {player.Name} requested unknown class "{classId}"`)
			return
		end

		if config.Cost.Type ~= "Coins" then
			warn(`[ClassService] {player.Name} tried to buy "{classId}" with Coins, but its cost type is {config.Cost.Type}`)
			return
		end

		local data = PlayerDataService.get(player)
		if not data then
			return
		end

		if ownsClass(data, classId) then
			return
		end

		local cost = config.Cost :: Classes.CoinsCost
		if data.Coins < cost.Amount then
			warn(`[ClassService] {player.Name} tried to buy "{classId}" without enough Coins`)
			return
		end

		PlayerDataService.update(player, function(d)
			local new = table.clone(d)
			new.Coins -= cost.Amount
			new.OwnedClasses = table.clone(d.OwnedClasses)
			new.OwnedClasses[classId] = true
			return new
		end)
	end)
end

function ClassService.Start() end

return ClassService
