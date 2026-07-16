--!strict
-- Preloads every asset referenced anywhere in the player's UI (images, custom fonts, etc.)
-- so popups/menus don't show a half-loaded flash of blank icons the first time they open,
-- instead of each asset lazily loading the moment it's actually rendered.
--
-- Runs twice in the background, client-only: once immediately for everything already cloned
-- from StarterGui, and once again a few seconds later for anything mounted dynamically (the
-- React-rendered widgets UIController portals into PlayerGui aren't real Instances - and
-- therefore have nothing for PreloadAsync to inspect - until they've actually mounted).
--
-- A future loading screen can gate on GuiPreloader.await()/isFinished() instead of firing
-- this blind like GuiPreloadController currently does.
local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")

local Shared = script.Parent
local RunContext = require(Shared.RunContext)

local SECOND_PASS_DELAY = 3

local GuiPreloader = {}

local finished = false

local function preload(instances: { Instance })
	local ok, err = pcall(function()
		ContentProvider:PreloadAsync(instances)
	end)
	if not ok then
		warn("[GuiPreloader] PreloadAsync failed:", err)
	end
end

if RunContext.IsClient then
	task.spawn(function()
		preload(StarterGui:GetDescendants())

		local player = Players.LocalPlayer
		local playerGui = player and player:FindFirstChild("PlayerGui")
		if playerGui then
			task.wait(SECOND_PASS_DELAY)
			preload(playerGui:GetDescendants())
		end

		finished = true
	end)
else
	finished = true
end

function GuiPreloader.isFinished(): boolean
	return finished
end

-- Yields until preloading finishes (no-ops immediately if already done).
function GuiPreloader.await()
	while not finished do
		task.wait()
	end
end

return GuiPreloader
