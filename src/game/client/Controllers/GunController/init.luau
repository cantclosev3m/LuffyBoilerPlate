--!strict
-- GunController — client-side gun input and visual coordination.
-- Ammo is owned by the server. The client keeps an optimistic local copy for
-- display/gating, which the server corrects via AmmoUpdate after every shot or reload.
-- Reload flow: client sends RequestReload → server validates → ReloadStart (play anim)
--              → server timer fires → AmmoUpdate (clear isReloading, update ammo display)
local GunController = {}

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local ContentProvider = game:GetService("ContentProvider")

local Shared = game.ReplicatedStorage.Shared
local RunContext = require(Shared.RunContext)
local GunNetwork = require(Shared.GunNetwork)
local GunConfigs = require(Shared.GunConfigs)

local GunViewModel = require(script.GunViewModel)

local player = Players.LocalPlayer

-- Extra grace over the server's reloadTime before the client gives up on a reload.
local RELOAD_TIMEOUT_BUFFER = 1

-- Semi-auto input buffer: a click landing within this many seconds of the fire cooldown
-- expiring is queued and fired the moment it does, instead of being silently dropped.
-- Without it, spam-clicking eats a chunk of your clicks with zero feedback.
local FIRE_INPUT_BUFFER = 0.1

-- ─── Types ───────────────────────────────────────────────────────────────────

type GunConfig = typeof(GunConfigs["Desert Eagle"])

type ActiveGun = {
	name: string,
	viewmodel: GunViewModel.GunViewModel,
	config: GunConfig,
	ammo: number, -- optimistic display; corrected by server AmmoUpdate
	isReloading: boolean, -- gate to prevent sending duplicate reload requests
	lastFire: number,
	fireHeld: boolean,
	queuedShot: boolean, -- a buffered click waiting for the fire cooldown to expire
}

-- What the UI is allowed to see. Deliberately a flat snapshot rather than the ActiveGun
-- itself: subscribers get no handle on the viewmodel or the fire timers, so GunUIController
-- can't accidentally drive the gun.
export type GunInfo = {
	name: string,
	displayName: string,
	ammo: number,
	magazineSize: number,
	isReloading: boolean,
}

-- ─── State ───────────────────────────────────────────────────────────────────

local activeGun: ActiveGun? = nil

-- Which gun the Studio F-key debug toggle equips; V cycles it through debugGunList().
local debugGunName = "Pistol"

local listeners: { (info: GunInfo?) -> () } = {}

-- Guns that can actually be debug-equipped: a config alone isn't enough, the viewmodel of
-- the same name must exist too or GunViewModel.new asserts on equip (e.g. "Desert Eagle"
-- has a config but no model). Recomputed per press so it tracks whatever is in Studio.
local function debugGunList(): { string }
	local resources = game.ReplicatedStorage:FindFirstChild("Resources")
	local viewModelGuns = if resources then resources:FindFirstChild("ViewModelGuns") else nil
	local list: { string } = {}
	if viewModelGuns then
		for name in GunConfigs do
			if viewModelGuns:FindFirstChild(name) then
				table.insert(list, name)
			end
		end
	end
	table.sort(list)
	return list
end

local function snapshot(): GunInfo?
	local gun = activeGun
	if not gun then
		return nil
	end
	return {
		name = gun.name,
		displayName = gun.config.displayName,
		ammo = gun.ammo,
		magazineSize = gun.config.magazineSize,
		isReloading = gun.isReloading,
	}
end

-- Fired on every equip, unequip, ammo change and reload transition — anything the UI draws.
-- Cheap enough to call liberally: it's a table alloc and a few calls, only while a gun is
-- held, and it beats the alternative of the UI polling ammo every frame.
local function notify()
	local info = snapshot()
	for _, cb in listeners do
		cb(info)
	end
end

-- The currently held gun, or nil. Same shape the onChange callback receives.
function GunController.getActive(): GunInfo?
	return snapshot()
end

-- Subscribe to gun state. Fires immediately with the current state so a late subscriber
-- doesn't sit blank until the next change. Returns a disconnect function.
function GunController.onChange(cb: (info: GunInfo?) -> ()): () -> ()
	table.insert(listeners, cb)
	cb(snapshot())

	return function()
		local index = table.find(listeners, cb)
		if index then
			table.remove(listeners, index)
		end
	end
end

-- ─── Gun lifecycle ────────────────────────────────────────────────────────────

local function equipGun(name: string)
	if activeGun then
		return
	end

	local config = GunConfigs[name]
	if not config then
		warn("[GunController] No config for gun:", name)
		return
	end

	local vm = GunViewModel.new(name, config)
	activeGun = {
		name = name,
		viewmodel = vm,
		config = config,
		ammo = config.magazineSize, -- server will correct if the gun was previously used
		isReloading = false,
		lastFire = 0,
		fireHeld = false,
		queuedShot = false,
	}

	vm:PlayEquip()
	notify()
end

local function unequipGun()
	if not activeGun then
		return
	end
	activeGun.viewmodel:Destroy()
	activeGun = nil
	notify()
end

-- ─── Fire / reload ────────────────────────────────────────────────────────────

local function doReload()
	if not activeGun then
		return
	end
	local gun = activeGun
	if gun.isReloading then
		return
	end
	if gun.ammo >= gun.config.magazineSize then
		return
	end

	-- Mark locally so we don't send duplicate requests before the server responds
	gun.isReloading = true
	notify()
	GunNetwork.RequestReload:Client():Fire(gun.name)
	-- Animation and ammo update happen when ReloadStart / AmmoUpdate arrive from server

	-- Safety net: if the server never confirms (rejected request, dropped packet), release
	-- the reload gate so the gun can't lock up. Normal completion clears isReloading via
	-- AmmoUpdate well before this fires, making it a no-op in the happy path.
	task.delay(gun.config.reloadTime + RELOAD_TIMEOUT_BUFFER, function()
		if activeGun == gun and gun.isReloading then
			warn("[GunController] Reload timed out with no server confirmation for", gun.name)
			gun.isReloading = false
			notify()
		end
	end)
end

local function doFire()
	if not activeGun then
		return
	end
	local gun = activeGun

	if gun.isReloading then
		return
	end

	if gun.ammo <= 0 then
		gun.viewmodel:PlayEmpty()
		return
	end

	local sinceLast = os.clock() - gun.lastFire
	if sinceLast < gun.config.fireRate then
		-- Semi-auto only: buffer a click that lands just before the cooldown expires so
		-- spam-clicking doesn't drop shots. Automatics don't need it — Heartbeat re-attempts
		-- every frame while held, and buffering there would double-fire.
		local remaining = gun.config.fireRate - sinceLast
		if not gun.config.automatic and remaining <= FIRE_INPUT_BUFFER and not gun.queuedShot then
			gun.queuedShot = true
			task.delay(remaining, function()
				if activeGun == gun then
					gun.queuedShot = false
					doFire()
				end
			end)
		end
		return
	end

	local camera = workspace.CurrentCamera
	if not camera then
		return
	end

	-- Optimistic decrement for immediate feel; server will confirm via AmmoUpdate
	gun.ammo -= 1
	gun.lastFire = os.clock()
	gun.viewmodel:PlayFire()
	notify()

	local origin = camera.CFrame.Position
	local direction = camera.CFrame.LookVector * gun.config.range
	GunNetwork.Fire:Client():Fire(gun.name, origin, direction)

	-- Auto-reload when the last round is fired
	if gun.ammo == 0 then
		task.delay(0.6, function()
			if activeGun == gun and gun.ammo == 0 and not gun.isReloading then
				doReload()
			end
		end)
	end
end

-- ─── Input ────────────────────────────────────────────────────────────────────

local function onInputBegan(input: InputObject, gameProcessed: boolean)
	if gameProcessed then
		return
	end

	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		if activeGun then
			activeGun.fireHeld = true
			doFire()
		end
	elseif input.KeyCode == Enum.KeyCode.R then
		doReload()
	elseif RunContext.IsStudio and input.KeyCode == Enum.KeyCode.F then
		-- Toggle a REAL server Tool rather than equipping client-side only, so reload/ammo
		-- run through the authoritative path. watchCharacter reacts to the Tool appearing
		-- (equip) or being removed (unequip); we don't touch activeGun directly here.
		GunNetwork.DebugEquip:Client():Fire(if activeGun then "" else debugGunName)
	elseif RunContext.IsStudio and input.KeyCode == Enum.KeyCode.V then
		-- Cycle to the next gun (alphabetical, wraps). Equips immediately: the server clears
		-- the old Tool and parents the new one, and watchCharacter handles the swap.
		local list = debugGunList()
		if #list > 0 then
			local currentIndex = table.find(list, if activeGun then activeGun.name else debugGunName)
			debugGunName = list[if currentIndex then currentIndex % #list + 1 else 1]
			GunNetwork.DebugEquip:Client():Fire(debugGunName)
		end
	end
end

local function onInputEnded(input: InputObject, _: boolean)
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		if activeGun then
			activeGun.fireHeld = false
		end
	end
end

-- ─── Character / tool detection ──────────────────────────────────────────────

local function watchCharacter(char: Model)
	for _, child in char:GetChildren() do
		if child:IsA("Tool") and GunConfigs[child.Name] then
			equipGun(child.Name)
			break
		end
	end

	char.ChildAdded:Connect(function(child)
		if child:IsA("Tool") and GunConfigs[child.Name] then
			equipGun(child.Name)
		end
	end)

	char.ChildRemoved:Connect(function(child)
		if activeGun and child.Name == activeGun.name then
			unequipGun()
		end
	end)
end

-- ─── Lifecycle ────────────────────────────────────────────────────────────────

-- Warm the animation cache so the first equip plays instantly. Without this, the equip
-- animation streams in only after the viewmodel spawns, so the arms sit in the rig's bind
-- pose for a beat and then snap into the animation. Yields, so run it off the boot thread.
local function preloadViewModelAnimations()
	local resources = game.ReplicatedStorage:FindFirstChild("Resources")
	local viewModelGuns = resources and resources:FindFirstChild("ViewModelGuns")
	if not viewModelGuns then
		return
	end

	local assets: { Instance } = {}
	for _, gun in viewModelGuns:GetChildren() do
		local animFolder = gun:FindFirstChild("Animations")
		if animFolder then
			for _, obj in animFolder:GetChildren() do
				-- Unpublished animations (empty id) would make the whole PreloadAsync batch throw.
				if obj:IsA("Animation") and obj.AnimationId ~= "" then
					table.insert(assets, obj)
				end
			end
		end
	end

	if #assets > 0 then
		pcall(function()
			ContentProvider:PreloadAsync(assets)
		end)
	end
end

function GunController.Init()
	task.spawn(preloadViewModelAnimations)

	-- Automatic weapons: keep firing while mouse is held
	RunService.Heartbeat:Connect(function()
		if not activeGun then
			return
		end
		if activeGun.config.automatic and activeGun.fireHeld then
			doFire()
		end
	end)

	-- Server accepted reload: play the animation
	GunNetwork.ReloadStart:Client():On(function(reloadTime: number)
		if not activeGun then
			return
		end
		activeGun.viewmodel:PlayReload()
		-- reloadTime available here if we want to drive a UI countdown
		local _ = reloadTime
	end)

	-- Server pushed authoritative ammo (after fire or after reload completes)
	GunNetwork.AmmoUpdate:Client():On(function(ammo: number)
		if not activeGun then
			return
		end
		activeGun.ammo = ammo
		activeGun.isReloading = false
		notify()
	end)

	GunNetwork.HitEffect:Client():On(function(position: Vector3, normal: Vector3)
		local smokeTemplate = game.ReplicatedStorage.Resources.Assets:FindFirstChild("Smoke") :: ParticleEmitter?
		if not smokeTemplate then
			return
		end

		local part = Instance.new("Part")
		part.Size = Vector3.new(0.5, 0.5, 0.5)
		part.Transparency = 1
		part.Anchored = true
		part.CanCollide = false
		local smoke = smokeTemplate:Clone()
		smoke.Parent = part
		smoke:Emit(math.random(2, 5))
		part.CFrame = CFrame.lookAt(position, position + normal)
		part.Parent = workspace
		game:GetService("Debris"):AddItem(part, 2)
	end)
end

function GunController.Start()
	UserInputService.InputBegan:Connect(onInputBegan)
	UserInputService.InputEnded:Connect(onInputEnded)

	local char = player.Character
	if char then
		watchCharacter(char)
	end

	player.CharacterAdded:Connect(function(newChar)
		if activeGun then
			unequipGun()
		end
		watchCharacter(newChar)
	end)
end

return GunController
