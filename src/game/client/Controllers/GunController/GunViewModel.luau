--!strict
-- Purely visual layer for a first-person gun.
-- Clones the gun model from ReplicatedStorage.Resources.ViewModelGuns,
-- positions it at the camera each frame with a continuous sine sway,
-- and plays animations / fires effects on demand.
-- GunController owns the game state; this module only handles presentation.
local RunService = game:GetService("RunService")
local Debris = game:GetService("Debris")

local Anim = require(script.Parent.Anim)

type GunConfig = {
	sway: { amount: number, speed: number },
	bob: { amount: number, speed: number },
}

-- Animation priority table — higher priority overrides lower on the same rig.
local PRIORITIES: { [string]: Enum.AnimationPriority } = {
	Idle = Enum.AnimationPriority.Idle,
	Fire = Enum.AnimationPriority.Action,
	Reload = Enum.AnimationPriority.Action2,
	Equip = Enum.AnimationPriority.Action3,
}

-- Loop table — only Idle repeats. Equip/Fire/Reload are one-shots: they must not loop,
-- otherwise they never end and permanently override the Idle underneath (this is what
-- made Equip loop forever). We set it explicitly rather than trusting the exported
-- Looped flag on each animation asset.
local LOOPED: { [string]: boolean } = {
	Idle = true,
	Fire = false,
	Reload = false,
	Equip = false,
}

-- ─── Sway tuning ──────────────────────────────────────────────────────────────
-- Higher = heavier / weightier gun. Idle is the constant breathing bob; Mouse is the lag the
-- gun shows when you turn the camera. RESPONSE is how fast the gun catches up to its target —
-- LOWER is heavier (more lag). Bump these together to make the whole thing feel weightier.
local SWAY_IDLE_AMOUNT = 0.11 -- studs; idle breathing bob amplitude (horizontal)
local SWAY_IDLE_AMOUNT_Y = 0.08 -- studs; vertical idle bob amplitude (kept smaller than X)
local SWAY_IDLE_SPEED = 1.1 -- rad/s; lower = slower, heavier breathing
local SWAY_MOUSE_POS = 0 -- studs per rad/s of camera turn (positional lag)
local SWAY_MOUSE_ROT = 0 -- rad per rad/s of camera turn (the gun tips as you turn)
local SWAY_MAX_ANGVEL = 0 -- rad/s clamp so a camera snap/teleport can't fling the gun
local SWAY_RESPONSE = 11 -- lerp rate; lower = heavier / laggier catch-up
local SWAY_TURN_DIP = 0 -- studs per rad/s of |yaw|; turning either way dips the gun down

-- ─── Recoil jiggle (on fire) ────────────────────────────────────────────────────
-- A tiny random rotational shake added each shot (the positional kick-back is handled by the
-- Fire animation). Decays back to rest via RECOIL_RECOVER so rapid fire reads as a jitter.
local RECOIL_KICK_JIGGLE = 0.03 -- rad of random pitch/yaw/roll per shot (the "jiggle")
local RECOIL_RECOVER = 12 -- how fast the jiggle settles back; higher = snappier recovery

-- ─── Sound variation ─────────────────────────────────────────────────────────
-- Total spread of per-play PlaybackSpeed as a fraction (0.12 = ±6%). Repeated identical
-- samples are what make rapid fire sound like a machine click; a little detune fixes it.
local FIRE_PITCH_VARIATION = 0.12
local EMPTY_PITCH_VARIATION = 0.08

-- Static offset of the whole viewmodel from the camera. +Z pulls the gun back toward the
-- viewer (closer to camera); tweak X/Y to nudge it sideways/up. Applied before sway.
local VIEWMODEL_OFFSET = CFrame.new(-0.85, -0.15, 0.5)

-- ─────────────────────────────────────────────────────────────────────────────

local GunViewModel = {}
GunViewModel.__index = GunViewModel

export type GunViewModel = typeof(setmetatable(
	{} :: {
		_model: Model,
		_hrp: BasePart,
		_anim: Anim.Anim,
		_sway: CFrame,
		_renderConn: RBXScriptConnection,
		_reloading: boolean,
		_destroyed: boolean,
		_lastCamCF: CFrame?,
		_recoil: CFrame,
	},
	GunViewModel
))

function GunViewModel.new(gunName: string, _config: GunConfig): GunViewModel
	local viewModelGuns = game.ReplicatedStorage.Resources.ViewModelGuns
	local gunFolder = viewModelGuns:FindFirstChild(gunName)
	assert(gunFolder, "[GunViewModel] Gun not found in ViewModelGuns: " .. gunName)

	local model = (gunFolder :: Instance):Clone() :: Model

	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.CanCollide = false
			part.CastShadow = false
			-- Born hidden. PlayEquip reveals the model only once the Equip pose has actually
			-- loaded, so the rig never flashes its bind pose on first equip. See _revealWhenReady.
			part.LocalTransparencyModifier = 1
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
		for name, looped in LOOPED do
			anim:SetLooped(name, looped)
		end
	end

	local self: GunViewModel = setmetatable({
		_model = model,
		_hrp = hrp,
		_anim = anim,
		_sway = CFrame.new(),
		_renderConn = nil :: any,
		_reloading = false,
		_destroyed = false,
		_lastCamCF = nil,
		_recoil = CFrame.identity,
	}, GunViewModel) :: GunViewModel

	self._renderConn = RunService.RenderStepped:Connect(function(dt)
		self:_update(dt)
	end)

	return self
end

function GunViewModel._update(self: GunViewModel, dt: number)
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	if dt <= 0 then
		return
	end

	local camCF = camera.CFrame

	-- Camera turn since last frame, expressed as an angular *velocity* (rad/s) so the sway feels
	-- the same regardless of frame rate. Yaw drives horizontal lag, pitch drives vertical lag.
	local lastCF = self._lastCamCF or camCF
	self._lastCamCF = camCF
	local relPitch, relYaw = lastCF:ToObjectSpace(camCF):ToOrientation()
	local yawVel = math.clamp(relYaw / dt, -SWAY_MAX_ANGVEL, SWAY_MAX_ANGVEL)
	local pitchVel = math.clamp(relPitch / dt, -SWAY_MAX_ANGVEL, SWAY_MAX_ANGVEL)

	-- Constant idle breathing bob.
	local t = tick()
	local bobX = math.sin(t * SWAY_IDLE_SPEED) * SWAY_IDLE_AMOUNT
	local bobY = math.cos(t * SWAY_IDLE_SPEED * 0.5) * SWAY_IDLE_AMOUNT_Y

	-- Target pose: idle bob plus a positional/rotational kick opposite the camera turn, so the gun
	-- drags behind the view. Turning in either direction also dips the gun down (|yaw|), rather than
	-- rolling it — a roll would lift the gun on one side and drop it on the other. The lerp below is
	-- what gives it weight.
	local turnDip = math.abs(yawVel) * SWAY_TURN_DIP
	local target = CFrame.new(bobX - yawVel * SWAY_MOUSE_POS, bobY + pitchVel * SWAY_MOUSE_POS - turnDip, 0)
		* CFrame.Angles(pitchVel * SWAY_MOUSE_ROT, -yawVel * SWAY_MOUSE_ROT, 0)

	self._sway = self._sway:Lerp(target, math.min(dt * SWAY_RESPONSE, 1))

	-- Recoil kick settles back toward identity every frame (see PlayFire for where it's added).
	self._recoil = self._recoil:Lerp(CFrame.identity, math.min(dt * RECOIL_RECOVER, 1))

	-- Pin the viewmodel to the camera, offset by our static placement plus the sway and recoil jiggle.
	-- The gun/arms animate relative to this via their own Motor6Ds.
	self._hrp.CFrame = camCF * VIEWMODEL_OFFSET * self._sway * self._recoil
end

-- ─── Animation API ───────────────────────────────────────────────────────────

function GunViewModel.PlayEquip(self: GunViewModel)
	self._reloading = false
	-- Idle loops underneath everything for the lifetime of the viewmodel. Equip/Fire/Reload
	-- play over it at higher priority and simply hand back to it when they end — no
	-- Stopped-event choreography, so overlapping one-shots can't strand the rig poseless.
	self._anim:Play("Idle", 0)
	local track = self._anim:Play("Equip", 0.1)
	if track then
		self:_revealWhenReady(track)
	else
		self:_setHidden(false)
	end
end

function GunViewModel.PlayFire(self: GunViewModel)
	if self._reloading then
		return
	end
	-- Restart Fire explicitly: :Play() on an already-playing track is a no-op, so without
	-- the Stop a fast second click would show no animation at all. Small fade instead of 0
	-- so the restart doesn't pop.
	self._anim:Stop("Fire", 0)
	self._anim:Play("Fire", 0.03, 1, 1)
	-- Slight viewmodel jiggle: a small random rotational shake so rapid fire doesn't look
	-- uniform. No positional kick-back — that's the Fire animation's job. Decays back in _update.
	local jitterPitch = (math.random() - 0.5) * RECOIL_KICK_JIGGLE
	local jitterYaw = (math.random() - 0.5) * RECOIL_KICK_JIGGLE
	local jitterRoll = (math.random() - 0.5) * RECOIL_KICK_JIGGLE
	self._recoil = self._recoil * CFrame.Angles(jitterPitch, jitterYaw, jitterRoll)

	self:_muzzleFlash()
	self:_playSound("Fire", FIRE_PITCH_VARIATION)
end

function GunViewModel.PlayEmpty(self: GunViewModel)
	self:_playSound("EmptyTrigger", EMPTY_PITCH_VARIATION)
end

function GunViewModel.PlayReload(self: GunViewModel): number
	self._reloading = true
	self:_playSound("Reload")

	local track = self._anim:Play("Reload", 0.1)
	local length = if track then track.Length else 0

	if track then
		track.Stopped:Once(function()
			self._reloading = false
		end)
	else
		self._reloading = false
	end

	return length
end

-- ─── Internal helpers ─────────────────────────────────────────────────────────

-- Toggle viewmodel visibility via LocalTransparencyModifier rather than each part's real
-- Transparency, so parts meant to stay invisible (e.g. the HumanoidRootPart) don't become
-- visible when we un-hide. Client-only — never touches replicated state.
function GunViewModel._setHidden(self: GunViewModel, hidden: boolean)
	local modifier = if hidden then 1 else 0
	for _, part in self._model:GetDescendants() do
		if part:IsA("BasePart") then
			part.LocalTransparencyModifier = modifier
		end
	end
end

-- Keep the model hidden until the equip animation's first frame has rendered, so the rig is
-- never seen in its bind pose. LoadAnimation streams in asynchronously; TimePosition only
-- advances past 0 once the animator has sampled the track, which is exactly "first frame done".
-- The ~1s cap guarantees the gun can't stay invisible if the animation fails to load.
function GunViewModel._revealWhenReady(self: GunViewModel, track: AnimationTrack)
	task.spawn(function()
		local deadline = os.clock() + 1
		repeat
			RunService.RenderStepped:Wait()
		until track.TimePosition > 0 or self._destroyed or os.clock() > deadline
		if not self._destroyed then
			self:_setHidden(false)
		end
	end)
end

function GunViewModel._muzzleFlash(self: GunViewModel)
	local handle = self._model:FindFirstChild("Handle") :: BasePart?
	if not handle then
		return
	end

	-- Muzzle effects live under Handle.GunMuzzlePoint: a SpotLight, a Smoke emitter, and a
	-- FlashParticle (the flash sprite). We deliberately emit only Smoke and flash the light —
	-- the FlashParticle image is intentionally left un-emitted.
	local flashPoint = handle:FindFirstChild("GunMuzzlePoint") :: Attachment?
	if not flashPoint then
		return
	end

	local smoke = flashPoint:FindFirstChild("Smoke") :: ParticleEmitter?
	if smoke then
		-- Denser puff that clears quicker: more particles, shorter lifetime than the asset's 1s.

		-- TODO: tweak this in studio instead of creating a new emitter every time.
		smoke.Lifetime = NumberRange.new(0.1, 0.3)
		smoke:Emit(9)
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

-- Plays a fresh clone of the named Sound under Handle rather than the instance itself:
-- re-:Play()ing one instance restarts it, chopping off the previous shot's tail, which is
-- most of what makes rapid fire sound harsh. Clones let tails overlap and free us to
-- detune each play slightly (pitchVariation = total PlaybackSpeed spread, e.g. 0.12 = ±6%).
function GunViewModel._playSound(self: GunViewModel, name: string, pitchVariation: number?)
	local handle = self._model:FindFirstChild("Handle") :: BasePart?
	if not handle then
		return
	end
	local template = handle:FindFirstChild(name) :: Sound?
	if not template then
		return
	end

	local sound = template:Clone()
	if pitchVariation then
		sound.PlaybackSpeed = template.PlaybackSpeed * (1 + (math.random() - 0.5) * pitchVariation)
	end
	sound.Parent = handle
	sound:Play()

	-- TimeLength is 0 until the asset loads; fall back to a generous constant then.
	local lifetime = if sound.TimeLength > 0
		then sound.TimeLength / math.max(sound.PlaybackSpeed, 0.1) + 0.5
		else 4
	Debris:AddItem(sound, lifetime)
end

-- ─── Lifecycle ────────────────────────────────────────────────────────────────

function GunViewModel.Destroy(self: GunViewModel)
	self._destroyed = true
	self._renderConn:Disconnect()
	self._anim:StopAll(0)
	self._model:Destroy()
end

return GunViewModel
