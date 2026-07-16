--!strict
-- Generic tab-switching, independent of Popup open/close so any popup (or non-popup UI)
-- can use it: tag a container UITabGroup (optionally with DefaultTab/TabOrder attributes),
-- tag each switchable content Frame UITabPanel, and tag each switch button UITabButton
-- with a TabTarget attribute naming which panel to show.
--
-- Direction is order-aware: if the group has a TabOrder attribute (comma-separated panel
-- names in left-to-right sequence, e.g. "Gamepasses,Weapons,Tools,VIP"), moving to a later
-- tab slides the outgoing panel left and brings the new one in from the right; moving to
-- an earlier tab does the reverse. A panel absent from TabOrder (e.g. reached from a side
-- entrance, not part of the linear sequence) just falls back to entering from the right.
--
-- A UITabButton can also carry SelectedTabImage/UnselectedTabImage attributes - its Image
-- swaps between them as its tab becomes active/inactive. Both optional; a button with
-- neither just never changes image.
local Shared = game:GetService("ReplicatedStorage").Shared
local Spr = require(Shared.Spr)
local Config = require(script.Parent.Config)

local Tabs = {}

type GroupState = {
	Active: string?,
	Panels: { [string]: GuiObject },
	RestPosition: { [string]: UDim2 },
	Order: { [string]: number }?,
	Buttons: { [string]: GuiButton },
}

local groups: { [Instance]: GroupState } = {}

local function parseOrder(container: Instance): { [string]: number }?
	local raw = container:GetAttribute(Config.Attributes.TabOrder)
	if type(raw) ~= "string" then
		return nil
	end

	local order = {}
	local index = 0
	for name in raw:gmatch("[^,]+") do
		index += 1
		order[name] = index
	end
	return order
end

local function getGroup(container: Instance): GroupState
	local group = groups[container]
	if not group then
		group = {
			Active = nil,
			Panels = {},
			RestPosition = {},
			Order = parseOrder(container),
			Buttons = {},
		}
		groups[container] = group
	end
	return group
end

local function offRight(position: UDim2): UDim2
	return UDim2.new(position.X.Scale + 1, position.X.Offset, position.Y.Scale, position.Y.Offset)
end

local function offLeft(position: UDim2): UDim2
	return UDim2.new(position.X.Scale - 1, position.X.Offset, position.Y.Scale, position.Y.Offset)
end

-- Returns true if moving from `fromName` to `toName` should feel "forward" (outgoing
-- exits left, incoming enters from the right). Defaults to forward whenever the order
-- isn't defined, or either tab isn't part of it.
local function isForward(group: GroupState, fromName: string?, toName: string): boolean
	local order = group.Order
	if not order or not fromName then
		return true
	end

	local fromIndex = order[fromName]
	local toIndex = order[toName]
	if not fromIndex or not toIndex then
		return true
	end

	return toIndex >= fromIndex
end

local function applyButtonImage(button: GuiButton, selected: boolean)
	if not button:IsA("ImageButton") then
		return
	end

	local attribute = if selected then Config.Attributes.SelectedTabImage else Config.Attributes.UnselectedTabImage
	local image = button:GetAttribute(attribute)
	if type(image) == "string" then
		button.Image = image
	end
end

-- Called once per panel as UIJuiceController discovers it. The first panel registered (or
-- whichever one matches the group's DefaultTab attribute) starts active/on-screen; every
-- other panel is pushed off to the right until selected.
function Tabs.RegisterPanel(container: Instance, panel: GuiObject)
	local group = getGroup(container)
	if group.Panels[panel.Name] then
		return
	end

	group.Panels[panel.Name] = panel
	group.RestPosition[panel.Name] = panel.Position
	panel.Visible = true

	local defaultTab = container:GetAttribute(Config.Attributes.DefaultTab)
	local shouldBeActive = if group.Active then false elseif defaultTab then defaultTab == panel.Name else true

	if shouldBeActive then
		group.Active = panel.Name
	else
		panel.Position = offRight(group.RestPosition[panel.Name])
	end
end

-- Called once per switch button as UIJuiceController discovers it. Sets its initial
-- selected/unselected image immediately, based on whether its tab is already active.
function Tabs.RegisterButton(container: Instance, button: GuiButton, targetName: string)
	local group = getGroup(container)
	if group.Buttons[targetName] then
		return
	end

	group.Buttons[targetName] = button
	applyButtonImage(button, group.Active == targetName)
end

function Tabs.Select(container: Instance, targetName: string)
	local group = groups[container]
	if not group then
		return
	end
	if group.Active == targetName then
		return
	end

	local incoming = group.Panels[targetName]
	if not incoming then
		return
	end

	local previousActive = group.Active
	local forward = isForward(group, previousActive, targetName)
	group.Active = targetName

	local outgoing = previousActive and group.Panels[previousActive]
	if outgoing then
		Spr.stop(outgoing)
		local restOut = group.RestPosition[outgoing.Name]
		Spr.target(outgoing, Config.Springs.Popup.damping, Config.Springs.Popup.frequency, {
			Position = if forward then offLeft(restOut) else offRight(restOut),
		})
	end

	local restIn = group.RestPosition[targetName]
	incoming.Position = if forward then offRight(restIn) else offLeft(restIn)
	Spr.stop(incoming)
	Spr.target(incoming, Config.Springs.Popup.damping, Config.Springs.Popup.frequency, {
		Position = restIn,
	})

	local previousButton = previousActive and group.Buttons[previousActive]
	if previousButton then
		applyButtonImage(previousButton, false)
	end

	local newButton = group.Buttons[targetName]
	if newButton then
		applyButtonImage(newButton, true)
	end
end

return Tabs
