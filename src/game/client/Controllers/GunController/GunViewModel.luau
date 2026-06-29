--!strict
-- Purely visual layer for a first-person gun.
-- Clones the gun model from ReplicatedStorage.Resources.ViewModelGuns,
-- positions it at the camera each frame with a continuous sine sway,
-- and plays animations / fires effects on demand.
-- GunController owns the game state; this module only handles presentation.
local RunService = game:GetService("RunService")

local Anim = require(script.Parent.Anim)

type GunConfig = {
	sway: { amount: number, speed: number },
	bob: { amount: number, speed: number },
}

-- Animation priority table — higher priority overrides lower on the same rig.
local PRIORITIES: { [string]: Enum.AnimationPriority } = {
	Idle   = Enum.AnimationPriority.Idle,
	Fire   = Enum.AnimationPriority.Action,
	Reload = Enum.AnimationPriority.Action2,
	Equip  = Enum.AnimationPriority.Action3,
}

-- ─────────────────────────────────────────────────────────────────────────────

local GunViewModel = {}
GunViewModel.__index = GunViewModel

export type GunViewModel = typeof(setmetatable({} :: {
	_model: Model,
	_hrp: BasePart,
	_anim: Anim.Anim,
	_sway: CFrame,
	_renderConn: RBXScriptConnection,
	_reloading: boolean,
}, GunViewModel))

function GunViewModel.new(gunName: string, _config: GunConfig): GunViewModel
	local viewModelGuns = game.ReplicatedStorage.Resources.ViewModelGuns
	local gunFolder = viewModelGuns:FindFirstChild(gunName)
	assert(gunFolder, "[GunViewModel] Gun not found in ViewModelGuns: " .. gunName)

	local model = (gunFolder :: Instance):Clone() :: Model

	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.CanCollide = false
			part.CastShadow = false
		end
	end

	local hrp = model:FindFirstChild("HumanoidRootPart") :: BasePart
	assert(hrp, "[GunViewModel] HumanoidRootPart missing from gun model: " .. gunName)
	hrp.Anchored = true

	local cam = workspace.CurrentCamera
	hrp.CFrame = if cam then cam.CFrame else CFrame.new()

	model.Parent = workspace

	local animController = model:FindFirstChildOfClass("AnimationController") :: AnimationController
	assert(animController, "[GunViewModel] AnimationController missing from gun model: " .. gunName)

	local anim = Anim.new(animController)
	local animFolder = model:FindFirstChild("Animations")
	if animFolder then
		anim:LoadFolder(animFolder)
		for name, priority in PRIORITIES do
			anim:SetPriority(name, priority)
		end
	end

	local self: GunViewModel = setmetatable({
		_model      = model,
		_hrp        = hrp,
		_anim       = anim,
		_sway       = CFrame.new(),
		_renderConn = nil :: any,
		_reloading  = false,
	}, GunViewModel) :: GunViewModel

	self._renderConn = RunService.RenderStepped:Connect(function(dt)
		self:_update(dt)
	end)

	return self
end

function GunViewModel._update(self: GunViewModel, dt: number)
	local camera = workspace.CurrentCamera
	if not camera then return end

	local t = tick()
	local targetX = math.sin(t * 2) * 0.05
	local targetY = math.cos(t * 1) * 0.05
	self._sway = self._sway:Lerp(CFrame.new(targetX, targetY, 0), dt * 5)

	self._hrp.CFrame = camera.CFrame * self._sway
end

-- ─── Animation API ───────────────────────────────────────────────────────────

function GunViewModel.PlayEquip(self: GunViewModel)
	self._reloading = false
	local track = self._anim:Play("Equip", 0.1)
	if track and track.Length > 0 then
		track.Stopped:Once(function()
			if not self._reloading then
				self._anim:Play("Idle", 0.2)
			end
		end)
	else
		self._anim:Play("Idle", 0.2)
	end
end

function GunViewModel.PlayFire(self: GunViewModel)
	if self._reloading then return end
	self._anim:Stop("Idle", 0)
	local track = self._anim:Play("Fire", 0, 1, 1)
	if track then
		track.Stopped:Once(function()
			if not self._reloading then
				self._anim:Play("Idle", 0.1)
			end
		end)
	end
	self:_muzzleFlash()
	self:_playSound("Fire")
end

function GunViewModel.PlayEmpty(self: GunViewModel)
	self:_playSound("EmptyTrigger")
end

function GunViewModel.PlayReload(self: GunViewModel): number
	self._reloading = true
	self._anim:Stop("Idle", 0.1)
	self:_playSound("Reload")

	local track = self._anim:Play("Reload", 0.1)
	local length = if track then track.Length else 0

	if track then
		track.Stopped:Once(function()
			self._reloading = false
			self._anim:Play("Idle", 0.15)
		end)
	else
		self._reloading = false
		self._anim:Play("Idle", 0.15)
	end

	return length
end

-- ─── Internal helpers ─────────────────────────────────────────────────────────

function GunViewModel._muzzleFlash(self: GunViewModel)
	local handle = self._model:FindFirstChild("Handle") :: BasePart?
	if not handle then return end

	-- Muzzle smoke on the viewmodel (Handle.Muzzle.Smoke)
	local muzzleAttach = handle:FindFirstChild("Muzzle") :: Attachment?
	if muzzleAttach then
		local smoke = muzzleAttach:FindFirstChild("Smoke") :: ParticleEmitter?
		if smoke then
			smoke:Emit(2)
		end
	end

	-- Flash particle + light (Handle.GunMuzzlePoint)
	local flashPoint = handle:FindFirstChild("GunMuzzlePoint") :: Attachment?
	if not flashPoint then return end

	local flash = flashPoint:FindFirstChildOfClass("ParticleEmitter")
	if flash then
		(flash :: ParticleEmitter):Emit(3)
	end

	local light = flashPoint:FindFirstChildOfClass("SpotLight")
	if light then
		(light :: SpotLight).Enabled = true
		task.delay(0.06, function()
			if light and light.Parent then
				(light :: SpotLight).Enabled = false
			end
		end)
	end
end

function GunViewModel._playSound(self: GunViewModel, name: string)
	local handle = self._model:FindFirstChild("Handle") :: BasePart?
	if not handle then return end
	local sound = handle:FindFirstChild(name) :: Sound?
	if sound then
		(sound :: Sound):Play()
	end
end

-- ─── Lifecycle ────────────────────────────────────────────────────────────────

function GunViewModel.Destroy(self: GunViewModel)
	self._renderConn:Disconnect()
	self._anim:StopAll(0)
	self._model:Destroy()
end

return GunViewModel
