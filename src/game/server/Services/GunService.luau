--!strict
-- GunService — server-authoritative gun state: validation, damage, ammo, reload.
-- Ammo lives here, not on the client. The client sends requests; the server
-- confirms and pushes authoritative ammo counts back via AmmoUpdate.
local GunService = {}

local Players = game:GetService("Players")

local Shared = game.ReplicatedStorage.Shared
local GunNetwork = require(Shared.GunNetwork)
local GunConfigs = require(Shared.GunConfigs)

local FIRE_RATE_BUFFER = 0.05  -- seconds of leniency on the rate limit
local ORIGIN_TOLERANCE = 30    -- max studs from character HRP to claimed origin

type GunState = {
	ammo: number,
	isReloading: boolean,
}

type PlayerData = {
	lastFire: number,
	guns: { [string]: GunState },
}

local playerData: { [Player]: PlayerData } = {}

local function getData(player: Player): PlayerData
	if not playerData[player] then
		playerData[player] = { lastFire = 0, guns = {} }
	end
	return playerData[player] :: PlayerData
end

local function getGunState(player: Player, gunName: string): GunState
	local data = getData(player)
	if not data.guns[gunName] then
		local config = GunConfigs[gunName]
		data.guns[gunName] = {
			ammo = if config then config.magazineSize else 0,
			isReloading = false,
		}
	end
	return data.guns[gunName] :: GunState
end

local function broadcastHitEffect(position: Vector3, normal: Vector3)
	for _, p in Players:GetPlayers() do
		GunNetwork.HitEffect:Server():Fire(p, position, normal)
	end
end

-- ─── Lifecycle ────────────────────────────────────────────────────────────────

function GunService.Init()

	-- ── Fire ──────────────────────────────────────────────────────────────────
	GunNetwork.Fire:Server():On(function(player: Player, gunName: string, origin: Vector3, direction: Vector3)
		local config = GunConfigs[gunName]
		if not config then
			warn("[GunService] Unknown gun from", player.Name, ":", gunName)
			return
		end

		local char = player.Character
		if not char then return end
		local humanoid = char:FindFirstChildOfClass("Humanoid") :: Humanoid?
		if not humanoid or humanoid.Health <= 0 then return end
		local hrp = char:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not hrp then return end

		-- Rate limit
		local data = getData(player)
		local now = os.clock()
		if now - data.lastFire < config.fireRate - FIRE_RATE_BUFFER then
			warn("[GunService] Rate limit exceeded for", player.Name)
			return
		end
		data.lastFire = now

		-- Origin sanity check
		if (origin - hrp.Position).Magnitude > ORIGIN_TOLERANCE then
			warn("[GunService] Suspicious origin from", player.Name)
			return
		end

		-- Ammo check
		local gunState = getGunState(player, gunName)
		if gunState.ammo <= 0 then
			warn("[GunService] No ammo for", player.Name)
			return
		end

		-- Decrement and push update
		gunState.ammo -= 1
		GunNetwork.AmmoUpdate:Server():Fire(player, gunState.ammo)

		-- Server-side raycast
		local rayParams = RaycastParams.new()
		rayParams.FilterType = Enum.RaycastFilterType.Exclude
		rayParams.FilterDescendantsInstances = { char }

		local result = workspace:Raycast(origin, direction.Unit * config.range, rayParams)
		if not result then return end

		broadcastHitEffect(result.Position, result.Normal)

		local hitChar = result.Instance.Parent
		if not hitChar then return end
		local hitHumanoid = hitChar:FindFirstChildOfClass("Humanoid") :: Humanoid?
		if not hitHumanoid or hitHumanoid.Health <= 0 then return end
		if Players:GetPlayerFromCharacter(hitChar :: Model) == player then return end

		hitHumanoid:TakeDamage(config.damage)
	end)

	-- ── Reload ────────────────────────────────────────────────────────────────
	GunNetwork.RequestReload:Server():On(function(player: Player, gunName: string)
		local config = GunConfigs[gunName]
		if not config then return end

		-- Player must have the tool equipped in their character
		local char = player.Character
		if not char then return end
		if not char:FindFirstChild(gunName) then return end

		local humanoid = char:FindFirstChildOfClass("Humanoid") :: Humanoid?
		if not humanoid or humanoid.Health <= 0 then return end

		local gunState = getGunState(player, gunName)
		if gunState.isReloading then return end
		if gunState.ammo >= config.magazineSize then return end

		gunState.isReloading = true
		GunNetwork.ReloadStart:Server():Fire(player, config.reloadTime)

		task.delay(config.reloadTime, function()
			-- Guard against the player dying or switching guns during reload
			local currentChar = player.Character
			if not currentChar or not currentChar:FindFirstChild(gunName) then
				gunState.isReloading = false
				return
			end
			gunState.ammo = config.magazineSize
			gunState.isReloading = false
			GunNetwork.AmmoUpdate:Server():Fire(player, gunState.ammo)
		end)
	end)

	Players.PlayerRemoving:Connect(function(player)
		playerData[player] = nil
	end)
end

function GunService.Start() end

return GunService
