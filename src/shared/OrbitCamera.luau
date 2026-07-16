--!strict
-- Generic drag-to-orbit control for a ViewportFrame's Camera - right-click/touch-drag
-- rotates around a fixed center point at a fixed distance, same idea as orbiting your own
-- character camera. Reuses the same spr spring everything else in Juice uses instead of a
-- bespoke smoothing loop - spr supports CFrame targets directly.
--
-- Once a drag starts on the viewport, tracking switches to UserInputService globally so it
-- keeps following the cursor even if it leaves the frame's bounds mid-drag - a GuiObject's
-- own InputChanged would otherwise stop firing the moment the mouse exits it.
--
-- Deliberately does NOT Spr.stop before each Spr.target call here, unlike the rest of
-- Juice: the goal keeps moving continuously while dragging, and retargeting an existing
-- spring (without stopping it first) lets its velocity carry over between each small
-- mouse-delta update instead of restarting from rest every tick - that's what makes the
-- drag feel like it's chasing the cursor smoothly rather than stepping toward it.
--
-- On release, a big fast swing keeps coasting briefly and decays out (see COAST_DECAY) -
-- not frictionless, just enough momentum to not feel like it stopped dead.
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Shared = game:GetService("ReplicatedStorage").Shared
local Spr = require(Shared.Spr)

local OrbitCamera = {}

type OrbitState = {
	Camera: Camera,
	Center: Vector3,
	Distance: number,
	Yaw: number,
	Pitch: number,
	VelocityYaw: number,
	VelocityPitch: number,
	CoastThread: thread?,
}

local states: { [ViewportFrame]: OrbitState } = {}

local SENSITIVITY = 0.01
local MIN_PITCH = -math.rad(80)
local MAX_PITCH = math.rad(80)
local DEFAULT_PITCH = -math.rad(10)
local ORBIT_SPRING = { damping = 1, frequency = 3 }

-- Momentum after releasing a drag: MAX_COAST_SPEED keeps a wild flick from spinning the
-- model like a top, COAST_DECAY controls how fast it settles (higher = stops sooner).
local MAX_COAST_SPEED = 4 -- rad/s
local COAST_MIN_SPEED = 0.02 -- rad/s - below this we just stop the coast loop
local COAST_DECAY = 5

local function computeCFrame(center: Vector3, yaw: number, pitch: number, distance: number): CFrame
	local rotation = CFrame.Angles(0, yaw, 0) * CFrame.Angles(pitch, 0, 0)
	local offset = rotation:VectorToWorldSpace(Vector3.new(0, 0, distance))
	return CFrame.new(center + offset, center)
end

local function retarget(state: OrbitState)
	Spr.target(state.Camera, ORBIT_SPRING.damping, ORBIT_SPRING.frequency, {
		CFrame = computeCFrame(state.Center, state.Yaw, state.Pitch, state.Distance),
	})
end

local function stopCoast(state: OrbitState)
	if state.CoastThread then
		task.cancel(state.CoastThread)
		state.CoastThread = nil
	end
end

local function startCoast(state: OrbitState)
	stopCoast(state)

	local speed = math.sqrt(state.VelocityYaw ^ 2 + state.VelocityPitch ^ 2)
	if speed < COAST_MIN_SPEED then
		return
	end

	if speed > MAX_COAST_SPEED then
		local scale = MAX_COAST_SPEED / speed
		state.VelocityYaw *= scale
		state.VelocityPitch *= scale
	end

	state.CoastThread = task.spawn(function()
		while true do
			local dt = RunService.Heartbeat:Wait()

			state.Yaw += state.VelocityYaw * dt
			state.Pitch = math.clamp(state.Pitch + state.VelocityPitch * dt, MIN_PITCH, MAX_PITCH)

			local decay = math.exp(-COAST_DECAY * dt)
			state.VelocityYaw *= decay
			state.VelocityPitch *= decay

			retarget(state)

			if math.sqrt(state.VelocityYaw ^ 2 + state.VelocityPitch ^ 2) < COAST_MIN_SPEED then
				break
			end
		end
		state.CoastThread = nil
	end)
end

-- Call every time a viewport's content is (re)built with a fresh Camera/center/distance -
-- e.g. every time a different class gets previewed. Always resets to the default
-- yaw/pitch (deliberately does NOT preserve whatever the user last dragged to - a fresh
-- model/class should start from the same clean angle every time). Wires the drag input
-- the first time a given ViewportFrame is seen; later calls just reset + retarget the
-- existing state instead of stacking duplicate input connections.
function OrbitCamera.Attach(viewport: ViewportFrame, camera: Camera, center: Vector3, distance: number)
	-- GuiObjects need Active = true to receive input at all (InputBegan etc. just never
	-- fire otherwise, input passes through to whatever's behind them) - this art defaults
	-- ViewportFrames to false like most of its decorative Frames.
	viewport.Active = true

	local state = states[viewport]
	if state then
		-- The old camera was just destroyed by the caller (ClearAllChildren, rebuilding
		-- the viewport's contents) - if it still has a live spr spring, that spring's
		-- entry in Spr's internal table would reference this now-destroyed Instance
		-- forever (nothing ever removes it otherwise). Stop it before dropping our own
		-- reference so it actually gets cleaned up.
		Spr.stop(state.Camera)
		stopCoast(state)

		state.Camera = camera
		state.Center = center
		state.Distance = distance
		state.Yaw = 0
		state.Pitch = DEFAULT_PITCH
		state.VelocityYaw = 0
		state.VelocityPitch = 0
		-- Fresh Camera instance each rebuild - nothing to spring from yet, snap immediately.
		camera.CFrame = computeCFrame(center, state.Yaw, state.Pitch, distance)
		return
	end

	state = {
		Camera = camera,
		Center = center,
		Distance = distance,
		Yaw = 0,
		Pitch = DEFAULT_PITCH,
		VelocityYaw = 0,
		VelocityPitch = 0,
		CoastThread = nil,
	}
	states[viewport] = state
	camera.CFrame = computeCFrame(center, state.Yaw, state.Pitch, distance)

	local dragging = false
	local lastPosition = Vector2.new()
	local lastSampleTime = os.clock()

	local function isDragInput(input: InputObject): boolean
		return input.UserInputType == Enum.UserInputType.MouseButton2 or input.UserInputType == Enum.UserInputType.Touch
	end

	viewport.InputBegan:Connect(function(input: InputObject)
		if not isDragInput(input) then
			return
		end
		stopCoast(state)
		dragging = true
		lastPosition = Vector2.new(input.Position.X, input.Position.Y)
		lastSampleTime = os.clock()
		state.VelocityYaw = 0
		state.VelocityPitch = 0
	end)

	UserInputService.InputChanged:Connect(function(input: InputObject)
		if not dragging then
			return
		end
		if input.UserInputType ~= Enum.UserInputType.MouseMovement and input.UserInputType ~= Enum.UserInputType.Touch then
			return
		end

		local now = os.clock()
		local dt = math.max(now - lastSampleTime, 1 / 240)
		lastSampleTime = now

		local position = Vector2.new(input.Position.X, input.Position.Y)
		local delta = position - lastPosition
		lastPosition = position

		local yawDelta = -delta.X * SENSITIVITY
		local pitchDelta = -delta.Y * SENSITIVITY

		state.Yaw += yawDelta
		state.Pitch = math.clamp(state.Pitch + pitchDelta, MIN_PITCH, MAX_PITCH)
		state.VelocityYaw = yawDelta / dt
		state.VelocityPitch = pitchDelta / dt
		retarget(state)
	end)

	UserInputService.InputEnded:Connect(function(input: InputObject)
		if not isDragInput(input) then
			return
		end
		dragging = false
		startCoast(state)
	end)
end

-- For cases where the viewport's content isn't being rebuilt (so Attach won't run again)
-- but the rotation should still snap back to default - e.g. the menu closing. No-op if
-- this viewport was never attached.
function OrbitCamera.Reset(viewport: ViewportFrame)
	local state = states[viewport]
	if not state then
		return
	end

	stopCoast(state)
	Spr.stop(state.Camera)

	state.Yaw = 0
	state.Pitch = DEFAULT_PITCH
	state.VelocityYaw = 0
	state.VelocityPitch = 0
	state.Camera.CFrame = computeCFrame(state.Center, state.Yaw, state.Pitch, state.Distance)
end

return OrbitCamera
