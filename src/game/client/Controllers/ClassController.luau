--!strict
-- ClassController — owns class selection/equip state and renders the Classes popup's
-- preview (name, health bar, weapon stats, viewport previews, list highlight). This is
-- the only thing that knows about ClassNetwork/PlayerDataController/Classes config; the
-- popup itself is just Instances this Controller reaches into and updates directly - same
-- pattern as HUDController's cash display, not a Juice popup module (no bespoke tweening
-- needed here, the popup still just uses the generic Popup.luau SlidePop for open/close).
--
-- "Previewed" (what's currently shown in the menu, purely client-side/ephemeral) is
-- deliberately separate from "Equipped" (the real, server-persisted PlayerData field) -
-- clicking a class in the list only changes the preview; only EQUIP actually persists.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local MarketplaceService = game:GetService("MarketplaceService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ReplicatedFirst = game:GetService("ReplicatedFirst")

local Shared = ReplicatedStorage.Shared
local ClassNetwork = require(Shared.ClassNetwork)
local GunConfigs = require(Shared.GunConfigs)
local OrbitCamera = require(Shared.OrbitCamera)
local Marketplace = require(Shared.Marketplace)
local Classes = require(ReplicatedStorage.Config.Classes)
local PlayerDataController = require(script.Parent.PlayerDataController)
local Juice = require(ReplicatedFirst.UI.Juice)

local CLASS_SELECT_TAG = "UIClassSelectButton"
local CLASS_ID_ATTRIBUTE = "ClassId"

local SELECTED_COLOR = Color3.fromRGB(255, 140, 0)
local UNSELECTED_COLOR = Color3.fromRGB(255, 255, 255)

-- The example NPC/gun models - no per-class rigs exist yet, so every class previews the
-- same NPC (with whatever AnimationId it specifies, or this shared default idle) and
-- whichever gun its PrimaryWeapon/SecondaryWeapon points at.
local NPC_TEMPLATE = ReplicatedStorage.Resources.Assets.NPC :: Model
local GUN_MODELS = ReplicatedStorage.Resources.ViewModelGuns
local DEFAULT_IDLE_ANIMATION_ID = "rbxassetid://507766666" -- Roblox's own default R15 idle

local ClassController = {}

local previewedClassId: string? = nil
local classButtons: { [string]: TextButton } = {}
local selectedButton: TextButton? = nil

-- classId -> real PriceInRobux, filled in asynchronously by prefetchRobuxPrices via
-- Marketplace.GetProductInfo (which caches internally, so this only ever hits Roblox's
-- API once per product regardless of how many times the menu opens).
local robuxPriceCache: { [string]: number } = {}

local maxArmorHP = 0
for _, config in Classes do
	if config.ArmorHP > maxArmorHP then
		maxArmorHP = config.ArmorHP
	end
end

-- Rough normalization ranges for the two weapon stat bars, since GunConfigs has no
-- built-in "max" to compare against - tune these if real gun balance ends up wider.
local MAX_DAMAGE = 100
local MAX_FIRE_RATE = 1

function ClassController.GetClassConfig(classId: string)
	return Classes[classId]
end

function ClassController.GetEquippedClassId(): string?
	local data = PlayerDataController.get()
	return data and data.EquippedClass
end

function ClassController.GetPreviewedClassId(): string?
	return previewedClassId
end

function ClassController.EquipClass(classId: string)
	ClassNetwork.EquipClass:Client():Fire(classId)
end

function ClassController.IsClassOwned(classId: string): boolean
	local data = PlayerDataController.get()
	return data ~= nil and data.OwnedClasses[classId] == true
end

function ClassController.PurchaseClassWithCoins(classId: string)
	ClassNetwork.PurchaseClassWithCoins:Client():Fire(classId)
end

function ClassController.PurchaseClassWithRobux(classId: string)
	local config = Classes[classId]
	if not config or config.Cost.Type ~= "Robux" then
		return
	end

	local cost = config.Cost :: Classes.RobuxCost
	if not cost.ProductId then
		warn(`[ClassController] "{classId}" has no real Robux ProductId set yet`)
		return
	end

	MarketplaceService:PromptProductPurchase(Players.LocalPlayer, cost.ProductId)
end

local function getClassesGui(): Frame
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	return playerGui
		:WaitForChild("EdwardUis")
		:WaitForChild("HUD")
		:WaitForChild("Classes") :: Frame
end

local function setBarFill(bar: Frame, fraction: number)
	local clamped = math.clamp(fraction, 0, 1)
	bar.Size = UDim2.new(clamped, 0, bar.Size.Y.Scale, bar.Size.Y.Offset)
end

-- Clones `model` into a fresh WorldModel inside `viewport`, anchors every part (a static
-- preview shouldn't ragdoll/fall under the viewport's own physics space), and frames a
-- Camera around its bounding box - draggable via OrbitCamera, same as orbiting your own
-- character. Returns the clone so callers can do further setup (loading an animation, etc).
local function setupViewport(viewport: ViewportFrame, model: Model): Model
	viewport:ClearAllChildren()

	local worldModel = Instance.new("WorldModel")
	worldModel.Parent = viewport

	local clone = model:Clone()
	for _, part in clone:GetDescendants() do
		if part:IsA("BasePart") then
			part.Anchored = true
		end
	end
	clone.Parent = worldModel

	local cf, size = clone:GetBoundingBox()
	local radius = math.max(size.Magnitude, 2)

	local camera = Instance.new("Camera")
	camera.Parent = viewport
	viewport.CurrentCamera = camera

	OrbitCamera.Attach(viewport, camera, cf.Position, radius * 0.85)

	return clone
end

local function renderCharacterViewport(viewport: ViewportFrame, config: Classes.ClassConfig)
	local clone = setupViewport(viewport, NPC_TEMPLATE)

	local humanoid = clone:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end

	local animator = humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		animator = Instance.new("Animator")
		animator.Parent = humanoid
	end

	local animation = Instance.new("Animation")
	animation.AnimationId = config.AnimationId or DEFAULT_IDLE_ANIMATION_ID

	local ok, track = pcall(function()
		return (animator :: Animator):LoadAnimation(animation)
	end)
	if ok and track then
		track.Looped = true
		track:Play()
	end
end

local function renderWeaponViewport(viewport: ViewportFrame, gunName: string)
	local gunModel = GUN_MODELS:FindFirstChild(gunName)
	if not gunModel then
		viewport:ClearAllChildren()
		return
	end

	local weaponMesh = gunModel:FindFirstChild("Weapon") or gunModel
	setupViewport(viewport, weaponMesh :: Model)
end

local function renderWeaponSlot(gui: Frame, slotName: string, gunName: string)
	local slot = gui.Weapons:FindFirstChild(slotName)
	if not slot then
		return
	end

	local gunConfig = GunConfigs[gunName]

	local nameLabel = slot:FindFirstChild("TextLabel1")
	if nameLabel and nameLabel:IsA("TextLabel") then
		nameLabel.Text = if gunConfig then gunConfig.displayName else gunName
	end

	local mainFrame = slot:FindFirstChild("MainFrame")
	local viewport = mainFrame and mainFrame:FindFirstChild("ViewportFrame")
	if viewport and viewport:IsA("ViewportFrame") then
		renderWeaponViewport(viewport, gunName)
	end

	if not gunConfig then
		return
	end

	local stats = slot:FindFirstChild("Stats")
	if not stats then
		return
	end

	local damageBar = stats:FindFirstChild("out1")
	if damageBar then
		local fill = damageBar:FindFirstChild("In")
		if fill and fill:IsA("Frame") then
			setBarFill(fill, gunConfig.damage / MAX_DAMAGE)
		end
		local text = damageBar:FindFirstChild("TextLabel2")
		if text and text:IsA("TextLabel") then
			text.Text = tostring(gunConfig.damage)
		end
	end

	local fireRateBar = stats:FindFirstChild("out2")
	if fireRateBar then
		local fill = fireRateBar:FindFirstChild("In")
		if fill and fill:IsA("Frame") then
			setBarFill(fill, 1 - math.clamp(gunConfig.fireRate / MAX_FIRE_RATE, 0, 1))
		end
		local text = fireRateBar:FindFirstChild("TextLabel2")
		if text and text:IsA("TextLabel") then
			text.Text = string.format("%.1f/s", 1 / gunConfig.fireRate)
		end
	end
end

local function formatCost(classId: string, cost: Classes.ClassCost): string
	if cost.Type == "Coins" then
		local coinsCost = cost :: Classes.CoinsCost
		return `BUY - {coinsCost.Amount} COINS`
	elseif cost.Type == "Robux" then
		local price = robuxPriceCache[classId]
		if price then
			return `BUY - {price} ROBUX`
		end
		return "BUY - ROBUX"
	end
	return "EQUIP"
end

-- Reflects all three states a previewed class can be in: not owned (shows its cost, click
-- purchases instead of equips), owned but not equipped (EQUIP), or owned and equipped
-- (EQUIPPED, click is a no-op). Called on every preview change and on every
-- PlayerDataController update, since a purchase/equip confirming from the server should
-- update this live without needing to reselect the class.
local function updateEquipButton()
	local classId = previewedClassId
	if not classId then
		return
	end

	local config = Classes[classId]
	if not config then
		return
	end

	local gui = getClassesGui()
	local equipButton = gui:FindFirstChild("EQUIP")
	local label = equipButton and equipButton:FindFirstChild("TextLabel2")
	if not (label and label:IsA("TextLabel")) then
		return
	end

	if ClassController.GetEquippedClassId() == classId then
		label.Text = "EQUIPPED"
	elseif ClassController.IsClassOwned(classId) then
		label.Text = "EQUIP"
	else
		label.Text = formatCost(classId, config.Cost)
	end
end

-- Kicks off a GetProductInfo lookup for every class with a real Robux ProductId, so the
-- EQUIP button can show the actual price instead of a generic "BUY - ROBUX". No-ops for
-- classes whose ProductId is still the nil placeholder. Marketplace.GetProductInfo caches
-- internally, so this is cheap even if called more than once.
local function prefetchRobuxPrices()
	for classId, config in Classes do
		if config.Cost.Type ~= "Robux" then
			continue
		end

		local cost = config.Cost :: Classes.RobuxCost
		if not cost.ProductId then
			continue
		end

		Marketplace.GetProductInfo(cost.ProductId, Enum.InfoType.Product)
			:andThen(function(info)
				robuxPriceCache[classId] = info.PriceInRobux
				if previewedClassId == classId then
					updateEquipButton()
				end
			end)
			:catch(function(err)
				warn(`[ClassController] Failed to fetch product info for class "{classId}":`, err)
			end)
	end
end

local function updateSelectionHighlight(classId: string)
	if selectedButton then
		selectedButton.TextColor3 = UNSELECTED_COLOR
	end

	local button = classButtons[classId]
	if button then
		button.TextColor3 = SELECTED_COLOR
	end
	selectedButton = button
end

local function renderPreview(classId: string)
	local config = Classes[classId]
	if not config then
		return
	end

	local gui = getClassesGui()

	local nameLabel = gui:FindFirstChild("TextLabel9")
	if nameLabel and nameLabel:IsA("TextLabel") then
		nameLabel.Text = config.DisplayName
	end

	local healthLabel = gui.HEALTH:FindFirstChild("TextLabel1")
	if healthLabel and healthLabel:IsA("TextLabel") then
		healthLabel.Text = tostring(config.ArmorHP)
	end

	local healthBar = gui.HEALTH.out:FindFirstChild("In")
	if healthBar and healthBar:IsA("Frame") then
		setBarFill(healthBar, config.ArmorHP / maxArmorHP)
	end

	renderWeaponSlot(gui, "PRIMARY", config.PrimaryWeapon)
	renderWeaponSlot(gui, "SECONDARY", config.SecondaryWeapon)

	local characterViewport = gui:FindFirstChild("ViewportFrame")
	if characterViewport and characterViewport:IsA("ViewportFrame") then
		renderCharacterViewport(characterViewport, config)
	end

	updateSelectionHighlight(classId)
	updateEquipButton()
end

local function getAllViewports(): { ViewportFrame }
	local gui = getClassesGui()
	local viewports: { ViewportFrame } = {}

	local characterViewport = gui:FindFirstChild("ViewportFrame")
	if characterViewport and characterViewport:IsA("ViewportFrame") then
		table.insert(viewports, characterViewport)
	end

	for _, slotName in { "PRIMARY", "SECONDARY" } do
		local slot = gui.Weapons:FindFirstChild(slotName)
		local mainFrame = slot and slot:FindFirstChild("MainFrame")
		local viewport = mainFrame and mainFrame:FindFirstChild("ViewportFrame")
		if viewport and viewport:IsA("ViewportFrame") then
			table.insert(viewports, viewport)
		end
	end

	return viewports
end

-- setupViewport/OrbitCamera.Attach already resets the angle on every re-render (i.e. every
-- class switch, and every time the menu opens - previewClass runs either way). Closing the
-- menu doesn't re-render anything though, so that case needs an explicit reset here.
local function resetAllViewportCameras()
	for _, viewport in getAllViewports() do
		OrbitCamera.Reset(viewport)
	end
end

local function previewClass(classId: string)
	if not Classes[classId] then
		return
	end
	previewedClassId = classId
	renderPreview(classId)
end

local function setupClassSelectButton(instance: Instance)
	if not instance:IsA("TextButton") then
		return
	end

	local classId = instance:GetAttribute(CLASS_ID_ATTRIBUTE)
	if type(classId) == "string" then
		classButtons[classId] = instance
	end

	instance.Activated:Connect(function()
		local id = instance:GetAttribute(CLASS_ID_ATTRIBUTE)
		if type(id) == "string" then
			previewClass(id)
		end
	end)
end

local function setupEquipButton()
	local gui = getClassesGui()
	local equipButton = gui:FindFirstChild("EQUIP")
	if equipButton and equipButton:IsA("GuiButton") then
		equipButton.Activated:Connect(function()
			local classId = previewedClassId
			if not classId then
				return
			end

			if ClassController.GetEquippedClassId() == classId then
				return -- already equipped, nothing to do
			end

			if ClassController.IsClassOwned(classId) then
				ClassController.EquipClass(classId)
				return
			end

			local config = Classes[classId]
			if not config then
				return
			end

			if config.Cost.Type == "Coins" then
				ClassController.PurchaseClassWithCoins(classId)
			elseif config.Cost.Type == "Robux" then
				ClassController.PurchaseClassWithRobux(classId)
			end
		end)
	end
end

function ClassController.Init()
	for _, instance in CollectionService:GetTagged(CLASS_SELECT_TAG) do
		setupClassSelectButton(instance)
	end
	CollectionService:GetInstanceAddedSignal(CLASS_SELECT_TAG):Connect(setupClassSelectButton)

	setupEquipButton()
	prefetchRobuxPrices()

	-- Reset the preview to whatever's actually equipped every time the menu opens; reset
	-- the viewport cameras whenever it's no longer the open popup (closed directly, or
	-- another popup opened over it - PopupManager only ever has one open at a time).
	Juice.Subscribe(function(openName: string?)
		if openName == "Classes" then
			previewClass(ClassController.GetEquippedClassId() or "Rookie")
		else
			resetAllViewportCameras()
		end
	end)

	-- A purchase/equip confirming from the server (or Cmdr/etc changing data externally)
	-- should update the EQUIP label live without needing to reselect the class.
	PlayerDataController.Changed:Connect(function()
		updateEquipButton()
	end)
end

function ClassController.Start() end

return ClassController
