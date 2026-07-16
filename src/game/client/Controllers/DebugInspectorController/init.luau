--!strict
-- Inspector controller. Enter inspect mode with /inspect (Cmdr, F3 key).
--
-- While in inspect mode:
--   Hover an entity  → red SelectionBox outline
--   Click            → opens a new inspector window (multiple allowed)
--   Click /inspect   → toggles inspect mode off
--   Escape           → exits inspect mode
--
-- Each window is an independent React root in its own ScreenGui.
-- Closing one window does not affect the others.
local CollectionService = game:GetService("CollectionService")
local Players           = game:GetService("Players")
local ReplicatedFirst   = game:GetService("ReplicatedFirst")
local RunService        = game:GetService("RunService")
local UserInputService  = game:GetService("UserInputService")

local UI            = ReplicatedFirst.UI
local React         = require(UI.React.Common.React)
local ReactRoblox   = require(UI.React.Common.ReactRoblox)
local InspectorPanel = require(UI.React.Widgets.InspectorPanel)

local DebugNetwork = require(game.ReplicatedStorage.Shared.Debug.DebugNetwork)

local localPlayer = Players.LocalPlayer

local INSPECT_TAG = "Inspectable"
local STAGGER     = 28

type WindowState = {
	entityName: string,
	fields:     { InspectorPanel.DebugField },
	order:      number,
	root:       ReactRoblox.RootType,
	gui:        ScreenGui,
}

local DebugInspectorController = {}

local inspectMode   = false
local selectionBox: SelectionBox?
local hoveredModel: Model?
local windows: { [string]: WindowState } = {}
local nextOrder = 0

-- Project the 8 corners of a model's 3D bounding box to viewport space and
-- return the 2D min/max extents. Returns nil if the entire model is behind the camera.
-- Using bounding-box projection instead of raycasting means the hover works over
-- the full model silhouette — gaps between parts, non-collidable accessories, etc.
local function getModelScreenBounds(model: Model, camera: Camera): (Vector2?, Vector2?)
	local cf, size = model:GetBoundingBox()
	local half = size / 2
	local minX, minY = math.huge, math.huge
	local maxX, maxY = -math.huge, -math.huge
	local anyInFront = false
	for _, dx: number in { -1, 1 } do
		for _, dy: number in { -1, 1 } do
			for _, dz: number in { -1, 1 } do
				local worldPos = (cf * CFrame.new(half.X * dx, half.Y * dy, half.Z * dz)).Position
				local sv = camera:WorldToViewportPoint(worldPos)
				if sv.Z > 0 then
					anyInFront = true
					if sv.X < minX then minX = sv.X end
					if sv.Y < minY then minY = sv.Y end
					if sv.X > maxX then maxX = sv.X end
					if sv.Y > maxY then maxY = sv.Y end
				end
			end
		end
	end
	if not anyInFront then return nil, nil end
	return Vector2.new(minX, minY), Vector2.new(maxX, maxY)
end

local function setHover(model: Model?)
	if model == hoveredModel then return end
	hoveredModel = model
	if selectionBox then
		-- Model is a PVInstance; assigning directly avoids a cast and adorns
		-- every part of the model rather than any individual BasePart.
		selectionBox.Adornee = model
	end
end

local function enterInspectMode()
	inspectMode = true
	if not selectionBox then
		local box = Instance.new("SelectionBox")
		box.Color3           = Color3.fromHex("FF2222")
		box.LineThickness    = 0.06
		box.SurfaceTransparency = 0.85
		box.SurfaceColor3    = Color3.fromHex("FF2222")
		box.Parent           = workspace
		selectionBox = box
	end
end

local function exitInspectMode()
	inspectMode = false
	setHover(nil)
	if selectionBox then
		selectionBox:Destroy()
		selectionBox = nil
	end
	hoveredModel = nil
end

local function closeWindow(windowId: string)
	local w = windows[windowId]
	if not w then return end
	w.root:unmount()
	w.gui:Destroy()
	windows[windowId] = nil
end

local function renderWindow(windowId: string)
	local w = windows[windowId]
	if not w then return end
	local off = w.order * STAGGER
	w.root:render(React.createElement(InspectorPanel, {
		entityName      = w.entityName,
		fields          = w.fields,
		initialPosition = UDim2.fromOffset(40 + off, 80 + off),
		onClose = function()
			DebugNetwork.ToServer:FireServer({ type = "Close", windowId = windowId })
			closeWindow(windowId)
		end,
	}))
end

local function openWindow(windowId: string, entityName: string)
	if windows[windowId] then return end

	local gui = Instance.new("ScreenGui")
	gui.Name             = "DebugInspector_" .. windowId
	gui.ResetOnSpawn     = false
	gui.ZIndexBehavior   = Enum.ZIndexBehavior.Sibling
	gui.IgnoreGuiInset   = true
	gui.Parent           = localPlayer.PlayerGui

	local container = Instance.new("Frame")
	container.Size                = UDim2.fromScale(1, 1)
	container.BackgroundTransparency = 1
	container.Parent              = gui

	local r = ReactRoblox.createRoot(container)

	windows[windowId] = {
		entityName = entityName,
		fields     = {},
		order      = nextOrder,
		root       = r,
		gui        = gui,
	}
	nextOrder += 1

	renderWindow(windowId)
end

function DebugInspectorController.Init()
	DebugNetwork.ToClient.OnClientEvent:Connect(function(msg: { type: string, [string]: any })
		local windowId = msg.windowId :: string?

		if msg.type == "Open" and windowId then
			openWindow(windowId, msg.entityName :: string)

		elseif msg.type == "Update" and windowId then
			local w = windows[windowId]
			if w then
				w.fields = msg.fields :: { InspectorPanel.DebugField }
				renderWindow(windowId)
			end

		elseif msg.type == "Close" and windowId then
			closeWindow(windowId)

		elseif msg.type == "EnterClickMode" then
			if inspectMode then
				exitInspectMode()
			else
				enterInspectMode()
			end

		elseif msg.type == "Error" then
			warn("[DebugInspector]", msg.message)
		end
	end)

	-- Update hover every render frame while in inspect mode.
	-- For each tagged model, project its bounding-box corners to viewport space and
	-- check if the mouse falls inside the 2D rect. Pick the smallest rect (nearest
	-- model) when multiple overlap. This fires consistently over the whole model
	-- silhouette regardless of part count, CanCollide, or gaps between parts.
	RunService.RenderStepped:Connect(function()
		if not inspectMode then
			if hoveredModel then setHover(nil) end
			return
		end
		local camera   = workspace.CurrentCamera
		local mousePos = UserInputService:GetMouseLocation()
		local best: Model? = nil
		local bestArea = math.huge
		for _, entity in CollectionService:GetTagged(INSPECT_TAG) do
			if not entity:IsA("Model") then continue end
			local model = entity :: Model
			local min2d, max2d = getModelScreenBounds(model, camera)
			if not min2d or not max2d then continue end
			if mousePos.X >= min2d.X and mousePos.X <= max2d.X
				and mousePos.Y >= min2d.Y and mousePos.Y <= max2d.Y then
				local area = (max2d.X - min2d.X) * (max2d.Y - min2d.Y)
				if area < bestArea then
					bestArea = area
					best = model
				end
			end
		end
		setHover(best)
	end)

	UserInputService.InputBegan:Connect(function(input: InputObject, gpe: boolean)
		-- Escape exits inspect mode (when no GUI is consuming it)
		if input.KeyCode == Enum.KeyCode.Escape and inspectMode and not gpe then
			exitInspectMode()
			return
		end
		if gpe then return end
		if not inspectMode then return end
		if input.UserInputType ~= Enum.UserInputType.MouseButton1 then return end
		if not hoveredModel then return end
		DebugNetwork.ToServer:FireServer({ type = "OpenEntity", entityName = hoveredModel.Name })
	end)
end

function DebugInspectorController.Start() end

return DebugInspectorController
