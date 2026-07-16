--!strict
-- Thin trigger for src/shared/GuiPreloader.luau's background preload - requiring the module
-- below is what kicks off its task.spawn; see that module for what's preloaded and why. It
-- gets its own dedicated Controller (rather than piggybacking on an unrelated one) purely so
-- the boot sequence and its role are easy to find later.
--
-- Lives under src/client/UI/ (next to UIJuiceController), not src/client/Controllers/ -
-- game.project.json only maps src/game/client/Controllers into the Game place's
-- ReplicatedFirst.Controllers, so anything placed in src/client/Controllers/ (like
-- TeleporterController) never syncs there at all. UI/ is the one client-side location every
-- project file (default/dev/game) actually includes.
local Shared = game.ReplicatedStorage.Shared
require(Shared.GuiPreloader)

local GuiPreloadController = {}

function GuiPreloadController.Init() end
function GuiPreloadController.Start() end

return GuiPreloadController
