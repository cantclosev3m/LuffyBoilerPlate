--!strict
-- Initialises Cmdr on the server. Registers Roblox's built-in default commands, then any
-- project-specific commands found in CmdrCommands folders anywhere under ServerStorage.
--
-- Lives in server-shared because both places need Cmdr. It previously existed as two
-- near-identical copies (src/server + src/game/server); dev.project.json mounts both trees,
-- so RegisterDefaultCommands ran twice and only one copy ever reached Start.
--
-- Command discovery is a scan rather than a fixed sibling path because the folder sits at a
-- different depth per place: the lobby has none, the game place has ServerStorage.Server
-- .CmdrCommands, and dev mounts the game tree under a different name again.
--
-- Default hotkey to open the console is `;` (client rebinds it — see CmdrController).
-- Add a Cmdr:BeforeRun hook here to restrict commands to specific users in production.
local ServerStorage = game:GetService("ServerStorage")

local Cmdr = require(game.ReplicatedStorage.Packages.Cmdr)

local CmdrService = {}

function CmdrService.Init()
	Cmdr:RegisterDefaultCommands()

	for _, desc in ServerStorage:GetDescendants() do
		if desc:IsA("Folder") and desc.Name == "CmdrCommands" then
			Cmdr:RegisterCommandsIn(desc)
		end
	end
end

function CmdrService.Start() end

return CmdrService
