--!strict
-- Owns the Day Progression popup's networking + auto-close timing. The popup itself
-- (StarterGui.EdwardUis.DayProgressionUI, tagged UIPopup) is driven by src/client/UI/Juice/
-- Popups/DayProgressionUI.luau, which knows nothing about Remotes - this Controller fetches
-- the transition data, opens the popup, hands it over, then closes it back out itself after
-- a fixed hold. Unlike DayCompletedUI there's no CONTINUE button - it plays out and dismisses
-- on its own while the new day is already running underneath.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ReplicatedFirst = game:GetService("ReplicatedFirst")

local RoundNetwork = require(ReplicatedStorage.Shared.Round.RoundNetwork)
local Juice = require(ReplicatedFirst.UI.Juice)

local POPUP_NAME = "DayProgressionUI"

-- Comfortably longer than DayProgressionUI.luau's Reveal sequence (~4.6s of animation plus
-- its own trailing hold) so the popup never gets yanked away mid-beat.
local AUTO_CLOSE_DELAY = 5.8

local DayProgressionController = {}

function DayProgressionController.Init()
	RoundNetwork.DayProgression:Client():On(function(progression: any)
		Juice.OpenPopup(POPUP_NAME)

		local handler = Juice.GetPopupHandler(POPUP_NAME) :: any
		if handler and handler.Reveal then
			handler:Reveal(progression)
		end

		task.delay(AUTO_CLOSE_DELAY, function()
			Juice.ClosePopup(POPUP_NAME)
		end)
	end)
end

function DayProgressionController.Start() end

return DayProgressionController
