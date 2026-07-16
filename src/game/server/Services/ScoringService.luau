--!strict
local Players = game:GetService("Players")
local ServerStorage = game:GetService("ServerStorage")

local RoundService      = require(ServerStorage.Server.Services.RoundService)
local RoundNetwork      = require(game.ReplicatedStorage.Shared.Round.RoundNetwork)
local PlayerDataService = require(ServerStorage.ServerShared.Services.PlayerDataService)

local POINTS = {
	CLEAR_CLEAN    =  10,
	CLEAR_INFECTED = -20,
	JAIL_INFECTED  =  25,
	JAIL_CLEAN     = -15,
}

-- Placeholder/tunable, same spirit as the preset economy numbers in Classes.luau - not
-- final balance, just enough for CASHEARNEDBox on the Day Completed screen to show
-- something proportional to how well the day went.
local CASH_PER_POINT = 0.1

-- How long the round waits at DAY_END before auto-advancing. Must stay comfortably longer
-- than the Day Completed popup's tally reveal (~8s, see DayCompletedUI.luau's Reveal timing
-- constants) so players aren't cut off mid-animation, plus leave time to actually read it.
-- Counts from when the popup actually opens (i.e. after DAY_END_BREATHER has already elapsed).
local RESULTS_DISPLAY_TIME = 14

-- Quiet beat with nothing happening right as the day ends, before the Day Completed popup
-- pops up - a breather so the tally doesn't slam in the instant the clock runs out.
local DAY_END_BREATHER = 7

-- Same idea for the other end: once the round actually advances to the new day, wait a beat
-- before DayProgressionUI pops up, instead of it appearing the instant the day starts.
local DAY_START_BREATHER = 7

type DayStats = {
	checked: number,
	mistakes: number,
	infectedCaught: number,
}

local scores: { [Player]: number } = {}
local stats: { [Player]: DayStats } = {}

local ScoringService = {}

local function getScoreValue(player: Player): IntValue?
	return player:FindFirstChild("RoundScore") :: IntValue?
end

function ScoringService.addPoints(player: Player, delta: number)
	if not scores[player] then return end
	local multiplier = RoundService.getDayConfig().pointsMultiplier or 1
	local adjusted = math.round(delta * multiplier)
	scores[player] = scores[player] + adjusted
	local sv = getScoreValue(player)
	if sv then sv.Value = scores[player] end
end

function ScoringService.getScore(player: Player): number
	return scores[player] or 0
end

function ScoringService.onGateResult(player: Player, infected: boolean)
	local stat = stats[player]
	if stat then
		stat.checked += 1
		if infected then
			stat.mistakes += 1
		end
	end

	if infected then
		ScoringService.addPoints(player, POINTS.CLEAR_INFECTED)
		RoundNetwork.GateResult:Server():Fire(player, { correct = false, delta = POINTS.CLEAR_INFECTED })
	else
		ScoringService.addPoints(player, POINTS.CLEAR_CLEAN)
		RoundNetwork.GateResult:Server():Fire(player, { correct = true, delta = POINTS.CLEAR_CLEAN })
	end
end

function ScoringService.onJailResult(player: Player, infected: boolean)
	local stat = stats[player]
	if stat then
		stat.checked += 1
		if infected then
			stat.infectedCaught += 1
		else
			stat.mistakes += 1
		end
	end

	if infected then
		ScoringService.addPoints(player, POINTS.JAIL_INFECTED)
		RoundNetwork.JailResult:Server():Fire(player, { correct = true, delta = POINTS.JAIL_INFECTED })
	else
		ScoringService.addPoints(player, POINTS.JAIL_CLEAN)
		RoundNetwork.JailResult:Server():Fire(player, { correct = false, delta = POINTS.JAIL_CLEAN })
	end
end

-- Called by RoundService listener at DAY_END
function ScoringService.evaluateDay()
	local config = RoundService.getDayConfig()
	local threshold = config.scoreThreshold
	local goalDescription = config.goalDescription or `Reach a checkpoint score of {threshold}`

	local allPassed = true
	for _, score in scores do
		if score < threshold then
			allPassed = false
			break
		end
	end

	-- A global fact about the round (same for every player), not per-player - hasNextDay is
	-- only true if the round is actually about to advance, i.e. everyone passed and this
	-- wasn't the last configured day.
	local hasNextDay = allPassed and RoundService.hasNextDay()
	local previousDay = RoundService.getDay()
	local pendingCash: { [Player]: number } = {}

	for player, score in scores do
		local passed = score >= threshold
		local stat = stats[player] or { checked = 0, mistakes = 0, infectedCaught = 0 }
		local cashEarned = math.max(0, math.round(score * CASH_PER_POINT))

		if cashEarned > 0 then
			PlayerDataService.update(player, function(data)
				local new = table.clone(data)
				new.Coins = data.Coins + cashEarned
				return new
			end)
		end

		pendingCash[player] = cashEarned

		RoundNetwork.DayResults:Server():Fire(player, {
			day = previousDay,
			score = score,
			threshold = threshold,
			passed = passed,
			checked = stat.checked,
			mistakes = stat.mistakes,
			infectedCaught = stat.infectedCaught,
			cashEarned = cashEarned,
			goalDescription = goalDescription,
			hasNextDay = hasNextDay,
			nextDayHint = config.nextDayHint,
		})
	end

	if config.onDayEnd then
		task.spawn(config.onDayEnd, allPassed)
	end

	-- Long enough for the Day Completed popup's full tally reveal (~5s, see
	-- DayCompletedUI.luau's Reveal) to finish before the round moves on and
	-- DayEndController force-closes the popup out from under it.
	task.delay(RESULTS_DISPLAY_TIME, function()
		RoundService.advanceDay(allPassed)

		-- Only fires when the round actually moved to a new day - never on the very first
		-- day (no "previous day" to show catching up), never on a fail/game-win.
		if hasNextDay then
			local newDay = RoundService.getDay()
			task.delay(DAY_START_BREATHER, function()
				for player, cashEarned in pendingCash do
					RoundNetwork.DayProgression:Server():Fire(player, {
						previousDay = previousDay,
						newDay = newDay,
						cashEarned = cashEarned,
						nextDayHint = config.nextDayHint,
					})
				end
			end)
		end
	end)
end

function ScoringService.Init()
	local function setupPlayer(player: Player)
		scores[player] = 0
		stats[player] = { checked = 0, mistakes = 0, infectedCaught = 0 }
		local sv = Instance.new("IntValue")
		sv.Name = "RoundScore"
		sv.Value = 0
		sv.Parent = player
	end

	local function cleanupPlayer(player: Player)
		scores[player] = nil
		stats[player] = nil
	end

	Players.PlayerAdded:Connect(setupPlayer)
	Players.PlayerRemoving:Connect(cleanupPlayer)
	for _, p in Players:GetPlayers() do setupPlayer(p) end

	RoundService.onChange(function(new, old)
		if new == "DAY_RUNNING" and (old == "LOBBY" or old == "DAY_END") then
			-- Reset scores/stats for new day
			for player in scores do
				scores[player] = 0
				stats[player] = { checked = 0, mistakes = 0, infectedCaught = 0 }
				local sv = getScoreValue(player)
				if sv then sv.Value = 0 end
			end
		elseif new == "DAY_END" then
			task.delay(DAY_END_BREATHER, ScoringService.evaluateDay)
		end
	end)
end

function ScoringService.Start() end

return ScoringService
