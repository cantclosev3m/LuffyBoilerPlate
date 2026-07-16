--!strict
-- Springs the camera's FieldOfView out slightly whenever a popup opens (including a world
-- Interactable prompt opening one - see UIJuiceController), back to normal when none are -
-- a "pull back to make room" feel, through spr so it matches the rest of Juice. Tracks
-- workspace.CurrentCamera directly since it can be replaced (e.g. on respawn).
local Workspace = game:GetService("Workspace")
local Shared = game:GetService("ReplicatedStorage").Shared
local Spr = require(Shared.Spr)
local Config = require(script.Parent.Config)

local Camera = {}

local camera: Camera?
local defaultFOV = 70

local function onCameraChanged()
	camera = Workspace.CurrentCamera
	if camera then
		defaultFOV = camera.FieldOfView
	end
end

function Camera.Init()
	onCameraChanged()
	Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(onCameraChanged)
end

function Camera.SetActive(active: boolean)
	if not camera then
		return
	end

	Spr.stop(camera)
	Spr.target(camera, Config.Springs.Camera.damping, Config.Springs.Camera.frequency, {
		FieldOfView = if active then defaultFOV + Config.CameraFOVBoost else defaultFOV,
	})
end

return Camera
