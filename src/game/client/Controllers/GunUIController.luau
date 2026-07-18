--!strict
-- GunUIController — first-person lock, crosshairs, the cursor, the hitmarker, and the weapon
-- readout.
--
-- Owns the mouse for the whole game. The system cursor is never shown: the crosshair IS the
-- cursor. When the mouse is locked it sits dead centre as a reticle; when it's freed to click
-- UI it follows the pointer. Anything else that wants the cursor should go through here rather
-- than setting MouseIconEnabled itself — two places fighting over one global is how you end up
-- with an invisible cursor in a menu.
--
-- Freeing the mouse is done with a Modal button, not MouseBehavior. Under
-- CameraMode.LockFirstPerson the camera scripts re-lock MouseBehavior every frame, so setting
-- it here would just be overwritten; a visible Modal GuiButton is the supported way to unlock
-- and it survives the camera doing its thing.
--
-- Reads gun state from GunController and popup state from Juice, and drives neither.
--
-- Expects, anywhere under PlayerGui (each optional; a missing one warns and is skipped):
--   DefaultCrosshair  (GuiObject)  — the cursor/reticle when no gun is held, and the cursor
--                                    whenever the mouse is free
--   GunCrosshair      (GuiObject)  — the reticle while aiming a gun
--   GunHitmarker      (GuiObject)  — blipped when your shot damages something
--   WeaponFrame       (GuiObject)  — the ammo readout
--     WeaponName      (TextLabel)
--     AmmoCounter     (TextLabel)
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = game.ReplicatedStorage.Shared
local GunNetwork = require(Shared.GunNetwork)

local UI = game:GetService("ReplicatedFirst"):WaitForChild("UI")
local Juice = require(UI.Juice)

local GunController = require(script.Parent.GunController)

local GunUIController = {}

local player = Players.LocalPlayer

local HITMARKER_TIME = 0.06
local CENTER = UDim2.fromScale(0.5, 0.5)

-- Held to free the cursor for clicking UI without unequipping.
local UNLOCK_KEYS = {
	[Enum.KeyCode.LeftAlt] = true,
	[Enum.KeyCode.RightAlt] = true,
}

local MODAL_NAME = "MouseUnlockModal"

local defaultCrosshair: GuiObject? = nil
local gunCrosshair: GuiObject? = nil
local hitmarker: GuiObject? = nil
local weaponFrame: GuiObject? = nil
local weaponName: TextLabel? = nil
local ammoCounter: TextLabel? = nil
local modal: TextButton? = nil
local screenGui: ScreenGui? = nil

local hasGun = false
local isDead = false
local unlockHeld = false
local popupOpen = false
local mouseFree = false

-- Guards the hitmarker hide: a later shot must not be un-blipped by an earlier shot's timer.
local hitmarkerToken = 0

-- ── Element lookup ───────────────────────────────────────────────────────────

local WANTED = { "DefaultCrosshair", "GunCrosshair", "GunHitmarker", "WeaponFrame" }
local LOOKUP_TIMEOUT = 10

-- Controllers boot from ReplicatedFirst, which runs before StarterGui has been cloned into
-- PlayerGui — a single scan finds nothing and would disable the whole gun UI for the session.
-- So: scan, and keep re-scanning until everything turns up or the timeout hits. One pass for
-- all names rather than a wait each, so a genuinely missing element costs one timeout total
-- instead of one apiece.
local function collectElements(): { [string]: GuiObject }
	local playerGui = player:WaitForChild("PlayerGui")
	local found: { [string]: GuiObject } = {}
	local deadline = os.clock() + LOOKUP_TIMEOUT

	while true do
		for _, descendant in playerGui:GetDescendants() do
			if descendant:IsA("GuiObject") and not found[descendant.Name] and table.find(WANTED, descendant.Name) then
				found[descendant.Name] = descendant
			end
		end

		local missing = false
		for _, name in WANTED do
			if not found[name] then
				missing = true
				break
			end
		end

		if not missing or os.clock() >= deadline then
			break
		end
		task.wait(0.15)
	end

	for _, name in WANTED do
		if not found[name] then
			warn(`[GunUIController] No GuiObject named "{name}" under PlayerGui — that part of the gun UI is disabled`)
		end
	end

	return found
end

-- Built here rather than authored in Studio: it's a pure mechanism with exactly one correct
-- configuration (visible + Modal) and nothing to style, so there's no reason for it to be a
-- thing that can go missing or get its properties nudged.
local function ensureModal(parent: ScreenGui): TextButton
	local existing = parent:FindFirstChild(MODAL_NAME)
	if existing and existing:IsA("TextButton") then
		return existing
	end

	local button = Instance.new("TextButton")
	button.Name = MODAL_NAME
	button.Modal = true
	button.Visible = false
	button.Text = ""
	button.AutoButtonColor = false
	button.BackgroundTransparency = 1
	-- One pixel in the corner: Modal only needs the button visible, not big. Keeping it tiny
	-- means it can never swallow a click meant for real UI.
	button.Size = UDim2.fromOffset(1, 1)
	button.Position = UDim2.fromOffset(0, 0)
	button.ZIndex = 0
	button.Parent = parent
	return button
end

-- ── Presentation ─────────────────────────────────────────────────────────────

local function setVisible(element: GuiObject?, visible: boolean)
	if element then
		element.Visible = visible
	end
end

-- GetMouseLocation is in raw viewport pixels, ignoring the top bar. A ScreenGui with
-- IgnoreGuiInset shares that origin, so the value maps straight across; one that respects the
-- inset starts below the bar and needs it subtracted, or the crosshair sits low by the height
-- of the top bar.
local function mouseInGuiSpace(): Vector2
	local location = UserInputService:GetMouseLocation()
	if screenGui and not screenGui.IgnoreGuiInset then
		return location - GuiService:GetGuiInset()
	end
	return location
end

-- The single place cursor/crosshair/camera state is decided, recomputed from scratch on every
-- change. The alternative — each event toggling what it thinks it owns — is what makes this
-- kind of code rot: equip during a popup, die holding alt, close a popup mid-reload, and the
-- states silently disagree. Every path recomputes the same booleans.
local function refresh()
	-- Never show the system cursor. It's ugly over the game's UI, and the crosshair is doing
	-- that job instead.
	UserInputService.MouseIconEnabled = false

	if isDead then
		mouseFree = true
		-- Hand the camera back on death so the death/respawn view isn't pinned to a first
		-- person head that no longer exists.
		player.CameraMode = Enum.CameraMode.Classic
		setVisible(modal, true)
		setVisible(defaultCrosshair, false)
		setVisible(gunCrosshair, false)
		setVisible(hitmarker, false)
		setVisible(weaponFrame, false)
		return
	end

	player.CameraMode = Enum.CameraMode.LockFirstPerson

	mouseFree = popupOpen or unlockHeld
	setVisible(modal, mouseFree)

	-- The big gun reticle is for aiming, so it only makes sense while the mouse is locked to
	-- the centre. Once the mouse is free it's a pointer, and the small crosshair reads better
	-- against UI.
	local showGunReticle = hasGun and not mouseFree
	setVisible(gunCrosshair, showGunReticle)
	setVisible(defaultCrosshair, not showGunReticle)

	if not mouseFree then
		-- Snap back to dead centre on lock. Written once here rather than every frame, so the
		-- reticle isn't churning a property while it's static.
		if defaultCrosshair then
			defaultCrosshair.Position = CENTER
		end
	else
		setVisible(hitmarker, false)
	end
end

local function onGunChanged(info: GunController.GunInfo?)
	hasGun = info ~= nil

	if weaponFrame then
		if info then
			if weaponName then
				weaponName.Text = info.displayName
			end
			if ammoCounter then
				ammoCounter.Text = if info.isReloading then "reloading" else `{info.ammo}/{info.magazineSize}`
			end
		end
		weaponFrame.Visible = info ~= nil and not isDead
	end

	refresh()
end

local function showHitmarker()
	if isDead or mouseFree or not hitmarker then
		return
	end

	hitmarkerToken += 1
	local token = hitmarkerToken
	hitmarker.Visible = true

	task.delay(HITMARKER_TIME, function()
		-- Only the most recent shot may hide it; otherwise rapid fire flickers as each shot's
		-- timer clears the next shot's marker.
		if token == hitmarkerToken and hitmarker then
			hitmarker.Visible = false
		end
	end)
end

-- ── Character ────────────────────────────────────────────────────────────────

local function watchCharacter(character: Model)
	isDead = false
	refresh()

	local humanoid = character:WaitForChild("Humanoid") :: Humanoid
	humanoid.Died:Connect(function()
		isDead = true
		refresh()
	end)
end

-- ── Lifecycle ────────────────────────────────────────────────────────────────

local function bindElements()
	local elements = collectElements()

	defaultCrosshair = elements.DefaultCrosshair
	gunCrosshair = elements.GunCrosshair
	hitmarker = elements.GunHitmarker
	weaponFrame = elements.WeaponFrame

	screenGui = if defaultCrosshair then defaultCrosshair:FindFirstAncestorWhichIsA("ScreenGui") else nil
	modal = if screenGui then ensureModal(screenGui) else nil

	if weaponFrame then
		weaponName = weaponFrame:FindFirstChild("WeaponName", true) :: TextLabel?
		ammoCounter = weaponFrame:FindFirstChild("AmmoCounter", true) :: TextLabel?
		weaponFrame.Visible = false
	end

	setVisible(hitmarker, false)
end

function GunUIController.Init()
	bindElements()
end

function GunUIController.Start()
	GunController.onChange(onGunChanged)

	GunNetwork.Hit:Client():On(showHitmarker)

	-- Any open Juice popup means the player is interacting with UI, not aiming.
	Juice.Subscribe(function(openName: string?)
		popupOpen = openName ~= nil
		refresh()
	end)

	UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if gameProcessed or not UNLOCK_KEYS[input.KeyCode] then
			return
		end
		unlockHeld = true
		refresh()
	end)

	UserInputService.InputEnded:Connect(function(input)
		-- Deliberately not gated on gameProcessed: the key-up often lands while the cursor is
		-- over UI, and swallowing it would strand the player with a free mouse and no reticle.
		if not UNLOCK_KEYS[input.KeyCode] then
			return
		end
		unlockHeld = false
		refresh()
	end)

	-- Only writes while the mouse is actually free; locked, the crosshair is static and
	-- refresh() has already parked it at centre.
	RunService.RenderStepped:Connect(function()
		if not mouseFree or isDead or not defaultCrosshair then
			return
		end
		local location = mouseInGuiSpace()
		defaultCrosshair.Position = UDim2.fromOffset(location.X, location.Y)
	end)

	local character = player.Character
	if character then
		watchCharacter(character)
	end
	player.CharacterAdded:Connect(watchCharacter)

	refresh()
end

return GunUIController
