--!strict
-- Owns the Day Completed popup's state + networking. The popup itself (StarterGui.
-- EdwardUis.DayCompletedUI, tagged UIPopup) is driven by src/client/UI/Juice/Popups/
-- DayCompletedUI.luau, which knows nothing about Remotes - this Controller fetches the
-- results, opens the popup, and hands the data over. CONTINUE is tagged UIPopupClose in
-- Studio so it just dismisses like the X does; RETURN TO LOBBY is the one control with real
-- game logic (firing a Remote), so it's wired directly here instead of through a generic
-- Juice tag/attribute.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ReplicatedFirst = game:GetService("ReplicatedFirst")

local RoundNetwork = require(ReplicatedStorage.Shared.Round.RoundNetwork)
local TeleporterNetwork = require(ReplicatedStorage.Shared.TeleporterNetwork)
local Juice = require(ReplicatedFirst.UI.Juice)

local GameController = require(script.Parent.GameController)

local POPUP_NAME = "DayCompletedUI"

local DayEndController = {}

local function getReturnToLobbyButton(): GuiButton?
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local ui = playerGui:FindFirstChild("EdwardUis")
	local popup = ui and ui:FindFirstChild(POPUP_NAME)
	local bg = popup and popup:FindFirstChild("BGDayCompleted")
	local controlls = bg and bg:FindFirstChild("Controlls")
	local button = controlls and controlls:FindFirstChild("RETURN TO LOBBY ")
	if button and button:IsA("GuiButton") then
		return button
	end
	return nil
end

function DayEndController.Init()
	RoundNetwork.DayResults:Client():On(function(results: any)
		Juice.OpenPopup(POPUP_NAME)

		local handler = Juice.GetPopupHandler(POPUP_NAME) :: any
		if handler and handler.Reveal then
			handler:Reveal(results)
		end
	end)

	-- Safety net: if the round moves on (next day starts, or the game ends) while this is
	-- still up, don't leave the player staring at a stale tally.
	GameController.onChange(function(new)
		if new == "DAY_RUNNING" or new == "GAME_OVER" or new == "GAME_WIN" then
			Juice.ClosePopup(POPUP_NAME)
		end
	end)

	local returnButton = getReturnToLobbyButton()
	if returnButton then
		returnButton.Activated:Connect(function()
			TeleporterNetwork.ReturnToLobby:Client():Fire()
		end)
	end
end

function DayEndController.Start() end

return DayEndController
