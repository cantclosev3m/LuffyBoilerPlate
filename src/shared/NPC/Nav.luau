--!strict
local PathfindingService = game:GetService("PathfindingService")

local PROXIMITY = 3
local TIMEOUT = 8
local STEP = 0.1
local FLAT = Vector3.new(1, 0, 1)

type NavState = {
	humanoid: Humanoid,
	hrp: BasePart,
	_path: Path?,
	_pathSettings: { [string]: any }?,
	_navStopped: boolean,
}

local Nav = {}

local function getPath(state: NavState): Path
	if not state._path then
		state._path = PathfindingService:CreatePath(state._pathSettings or {
			AgentRadius = 2,
			AgentHeight = 5,
			AgentCanJump = true,
		})
	end
	return state._path :: Path
end

-- Stop movement immediately.
function Nav.stop(state: NavState)
	state._navStopped = true
	state.humanoid:MoveTo(state.hrp.Position)
end

-- Move to target using PathfindingService. Blocks until arrived, stopped, or timed out.
-- Returns true if the NPC reached the destination.
function Nav.moveTo(state: NavState, target: Vector3): boolean
	state._navStopped = false

	local hrp = state.hrp
	local humanoid = state.humanoid

	if (hrp.Position - target).Magnitude < PROXIMITY then
		return true
	end

	local path = getPath(state)
	local blockedConn = path.Blocked:Connect(function()
		state._navStopped = true
	end)

	local ok = pcall(function()
		path:ComputeAsync(hrp.Position, target)
	end)

	local function walkToPoint(pos: Vector3, jump: boolean)
		if state._navStopped then return end
		humanoid:MoveTo(pos)
		if jump then humanoid.Jump = true end
		local elapsed = 0
		while not state._navStopped do
			elapsed += task.wait(STEP)
			if elapsed >= TIMEOUT then state._navStopped = true; break end
			if (hrp.Position * FLAT - pos * FLAT).Magnitude < PROXIMITY then break end
		end
	end

	if ok and path.Status == Enum.PathStatus.Success then
		for _, wp in path:GetWaypoints() do
			if state._navStopped then break end
			walkToPoint(wp.Position, wp.Action == Enum.PathWaypointAction.Jump)
		end
	else
		walkToPoint(target, false)
	end

	blockedConn:Disconnect()
	return not state._navStopped
end

return Nav
