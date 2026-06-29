--!strict
local Players = game:GetService("Players")
local ReplicatedFirst = game:GetService("ReplicatedFirst")
local UserInputService = game:GetService("UserInputService")

local UI = ReplicatedFirst.UI
local React = require(UI.Common.React)
local ReactRoblox = require(UI.Common.ReactRoblox)
local RootState = require(UI.Common.RootState)
local InspectorPanel = require(UI.Widgets.InspectorPanel)

local DebugNetwork = require(game.ReplicatedStorage.Shared.Debug.DebugNetwork)

local localPlayer = Players.LocalPlayer

local DebugInspectorController = {}

local root: ReactRoblox.RootType? = nil
local gui: ScreenGui? = nil
local clickModeActive = false

local currentEntityName = ""
local currentFields: { InspectorPanel.DebugField } = {}

local function renderPanel()
	local r = root
	if not r then return end

	local rootRef = React.createRef()

	local panel = React.createElement(InspectorPanel, {
		entityName = currentEntityName,
		fields = currentFields,
		onClose = function()
			DebugNetwork.ToServer:FireServer({ type = "Close" })
			r:render(React.createElement(React.Fragment, {}))
		end,
	})

	r:render(React.createElement("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ref = rootRef,
	}, {
		Driver = React.createElement(RootState.Driver, { Root = rootRef }, panel),
	}))
end

local function mountGui()
	if gui then return end

	local newGui = Instance.new("ScreenGui")
	newGui.Name = "DebugInspector"
	newGui.ResetOnSpawn = false
	newGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	newGui.IgnoreGuiInset = true
	newGui.Parent = localPlayer.PlayerGui

	local container = Instance.new("Frame")
	container.Name = "Root"
	container.Size = UDim2.fromScale(1, 1)
	container.BackgroundTransparency = 1
	container.Parent = newGui

	root = ReactRoblox.createRoot(container)
	gui = newGui
end

local function findInspectableAncestor(instance: Instance): Instance?
	local current: Instance? = instance
	while current do
		if current:IsA("Model") and current ~= workspace then
			return current
		end
		current = current.Parent
	end
	return nil
end

local clickConn: RBXScriptConnection? = nil

local function enterClickMode()
	clickModeActive = true
	if clickConn then clickConn:Disconnect() end

	clickConn = UserInputService.InputBegan:Connect(function(input: InputObject, gpe: boolean)
		if gpe or input.UserInputType ~= Enum.UserInputType.MouseButton1 then return end
		if not clickModeActive then return end

		clickModeActive = false
		if clickConn then
			clickConn:Disconnect()
			clickConn = nil
		end

		local camera = workspace.CurrentCamera
		local unitRay = camera:ScreenPointToRay(input.Position.X, input.Position.Y)
		local params = RaycastParams.new()
		params.FilterDescendantsInstances = { localPlayer.Character }
		params.FilterType = Enum.RaycastFilterType.Exclude
		local result = workspace:Raycast(unitRay.Origin, unitRay.Direction * 500, params)

		if result then
			local entity = findInspectableAncestor(result.Instance)
			if entity then
				DebugNetwork.ToServer:FireServer({ type = "ClickedEntity", entityName = entity.Name })
			end
		end
	end)
end

local function exitClickMode()
	clickModeActive = false
	if clickConn then
		clickConn:Disconnect()
		clickConn = nil
	end
end

function DebugInspectorController.Init()
	DebugNetwork.ToClient.OnClientEvent:Connect(function(msg: { type: string, [string]: any })
		if msg.type == "Open" then
			mountGui()
			currentEntityName = msg.entityName
			renderPanel()

		elseif msg.type == "Update" then
			if not gui then return end
			currentFields = msg.fields
			renderPanel()

		elseif msg.type == "EnterClickMode" then
			enterClickMode()

		elseif msg.type == "Error" then
			warn("[DebugInspector]", msg.message)
		end
	end)
end

function DebugInspectorController.Start() end

DebugInspectorController.exitClickMode = exitClickMode

return DebugInspectorController
