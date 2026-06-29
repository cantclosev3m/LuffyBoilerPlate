--!strict
-- Initialises Cmdr on the server. Registers Roblox's built-in default commands,
-- then registers any project-specific commands from a sibling CmdrCommands folder
-- if one exists (game place has it; lobby does not — both call this same module).
--
-- Default hotkey to open the console is `;`.
-- Add a Cmdr:BeforeRun hook here to restrict commands to specific users in production.
local CmdrService = {}

local Cmdr = require(game.ReplicatedStorage.Packages.Cmdr)

function CmdrService.Init()
	Cmdr:RegisterDefaultCommands()

	local commandsFolder = script.Parent.Parent:FindFirstChild("CmdrCommands")
	if commandsFolder then
		Cmdr:RegisterCommandsIn(commandsFolder)
	end
end

function CmdrService.Start() end

return CmdrService
