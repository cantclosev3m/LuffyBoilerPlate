--!strict
-- Initialises Cmdr on the server. Registers Roblox's built-in default commands,
-- then registers game-specific commands from the sibling CmdrCommands folder.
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
