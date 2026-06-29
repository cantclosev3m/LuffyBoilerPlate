--!strict
-- Activates the Cmdr client GUI.
-- Cmdr's server init moves CmdrClient to ReplicatedStorage at runtime — we
-- WaitForChild here so we don't race against that replication.
local CmdrController = {}

function CmdrController.Init()
	local Cmdr = require(game.ReplicatedStorage:WaitForChild("CmdrClient")) :: any
	Cmdr:SetActivationKeys({ Enum.KeyCode.F3 }) -- tilde / backtick key
end

function CmdrController.Start() end

return CmdrController
