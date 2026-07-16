--!strict
-- Auto-booted by Bootstrapper (Instance name ends in "Controller"). Discovers tagged
-- Instances anywhere under PlayerGui/StarterGui - hand-built or otherwise - and wires
-- hover/click/keybind/popup-toggle juice onto them, plus world-space Interactable
-- ProximityPrompts that open a popup the same way a UIButton would. See
-- src/client/UI/Juice/ for the underlying library; this module is just the
-- CollectionService discovery/wiring glue.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local UI = script.Parent
local Shared = game:GetService("ReplicatedStorage").Shared
local Spr = require(Shared.Spr)

local Juice = require(UI.Juice)
local Config = require(UI.Juice.Config)
local HoverAnimations = require(UI.Juice.HoverAnimations)
local ClickAnimations = require(UI.Juice.ClickAnimations)
local ClickBehaviors = require(UI.Juice.ClickBehaviors)
local Blur = require(UI.Juice.Blur)
local Camera = require(UI.Juice.Camera)
local Tabs = require(UI.Juice.Tabs)

type ButtonState = Config.ButtonState

local UIJuiceController = {}

local buttonStates: { [GuiButton]: ButtonState } = {}
local buttonConnections: { [Instance]: { RBXScriptConnection } } = {}
local popupCloseWired: { [Instance]: boolean } = {}
local tabButtonWired: { [Instance]: boolean } = {}
local interactableWired: { [Instance]: boolean } = {}

-- A button can be tagged both UIButton (juice) and UIPopupClose (dismiss its popup) at
-- once - e.g. ShopMenuUI's Close button - so connections accumulate per-instance rather
-- than being owned exclusively by whichever tag's setup ran first.
local function getConnections(instance: Instance): { RBXScriptConnection }
	local connections = buttonConnections[instance]
	if not connections then
		connections = {}
		buttonConnections[instance] = connections
	end
	return connections
end

local function findAncestorWithTag(instance: Instance, tag: string): GuiObject?
	local current = instance.Parent
	while current do
		if CollectionService:HasTag(current, tag) then
			return current :: GuiObject
		end
		current = current.Parent
	end
	return nil
end

local function findDescendantWithTag(root: Instance, tag: string): GuiObject?
	for _, descendant in root:GetDescendants() do
		if CollectionService:HasTag(descendant, tag) then
			return descendant :: GuiObject
		end
	end
	return nil
end

-- Shared by UIButton clicks and Interactable ProximityPrompts - both just read
-- OpensPopup/SelectTab off whichever Instance triggered them.
local function openPopupFromAttributes(instance: Instance)
	local popupName = instance:GetAttribute(Config.Attributes.OpensPopup)
	if type(popupName) ~= "string" then
		return
	end

	Juice.TogglePopup(popupName)

	local selectTab = instance:GetAttribute(Config.Attributes.SelectTab)
	if type(selectTab) == "string" then
		local popupInstance = Juice.GetPopupInstance(popupName)
		local tabGroup = popupInstance and findDescendantWithTag(popupInstance, Config.Tags.TabGroup)
		if tabGroup then
			Tabs.Select(tabGroup, selectTab)
		end
	end
end

local function activateButton(button: GuiButton)
	local startSize = button.Size
	local hasImageColor = button:IsA("ImageButton") or button:IsA("ImageLabel")

	local state: ButtonState = {
		StartSize = startSize,
		HoverTarget = Config.ScaleUDim2(startSize, Config.GetSizeMultiplier(button)),
		StartImageColor = if hasImageColor then (button :: any).ImageColor3 else nil,
		Hovered = false,
		ToggleState = false,
	}
	buttonStates[button] = state

	local behaviorDef = ClickBehaviors.Get(button:GetAttribute(Config.Attributes.ClickBehavior) :: string?)
	if behaviorDef then
		behaviorDef.Initialize(button)
	end

	local function triggerClick()
		local clickDef = ClickAnimations.Get(button:GetAttribute(Config.Attributes.ClickAnimation) :: string?)
		if clickDef then
			clickDef.Click(button, state)
		end

		openPopupFromAttributes(button)

		local clickBehaviorDef = ClickBehaviors.Get(button:GetAttribute(Config.Attributes.ClickBehavior) :: string?)
		if clickBehaviorDef then
			state.ToggleState = not state.ToggleState
			clickBehaviorDef.Toggle(button, state.ToggleState)
		end
	end

	local connections = getConnections(button)

	table.insert(
		connections,
		button.MouseEnter:Connect(function()
			state.Hovered = true
			local hoverDef = HoverAnimations.Get(button:GetAttribute(Config.Attributes.HoverAnimation) :: string?)
			if hoverDef then
				hoverDef.MouseEnter(button, state)
			end
		end)
	)

	table.insert(
		connections,
		button.MouseLeave:Connect(function()
			state.Hovered = false
			local hoverDef = HoverAnimations.Get(button:GetAttribute(Config.Attributes.HoverAnimation) :: string?)
			if hoverDef then
				hoverDef.MouseLeave(button, state)
			end
		end)
	)

	table.insert(connections, button.Activated:Connect(triggerClick))

	local keybind = button:GetAttribute(Config.Attributes.Keybind)
	local additionalKeybind = button:GetAttribute(Config.Attributes.AdditionalKeybind)

	if type(keybind) == "string" or type(additionalKeybind) == "string" then
		table.insert(
			connections,
			UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
				if gameProcessed or not input.KeyCode then
					return
				end
				if UserInputService:GetFocusedTextBox() then
					return
				end

				local keyName = input.KeyCode.Name
				if keyName == keybind or keyName == additionalKeybind then
					triggerClick()
				end
			end)
		)
	end

	table.insert(
		connections,
		button.Destroying:Connect(function()
			Spr.stop(button)
			buttonStates[button] = nil
		end)
	)
end

local function deactivateButton(button: Instance)
	local connections = buttonConnections[button]
	if not connections then
		return
	end

	buttonConnections[button] = nil
	popupCloseWired[button] = nil
	tabButtonWired[button] = nil
	for _, conn in connections do
		conn:Disconnect()
	end

	if buttonStates[button :: GuiButton] then
		Spr.stop(button)
		buttonStates[button :: GuiButton] = nil
	end
end

local function setupButton(instance: Instance)
	if not instance:IsA("GuiButton") then
		return
	end
	if buttonStates[instance] then
		return
	end
	activateButton(instance)
end

local function setupPopupClose(instance: Instance)
	if not instance:IsA("GuiButton") then
		return
	end
	if popupCloseWired[instance] then
		return
	end
	popupCloseWired[instance] = true

	local connections = getConnections(instance)

	table.insert(
		connections,
		instance.Activated:Connect(function()
			local popupAncestor = findAncestorWithTag(instance, Config.Tags.Popup)
			if popupAncestor then
				Juice.ClosePopup(popupAncestor.Name)
			end
		end)
	)

	table.insert(
		connections,
		instance.Destroying:Connect(function()
			deactivateButton(instance)
		end)
	)
end

local function setupPopup(instance: Instance)
	if not instance:IsA("GuiObject") then
		return
	end
	Juice.RegisterPopupInstance(instance)
end

local function teardownPopup(instance: Instance)
	if not instance:IsA("GuiObject") then
		return
	end
	Juice.UnregisterPopupInstance(instance)
end

local function setupTabPanel(instance: Instance)
	if not instance:IsA("GuiObject") then
		return
	end
	local group = findAncestorWithTag(instance, Config.Tags.TabGroup)
	if group then
		Tabs.RegisterPanel(group, instance)
	end
end

local function setupTabButton(instance: Instance)
	if not instance:IsA("GuiButton") then
		return
	end
	if tabButtonWired[instance] then
		return
	end
	tabButtonWired[instance] = true

	local target = instance:GetAttribute(Config.Attributes.TabTarget)
	local group = findAncestorWithTag(instance, Config.Tags.TabGroup)
	if group and type(target) == "string" then
		Tabs.RegisterButton(group, instance, target)
	end

	local connections = getConnections(instance)

	table.insert(
		connections,
		instance.Activated:Connect(function()
			if group and type(target) == "string" then
				Tabs.Select(group, target)
			end
		end)
	)

	table.insert(
		connections,
		instance.Destroying:Connect(function()
			tabButtonWired[instance] = nil
			deactivateButton(instance)
		end)
	)
end

-- World-space equivalent of a UIButton click: walk up, hit E, open the popup its
-- OpensPopup/SelectTab attributes name. Juice's own Blur/Camera already fire on any popup
-- open, so this needs no separate blur/FOV effect of its own.
local function setupInteractable(instance: Instance)
	if interactableWired[instance] then
		return
	end

	local prompt = instance:FindFirstChildWhichIsA("ProximityPrompt", true)
	if not prompt then
		return
	end
	interactableWired[instance] = true

	local connections = getConnections(instance)

	table.insert(
		connections,
		prompt.Triggered:Connect(function(player: Player)
			if player == Players.LocalPlayer then
				openPopupFromAttributes(instance)
			end
		end)
	)

	table.insert(
		connections,
		instance.Destroying:Connect(function()
			interactableWired[instance] = nil
			deactivateButton(instance)
		end)
	)
end

function UIJuiceController.Init()
	Blur.Init()
	Camera.Init()
end

function UIJuiceController.Start()
	for _, instance in CollectionService:GetTagged(Config.Tags.Button) do
		setupButton(instance)
	end
	CollectionService:GetInstanceAddedSignal(Config.Tags.Button):Connect(setupButton)
	CollectionService:GetInstanceRemovedSignal(Config.Tags.Button):Connect(deactivateButton)

	for _, instance in CollectionService:GetTagged(Config.Tags.Popup) do
		setupPopup(instance)
	end
	CollectionService:GetInstanceAddedSignal(Config.Tags.Popup):Connect(setupPopup)
	CollectionService:GetInstanceRemovedSignal(Config.Tags.Popup):Connect(teardownPopup)

	for _, instance in CollectionService:GetTagged(Config.Tags.PopupClose) do
		setupPopupClose(instance)
	end
	CollectionService:GetInstanceAddedSignal(Config.Tags.PopupClose):Connect(setupPopupClose)
	CollectionService:GetInstanceRemovedSignal(Config.Tags.PopupClose):Connect(deactivateButton)

	-- Panels must register before buttons can select them, so a group's default tab is
	-- already resolved by the time anything tries to switch to it.
	for _, instance in CollectionService:GetTagged(Config.Tags.TabPanel) do
		setupTabPanel(instance)
	end
	CollectionService:GetInstanceAddedSignal(Config.Tags.TabPanel):Connect(setupTabPanel)

	for _, instance in CollectionService:GetTagged(Config.Tags.TabButton) do
		setupTabButton(instance)
	end
	CollectionService:GetInstanceAddedSignal(Config.Tags.TabButton):Connect(setupTabButton)
	CollectionService:GetInstanceRemovedSignal(Config.Tags.TabButton):Connect(deactivateButton)

	for _, instance in CollectionService:GetTagged(Config.Tags.Interactable) do
		setupInteractable(instance)
	end
	CollectionService:GetInstanceAddedSignal(Config.Tags.Interactable):Connect(setupInteractable)
	CollectionService:GetInstanceRemovedSignal(Config.Tags.Interactable):Connect(deactivateButton)
end

return UIJuiceController
