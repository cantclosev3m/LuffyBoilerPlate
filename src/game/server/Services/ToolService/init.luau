--!strict
-- ToolService — routes Tool.Activate events to per-tool server handlers.
-- Drop a ModuleScript into the Tools/ subfolder named after the tool.
-- Each handler must return a table with at least: onActivate(player: Player).
-- For tools that need richer server logic, give them a dedicated Service instead.
local ToolService = {}

local Players = game:GetService("Players")

local Shared = game.ReplicatedStorage.Shared
local ToolNetwork = require(Shared.ToolNetwork)

export type ServerToolHandler = {
	onActivate: (player: Player) -> (),
}

local handlers: { [string]: ServerToolHandler } = {}

local toolsFolder = script:FindFirstChild("Tools")
if toolsFolder then
	for _, mod in toolsFolder:GetChildren() do
		if mod:IsA("ModuleScript") then
			handlers[mod.Name] = require(mod) :: ServerToolHandler
		end
	end
end

function ToolService.Init()
	ToolNetwork.Activate:Server():On(function(player: Player, toolName: string)
		local char = player.Character
		if not char then return end
		if not char:FindFirstChild(toolName) then return end

		local handler = handlers[toolName]
		if not handler then return end

		handler.onActivate(player)
	end)
end

function ToolService.Start() end

return ToolService
