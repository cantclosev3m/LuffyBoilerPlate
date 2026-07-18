--!strict
-- XRay tool handler — circular viewport centered on screen showing any
-- Model tagged "XRayTarget" through walls. Tag players, NPCs, or anything with a HumanoidRootPart.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Packages = game.ReplicatedStorage.Packages
local Trove = require(Packages.Trove)

local ToolViewModel = require(script.Parent.Parent.ToolViewModel)
local InfectionMarks = require(script.InfectionMarks)
local XRaySync = require(script.XRaySync)

local XRAY_TAG = "XRayTarget"
local VIEWPORT_FOV = 23
local VIEWPORT_SIZE = 0.15  -- matches original: 0.15 wide, 0.30 tall (×2)

local activeTrove: typeof(Trove.new())? = nil

local function buildViewport(): (ScreenGui, ViewportFrame, Camera)
	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "XRay"
	screenGui.ResetOnSpawn = false
	screenGui.IgnoreGuiInset = true
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	-- Scale-based so the circle stays proportional on any resolution.
	-- SizeConstraint RelativeYY ties width to screen height, keeping it square → circle.
	local viewport = Instance.new("ViewportFrame")
	viewport.Size = UDim2.new(VIEWPORT_SIZE, 0, VIEWPORT_SIZE * 2, 0)
	viewport.AnchorPoint = Vector2.new(0.5, 0.5)
	viewport.Position = UDim2.new(0.5, 0, 0.5, 0)
	viewport.BackgroundColor3 = Color3.new(0.196, 0.616, 0.090)
	viewport.BackgroundTransparency = 0.7
	viewport.Ambient = Color3.new(0.753, 1, 0.486)
	viewport.LightColor = Color3.new(0.302, 0.549, 0.310)
	viewport.LightDirection = Vector3.new(-1, -1, -1)
	viewport.Parent = screenGui

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.25, 0)
	corner.Parent = viewport

	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 2
	stroke.Color = Color3.fromRGB(100, 255, 80)
	stroke.Transparency = 0.2
	stroke.Parent = viewport

	local cam = Instance.new("Camera")
	cam.FieldOfView = VIEWPORT_FOV
	viewport.CurrentCamera = cam
	cam.Parent = viewport

	screenGui.Parent = Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
	return screenGui, viewport, cam
end

local XRay = {}

XRay.noViewModel = false

function XRay.onEquip(_viewmodel: ToolViewModel.ToolViewModel?)
	local trove = Trove.new()
	activeTrove = trove

	-- Camera deliberately untouched: GunUIController holds the game in first person for its
	-- whole life, so locking it here is redundant — and actively harmful. This used to save
	-- CameraMode on equip and restore it on unequip, which raced the death path: dying with
	-- the XRay out let GunUIController hand the camera back (Classic) and then this restore
	-- clobbered it with LockFirstPerson, pinning the death camera to a head that no longer
	-- exists. One owner for the camera, and it isn't a tool.
	local screenGui, viewport, cam = buildViewport()
	trove:Add(screenGui)

	-- Sync viewport camera to game camera every frame, but zoom in to FOV=23
	-- so nearby targets appear large and consistent regardless of their distance.
	trove:Connect(RunService.RenderStepped, function()
		local wsCam = workspace.CurrentCamera
		if wsCam then
			cam.CFrame = wsCam.CFrame
			cam.FieldOfView = VIEWPORT_FOV
		end
	end)

	-- Every NPC renders as the shared Default rig (via their XRayRig attribute), so the only
	-- thing distinguishing a clean NPC from an infected one through the tool is the marks.
	local sync = XRaySync.new(viewport, InfectionMarks.apply)
	trove:Add(sync, "Destroy")

	local localChar = Players.LocalPlayer.Character

	local function tryAdd(instance: Instance)
		if not instance:IsA("Model") then return end
		if instance == localChar then return end
		sync:Add(instance)
	end

	for _, instance in CollectionService:GetTagged(XRAY_TAG) do
		tryAdd(instance)
	end

	trove:Connect(CollectionService:GetInstanceAddedSignal(XRAY_TAG), tryAdd)

	trove:Connect(CollectionService:GetInstanceRemovedSignal(XRAY_TAG), function(instance)
		if instance:IsA("Model") then
			sync:Remove(instance)
		end
	end)

	-- Keep localChar up to date if the character respawns
	trove:Connect(Players.LocalPlayer.CharacterAdded, function(char)
		localChar = char
	end)

end

function XRay.onUnequip()
	if activeTrove then
		activeTrove:Destroy()
		activeTrove = nil
	end
end

return XRay
