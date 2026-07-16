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

local Shared = game.ReplicatedStorage.Shared
local RunContext = require(Shared.RunContext)
local GunNetwork = require(Shared.GunNetwork)
local GunConfigs = require(Shared.GunConfigs)

local GunViewModel = require(script.GunViewModel)

local player = Players.LocalPlayer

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
}

-- ─── State ───────────────────────────────────────────────────────────────────

local activeGun: ActiveGun? = nil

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
	}

	vm:PlayEquip()
end

local function unequipGun()
	if not activeGun then
		return
	end
	activeGun.viewmodel:Destroy()
	activeGun = nil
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
	GunNetwork.RequestReload:Client():Fire(gun.name)
	-- Animation and ammo update happen when ReloadStart / AmmoUpdate arrive from server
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

	if os.clock() - gun.lastFire < gun.config.fireRate then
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
		if activeGun then
			unequipGun()
		else
			equipGun("Pistol")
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

function GunController.Init()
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
