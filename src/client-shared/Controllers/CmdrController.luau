--!strict
-- Activates the Cmdr client GUI.
-- Cmdr's server init moves CmdrClient to ReplicatedStorage at runtime — we
-- WaitForChild here so we don't race against that replication.
--
-- Lives in client-shared because both places need Cmdr. It previously existed as two
-- byte-identical copies (src/client + src/game/client); dev.project.json mounts both trees,
-- so it was required and initialised twice in the combined dev place.
local CmdrController = {}

function CmdrController.Init()
	local Cmdr = require(game.ReplicatedStorage:WaitForChild("CmdrClient")) :: any
	Cmdr:SetActivationKeys({ Enum.KeyCode.F3 })
end

function CmdrController.Start() end

return CmdrController
