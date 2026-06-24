--!strict
local InteractableController = {}

local Players = game:GetService("Players")
local CollectionService = game:GetService("CollectionService")
local TweenService = game:GetService("TweenService")
local Lighting = game:GetService("Lighting")

local BLUR_SIZE = 18
local FOV_BOOST = 10
local TWEEN_TIME = 0.25

local camera = workspace.CurrentCamera
local blur: BlurEffect = Instance.new("BlurEffect")
local defaultFOV = 70

local currentActive: Folder? = nil
local listeners: { [number]: (Folder?) -> () } = {}
local nextId = 0

local tweenInfo = TweenInfo.new(TWEEN_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

-- ─── Pub/sub ───────────────────────────────────────────────────────────────

local function notify(folder: Folder?)
	for _, cb in listeners do
		cb(folder)
	end
end

function InteractableController.subscribe(cb: (Folder?) -> ()): () -> ()
	nextId += 1
	local id = nextId
	listeners[id] = cb
	return function()
		listeners[id] = nil
	end
end

-- ─── Open / close ──────────────────────────────────────────────────────────

local function open(folder: Folder)
	if currentActive then return end
	currentActive = folder

	TweenService:Create(blur, tweenInfo, { Size = BLUR_SIZE }):Play()
	TweenService:Create(camera, tweenInfo, { FieldOfView = defaultFOV + FOV_BOOST }):Play()

	notify(folder)
end

function InteractableController.close()
	if not currentActive then return end
	currentActive = nil

	TweenService:Create(blur, tweenInfo, { Size = 0 }):Play()
	TweenService:Create(camera, tweenInfo, { FieldOfView = defaultFOV }):Play()

	notify(nil)
end

function InteractableController.getActive(): Folder?
	return currentActive
end

-- ─── Setup ─────────────────────────────────────────────────────────────────

local function setupInteractable(folder: Instance)
	local prompt = folder:FindFirstChildWhichIsA("ProximityPrompt", true)
	if not prompt then return end

	prompt.Triggered:Connect(function(player: Player)
		if player ~= Players.LocalPlayer then return end
		open(folder :: Folder)
	end)
end

-- ─── Lifecycle ─────────────────────────────────────────────────────────────

function InteractableController.Init()
	blur.Size = 0
	blur.Parent = Lighting

	defaultFOV = camera.FieldOfView
end

function InteractableController.Start()
	for _, folder in CollectionService:GetTagged("Interactable") do
		setupInteractable(folder)
	end
	CollectionService:GetInstanceAddedSignal("Interactable"):Connect(setupInteractable)
end

return InteractableController
