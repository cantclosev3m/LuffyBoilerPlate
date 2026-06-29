--!strict
-- ToolController — viewmodel + input owner for non-gun tools.
-- GunController claims tools in GunConfigs; this controller claims everything
-- else that has a ViewModelTools entry.
-- Per-tool behaviour lives in Tools/<ToolName>.luau handler modules.
local ToolController = {}

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local Shared = game.ReplicatedStorage.Shared
local RunContext = require(Shared.RunContext)
local GunConfigs = require(Shared.GunConfigs)
local ToolViewModel = require(script.ToolViewModel)

local player = Players.LocalPlayer
local viewModelTools = game.ReplicatedStorage.Resources.ViewModelTools

-- ─── Handler registry ─────────────────────────────────────────────────────────

export type ClientToolHandler = {
	noViewModel: boolean?,  -- set true to skip viewmodel creation entirely
	onEquip: (viewmodel: ToolViewModel.ToolViewModel?) -> (),
	onUnequip: () -> (),
	onInputBegan: ((input: InputObject, gameProcessed: boolean) -> ())?,
	onInputEnded: ((input: InputObject, gameProcessed: boolean) -> ())?,
}

local handlers: { [string]: ClientToolHandler } = {}

local toolsFolder = script:FindFirstChild("Tools")
if toolsFolder then
	for _, mod in (toolsFolder :: Instance):GetChildren() do
		if mod:IsA("ModuleScript") then
			handlers[mod.Name] = require(mod) :: ClientToolHandler
		end
	end
end

-- ─── State ────────────────────────────────────────────────────────────────────

local activeToolName: string? = nil
local activeViewModel: ToolViewModel.ToolViewModel? = nil

-- ─── Helpers ─────────────────────────────────────────────────────────────────

local function isHandledTool(name: string): boolean
	if GunConfigs[name] then return false end
	if handlers[name] then return true end
	return viewModelTools:FindFirstChild(name) ~= nil
end

local function equipTool(name: string)
	if activeToolName == name then return end

	if activeToolName then
		local oldHandler = handlers[activeToolName]
		if oldHandler then
			oldHandler.onUnequip()
		end
	end

	local handler = handlers[name]
	local needsViewModel = not (handler and handler.noViewModel)

	if needsViewModel then
		if activeViewModel then
			activeViewModel:SwapTool(name)
		else
			activeViewModel = ToolViewModel.new(name)
		end
	elseif activeViewModel then
		activeViewModel:Destroy()
		activeViewModel = nil
	end

	activeToolName = name

	if handler then
		handler.onEquip(activeViewModel)
	end
end

local function unequipTool()
	if not activeToolName then return end

	local handler = handlers[activeToolName]
	if handler then
		handler.onUnequip()
	end

	if activeViewModel then
		activeViewModel:Destroy()
		activeViewModel = nil
	end
	activeToolName = nil
end

-- ─── Character watching ───────────────────────────────────────────────────────

local function watchCharacter(char: Model)
	for _, child in char:GetChildren() do
		if child:IsA("Tool") and isHandledTool(child.Name) then
			equipTool(child.Name)
			break
		end
	end

	char.ChildAdded:Connect(function(child)
		if child:IsA("Tool") and isHandledTool(child.Name) then
			equipTool(child.Name)
		end
	end)

	char.ChildRemoved:Connect(function(child)
		if activeToolName and child.Name == activeToolName then
			unequipTool()
		end
	end)
end

-- ─── Lifecycle ────────────────────────────────────────────────────────────────

function ToolController.Init() end

function ToolController.Start()
	local char = player.Character
	if char then
		watchCharacter(char)
	end

	player.CharacterAdded:Connect(function(newChar)
		if activeToolName then
			unequipTool()
		end
		watchCharacter(newChar)
	end)

	UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
		if activeToolName then
			local handler = handlers[activeToolName]
			if handler and handler.onInputBegan then
				handler.onInputBegan(input, gameProcessed)
			end
		end

		if RunContext.IsStudio and not gameProcessed and input.KeyCode == Enum.KeyCode.G then
			if activeToolName then
				unequipTool()
			else
				local first = viewModelTools:GetChildren()[1]
				if first then
					equipTool(first.Name)
				end
			end
		end
	end)

	UserInputService.InputEnded:Connect(function(input: InputObject, gameProcessed: boolean)
		if not activeToolName then return end
		local handler = handlers[activeToolName]
		if handler and handler.onInputEnded then
			handler.onInputEnded(input, gameProcessed)
		end
	end)
end

return ToolController
