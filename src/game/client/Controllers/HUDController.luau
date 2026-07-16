--!strict
-- Drives all persistent HUD elements: clock, score, day number, state label, cash.
-- Reads ValueObjects/PlayerDataController directly — no polling, all signal-driven.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local GameController = require(script.Parent.GameController)
local PlayerDataController = require(script.Parent.PlayerDataController)

local localPlayer = Players.LocalPlayer

local HUDController = {}

-- Rolling our own curve instead of a TweenService EasingStyle - none of the built-in
-- presets (even Exponential) crawl hard enough into the final value. t^CASH_EASE_POWER
-- pushes almost the entire count into the first fraction of the duration, leaving a long,
-- clearly-visible slow crawl for the rest.
local CASH_COUNT_DURATION = 1.6
local CASH_EASE_POWER = 8

local function easeOutPower(t: number): number
	return 1 - (1 - t) ^ CASH_EASE_POWER
end

local function formatTime(seconds: number): string
	local m = math.floor(seconds / 60)
	local s = seconds % 60
	return string.format("%d:%02d", m, s)
end

-- "$1,234,567" - matches the art's own placeholder text format exactly.
local function formatCash(amount: number): string
	local sign = amount < 0 and "-" or ""
	local whole = tostring(math.floor(math.abs(amount)))
	local withCommas = whole:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
	return `{sign}${withCommas}`
end

local function setupCashDisplay()
	local playerGui = localPlayer:WaitForChild("PlayerGui")
	local cashLabel = playerGui
		:WaitForChild("EdwardUis")
		:WaitForChild("HUD")
		:WaitForChild("Cash")
		:WaitForChild("CashHolder")
		:WaitForChild("TextLabel1") :: TextLabel

	-- A hidden NumberValue is what actually gets driven; the label's Text is derived from
	-- it every step, so the easing curve lives in one place and we just format the result.
	local counter = Instance.new("NumberValue")
	counter.Value = 0

	local lastCoins: number? = nil
	local countThread: thread? = nil

	counter:GetPropertyChangedSignal("Value"):Connect(function()
		cashLabel.Text = formatCash(counter.Value)
	end)

	local function animateTo(fromValue: number, toValue: number)
		if countThread then
			task.cancel(countThread)
		end

		local startClock = os.clock()
		countThread = task.spawn(function()
			while true do
				local t = math.clamp((os.clock() - startClock) / CASH_COUNT_DURATION, 0, 1)
				counter.Value = fromValue + (toValue - fromValue) * easeOutPower(t)
				if t >= 1 then
					break
				end
				RunService.Heartbeat:Wait()
			end
			countThread = nil
		end)
	end

	local function setCoins(coins: number)
		if lastCoins == coins then
			return
		end

		if lastCoins == nil then
			-- First value we've ever seen (join/HUD just loaded) - snap, don't animate.
			counter.Value = coins
		else
			animateTo(counter.Value, coins)
		end

		lastCoins = coins
	end

	PlayerDataController.Changed:Connect(function(data)
		setCoins(data.Coins)
	end)

	local existing = PlayerDataController.get()
	if existing then
		setCoins(existing.Coins)
	end
end

function HUDController.Init()
	local clockValue = GameController.getClockValue()
	local scoreValue = localPlayer:WaitForChild("RoundScore") :: IntValue

	-- Clock display
	clockValue:GetPropertyChangedSignal("Value"):Connect(function()
		-- TODO: update your clock TextLabel here
		-- e.g. HUD.ClockLabel.Text = formatTime(clockValue.Value)
		local _ = formatTime(clockValue.Value)
	end)

	-- Score display
	scoreValue:GetPropertyChangedSignal("Value"):Connect(function()
		-- TODO: update score label
		-- e.g. HUD.ScoreLabel.Text = tostring(scoreValue.Value)
	end)

	setupCashDisplay()

	-- State-driven HUD visibility
	GameController.onChange(function(new, _old)
		if new == "DAY_RUNNING" then
			-- show clock, hide clearing label
		elseif new == "EVENT_PAUSED" then
			-- show event overlay frame
		elseif new == "DAY_CLEARING" then
			-- hide clock, show "Clear remaining!" label
		elseif new == "LOBBY" then
			-- hide everything game-related
		end
	end)
end

function HUDController.Start() end

return HUDController
