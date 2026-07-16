--!strict
local PathfindingService = game:GetService("PathfindingService")

local ARRIVE_PROXIMITY = 3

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

-- Stop movement immediately. Also triggers MoveToFinished so any blocked
-- moveTo / moveDirect call unblocks and returns in the same frame.
function Nav.stop(state: NavState)
	state._navStopped = true
	state.humanoid:MoveTo(state.hrp.Position)
end

-- Move to target using PathfindingService.
-- Blocks until the NPC arrives, Nav.stop is called, or the path is blocked.
-- Returns true if the NPC reached the destination.
--
-- Smooth movement: issues the next waypoint immediately inside the same frame
-- that MoveToFinished fires — the humanoid never decelerates to a stop between
-- waypoints. Requires all NPC BaseParts to have SetNetworkOwner(nil) so that
-- server-issued MoveTo commands apply without replication lag.
function Nav.moveTo(state: NavState, target: Vector3): boolean
	state._navStopped = false

	local hrp      = state.hrp
	local humanoid = state.humanoid

	if (hrp.Position - target).Magnitude < ARRIVE_PROXIMITY then
		return true
	end

	local path = getPath(state)

	-- When the path is blocked, stop and unblock MoveToFinished:Wait()
	local blockedConn = path.Blocked:Connect(function()
		Nav.stop(state)
	end)

	-- Pre-warm: NPC starts walking toward target immediately while path computes
	humanoid:MoveTo(target)

	local ok = pcall(function()
		path:ComputeAsync(hrp.Position, target)
	end)

	if ok and path.Status == Enum.PathStatus.Success then
		for _, wp in path:GetWaypoints() do
			if state._navStopped then break end
			humanoid:MoveTo(wp.Position)
			if wp.Action == Enum.PathWaypointAction.Jump then
				humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
			end
			-- Wait for arrival. Nav.stop fires MoveTo(hrp.Position) which resolves
			-- this immediately, then _navStopped breaks the loop next iteration.
			humanoid.MoveToFinished:Wait()
		end
	else
		-- Fallback: direct walk, no waypoints
		humanoid:MoveTo(target)
		humanoid.MoveToFinished:Wait()
	end

	blockedConn:Disconnect()
	return not state._navStopped
end

-- Move directly to target without pathfinding.
-- Use for short distances or obstacle-free paths (e.g. queue slot shifts).
-- Blocks until arrived or Nav.stop is called.
function Nav.moveDirect(state: NavState, target: Vector3): boolean
	state._navStopped = false
	if (state.hrp.Position - target).Magnitude < ARRIVE_PROXIMITY then
		return true
	end
	state.humanoid:MoveTo(target)
	state.humanoid.MoveToFinished:Wait()
	return not state._navStopped
end

return Nav
