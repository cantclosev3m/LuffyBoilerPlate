--!strict
-- ToolViewModel — first-person arm + tool visual.
-- Clones the shared ViewModel (arm + HandlePoint) from Resources, then welds
-- the specific tool's Handle onto HandlePoint via the pre-existing ToolWeld.
-- Follows the camera each frame with spring sway + walk bob + idle sway.
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Players = game:GetService("Players")

-- ── Tuning ────────────────────────────────────────────────────────────────────
-- All feel parameters live here. Tweak these without touching the math below.
local TUNE = {
	-- Spring behaviour
	swayStiffness = 40, -- how snappy the mouse sway spring is
	swayDamping = 8, -- how quickly it settles
	mouseDelta = 5, -- max mouse-delta input (clamps big flicks)
	mouseScale = 0.04, -- mouse movement → spring target magnitude

	-- Mouse sway → output
	swayPos = 0.12, -- spring value → position offset
	swayRotPitch = 0.07, -- spring Y → pitch rotation
	swayRotYaw = 0.07, -- spring X → yaw rotation
	swayRotRoll = 0.03, -- spring X → roll

	-- Foot-step bob
	bobSpeed = 4, -- cycle frequency while walking
	bobX = 0.03, -- lateral distance
	bobY = 0.02, -- vertical dip (downward)
	bobZFwd = 0.008, -- forward dip per step (into scene)
	bobZBack = 0.0001, -- backward return (keep small vs forward)

	-- Idle / walk sway
	idleFreqX = 0.9, -- lateral oscillation Hz
	idleFreqY = 1.4, -- vertical oscillation Hz (different = feels natural)
	idleAmpBase = 0.6, -- oscillation amplitude at rest
	idleAmpWalk = 1.4, -- extra amplitude added while walking
	idlePosX = 0.022, -- idle X → lateral position
	idlePosY = 0.014, -- idle Y → vertical position
	idleRotPitch = 0.010, -- idle Y → pitch rotation
	idleRotYaw = 0.015, -- idle X → yaw rotation
	idleRotRoll = 0.008, -- idle X → roll

	-- Base arm position relative to camera
	offsetY = -0.6,
	offsetZ = -0.4,
}
-- ─────────────────────────────────────────────────────────────────────────────

type Spring = { value: number, velocity: number }

local function newSpring(): Spring
	return { value = 0, velocity = 0 }
end

local function stepSpring(s: Spring, target: number, stiffness: number, damping: number, dt: number): number
	local force = (target - s.value) * stiffness - s.velocity * damping
	s.velocity += force * dt
	s.value += s.velocity * dt
	return s.value
end

local ToolViewModel = {}
ToolViewModel.__index = ToolViewModel

export type ToolViewModel = typeof(setmetatable(
	{} :: {
		_vm: Model,
		_hrp: BasePart,
		_handlePoint: BasePart?,
		_toolModel: Model?,
		_swayX: Spring,
		_swayY: Spring,
		_bobTime: number,
		_bobAmp: number,
		_idleTime: number,
		_walkAmp: number,
		_renderConn: RBXScriptConnection,
	},
	ToolViewModel
))

-- Parents a cloned tool into the arm and welds it to HandlePoint.
-- The arm (vm) must already be in workspace before this is called so that
-- WeldConstraints can activate and PivotTo uses valid world CFrames.
function ToolViewModel._attachTool(self: ToolViewModel, toolName: string)
	local toolTemplate = game.ReplicatedStorage.Resources.ViewModelTools:FindFirstChild(toolName)
	assert(toolTemplate, "[ToolViewModel] Tool not found in ViewModelTools: " .. toolName)

	local tool = (toolTemplate :: Instance):Clone() :: Model
	local toolHandle = tool:FindFirstChild("Handle") :: BasePart?
	assert(toolHandle, "[ToolViewModel] Handle missing from tool: " .. toolName)

	for _, part in tool:GetDescendants() do
		if part:IsA("BasePart") then
			part.CanCollide = false
			part.CastShadow = false
		end
	end

	local slot = self._vm:FindFirstChild("ToolModel") :: Model?
	tool.Parent = if slot then slot else self._vm

	local hp = self._handlePoint
	if hp then
		tool:PivotTo(hp.CFrame)
		local weld = hp:FindFirstChild("ToolWeld") :: WeldConstraint?
		if weld then
			weld.Part1 = tool.PrimaryPart or toolHandle
		end
	end

	self._toolModel = tool
end

function ToolViewModel.new(toolName: string): ToolViewModel
	local resources = game.ReplicatedStorage.Resources
	local vm = resources.ViewModel:Clone() :: Model

	local handlePoint = vm:FindFirstChild("HandlePoint") :: BasePart?
	if handlePoint then
		handlePoint.Transparency = 1
	end

	local humanoid = vm:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	end

	local hrp = vm:FindFirstChild("HumanoidRootPart") :: BasePart
	assert(hrp, "[ToolViewModel] HumanoidRootPart missing from ViewModel")
	hrp.Anchored = true

	local cam = workspace.CurrentCamera
	hrp.CFrame = if cam then cam.CFrame else CFrame.new()

	-- Must be in workspace before _attachTool so welds activate
	vm.Parent = workspace

	local self: ToolViewModel = setmetatable({
		_vm          = vm,
		_hrp         = hrp,
		_handlePoint = handlePoint,
		_toolModel   = nil,
		_swayX       = newSpring(),
		_swayY       = newSpring(),
		_bobTime     = 0,
		_bobAmp      = 0,
		_idleTime    = 0,
		_walkAmp     = 0,
		_renderConn  = nil :: any,
	}, ToolViewModel) :: ToolViewModel

	self:_attachTool(toolName)

	self._renderConn = RunService.RenderStepped:Connect(function(dt)
		self:_update(dt)
	end)

	return self
end

-- Replaces just the tool mesh, keeping the arm alive.
function ToolViewModel.SwapTool(self: ToolViewModel, toolName: string)
	if self._toolModel then
		local hp = self._handlePoint
		if hp then
			local weld = hp:FindFirstChild("ToolWeld") :: WeldConstraint?
			if weld then
				weld.Part1 = nil :: any
			end
		end
		self._toolModel:Destroy()
		self._toolModel = nil
	end
	self:_attachTool(toolName)
end

function ToolViewModel._update(self: ToolViewModel, dt: number)
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end

	-- Mouse sway (spring)
	local delta = UserInputService:GetMouseDelta()
	local sx = stepSpring(
		self._swayX,
		-math.clamp(delta.X, -TUNE.mouseDelta, TUNE.mouseDelta) * TUNE.mouseScale,
		TUNE.swayStiffness,
		TUNE.swayDamping,
		dt
	)
	local sy = stepSpring(
		self._swayY,
		-math.clamp(delta.Y, -TUNE.mouseDelta, TUNE.mouseDelta) * TUNE.mouseScale,
		TUNE.swayStiffness,
		TUNE.swayDamping,
		dt
	)

	local char = Players.LocalPlayer.Character
	local charHRP = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local vel = if charHRP then charHRP.AssemblyLinearVelocity else Vector3.zero
	local hSpeed = Vector3.new(vel.X, 0, vel.Z).Magnitude

	-- Smoothed walk amplitude (prevents snap when stopping)
	if hSpeed > 1 then
		self._walkAmp = math.min(self._walkAmp + dt * 5, 1)
		self._bobAmp = math.min(self._bobAmp + dt * 6, 1)
		self._bobTime += dt * TUNE.bobSpeed
	else
		self._walkAmp = math.max(self._walkAmp - dt * 6, 0)
		self._bobAmp = math.max(self._bobAmp - dt * 8, 0)
	end

	-- Foot-step bob
	local bobSin = math.sin(self._bobTime) * self._bobAmp
	local bobX = bobSin * TUNE.bobX
	local bobY = math.abs(bobSin) * -TUNE.bobY
	local bobZ = math.max(bobSin, 0) * -TUNE.bobZFwd + math.min(bobSin, 0) * TUNE.bobZBack

	-- Idle / walk sway (two frequencies so it never feels like a simple loop)
	self._idleTime += dt
	local idleAmp = TUNE.idleAmpBase + self._walkAmp * TUNE.idleAmpWalk
	local idleX = math.sin(self._idleTime * TUNE.idleFreqX) * idleAmp
	local idleY = math.sin(self._idleTime * TUNE.idleFreqY + 1.0) * idleAmp * 0.5

	local posOffset = CFrame.new(
		sx * TUNE.swayPos + bobX + idleX * TUNE.idlePosX,
		sy * TUNE.swayPos + bobY + idleY * TUNE.idlePosY,
		bobZ
	)
	local rotOffset = CFrame.Angles(
		sy * TUNE.swayRotPitch + idleY * TUNE.idleRotPitch,
		-sx * TUNE.swayRotYaw + idleX * TUNE.idleRotYaw,
		-sx * TUNE.swayRotRoll + idleX * TUNE.idleRotRoll
	)

	self._hrp.CFrame = camera.CFrame * CFrame.new(0, TUNE.offsetY, TUNE.offsetZ) * posOffset * rotOffset
end

function ToolViewModel.Destroy(self: ToolViewModel)
	self._renderConn:Disconnect()
	self._vm:Destroy()
end

return ToolViewModel
