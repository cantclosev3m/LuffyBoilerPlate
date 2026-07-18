--!strict
local CollectionService = game:GetService("CollectionService")
local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Shared         = ReplicatedStorage.Shared
local NPC            = require(Shared.NPC.NPC)
local Queue          = require(Shared.NPC.Queue)
local JoinQueue      = require(Shared.NPC.Behaviors.JoinQueue)
local WalkTo         = require(Shared.NPC.Behaviors.WalkTo)
local EntityRegistry = require(Shared.Debug.EntityRegistry)
local NPCTypes       = require(ReplicatedStorage.Config.NPCTypes)

local DebugInspectorService = require(ServerStorage.Server.Services.DebugInspectorService)
local RoundService          = require(ServerStorage.Server.Services.RoundService)

export type NPCEntry = {
	infected: boolean,
	npcType: string,
	npcState: NPC.State,
}

local QUEUE_ID = "main"

-- NPCs must not be shoved off their queue slots (or body-blocked) by players, and queue
-- neighbours shouldn't jostle each other either. Both groups still collide with Default:
-- the floor lives there, and so does the metal detector's trigger volume — collision
-- filtering also suppresses Touched events, so an NPC group that ignored Default would
-- silently stop the detector scanning (and drop NPCs through the map).
local NPC_GROUP = "NPC"
local PLAYER_GROUP = "PlayerCharacter"

-- Every spawned NPC is tagged so the client-side XRay tool picks it up, and pointed at the
-- Default rig so all variants read identically through the tool. See XRay/init.luau.
local XRAY_TAG  = "XRayTarget"
local XRAY_RIG  = "NPC/Default"

local spawnPoint: BasePart = nil :: any
local finishPart: BasePart = nil :: any
local npcFolder: Folder    = nil :: any

-- Cosmetic-only variants (different outfits, identical rig). Cached at Init rather than
-- re-read per spawn: GetChildren allocates a fresh array every call, and this is on the
-- spawn path for the whole round.
local variants: { Model } = {}
local lastVariantIndex: number? = nil

local activeNPCs: { [Model]: NPCEntry } = {}
local spawnCount = 0
local spawnThread: thread? = nil
local scheduledThreads: { thread } = {}

-- ── Variant pick ──────────────────────────────────────────────────────────────

-- Uniform over every variant except the one used last, so the same outfit never appears
-- twice in a row. Done by index-shifting instead of reroll-until-different: pick from the
-- n-1 candidates that aren't `last`, then shift past it. One `math.random` call, no loop —
-- a reroll loop's worst case is unbounded, and with few variants it retries often.
local function pickVariant(): Model
	local n = #variants
	if n == 1 then
		lastVariantIndex = 1
		return variants[1]
	end

	local index: number
	if lastVariantIndex then
		index = math.random(1, n - 1)
		if index >= lastVariantIndex then
			index += 1
		end
	else
		index = math.random(1, n)
	end

	lastVariantIndex = index
	return variants[index]
end

-- ── NPC lifecycle ─────────────────────────────────────────────────────────────

local function onNPCRemoved(model: Model)
	activeNPCs[model] = nil
	if RoundService.getState() == "DAY_CLEARING" and next(activeNPCs) == nil then
		RoundService.allNPCsCleared()
	end
end

local function spawnNPC(npcType: string, infected: boolean)
	local typeConfig = NPCTypes[npcType]
	if not typeConfig then
		warn("[NPCSpawnerService] Unknown NPC type:", npcType)
		return
	end

	if not Queue.hasRoom(QUEUE_ID) then return end

	spawnCount += 1
	local npcName = "NPC_" .. spawnCount
	local model = pickVariant():Clone() :: Model
	model.Name = npcName

	-- Every variant template ships with an anchored HumanoidRootPart (normal when a rig is
	-- posed in Studio, and harmless there). Spawned it is not: an anchored root cannot be
	-- moved by the Humanoid, so the NPC stands frozen at the spawn point and never queues.
	-- Unanchoring the whole clone rather than just the root, because a single anchored part
	-- anywhere in the assembly welds the rest solid and produces the same freeze — nothing on
	-- a character rig should be anchored at runtime.
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			(part :: BasePart).Anchored = false;
			(part :: BasePart).CollisionGroup = NPC_GROUP
		end
	end

	model:PivotTo(CFrame.new(spawnPoint.Position + Vector3.new(0, 3, 0)))

	-- The XRay tool renders the Default rig for every NPC rather than the variant's own
	-- model, so all outfits read the same through the tool. Safe because every variant
	-- shares Default's R15 Motor6D names, which is what XRaySync mirrors to animate the
	-- clone — a variant with a different rig would desync and must not set this.
	model:SetAttribute("XRayRig", XRAY_RIG)

	-- Which infection marks show is derived client-side from this seed, so the same NPC
	-- shows the same marks on every client and across re-equips. Absent = clean.
	--
	-- NOTE: attributes replicate to every client, so a determined player can read infection
	-- status without ever equipping the XRay. That's accepted for now — this is PvE and the
	-- tool exists to reveal exactly this — but it is the one thing to change if it ever
	-- matters. The client reads it in exactly one place (XRay/InfectionMarks.getSeed), so
	-- swapping to "server pushes seeds only to players holding the XRay" is contained.
	if infected then
		model:SetAttribute("InfectionSeed", math.random(1, 2 ^ 31 - 1))
	end

	local animateScript = model:FindFirstChild("Animate", true)
	if animateScript and animateScript:IsA("Script") then
		animateScript.Enabled = false
	end

	model.Parent = npcFolder

	-- SetNetworkOwner throws on anchored parts (and on anything welded to one), and this runs
	-- inside the spawn loop's thread — an uncaught throw here kills that thread outright and
	-- spawning stops for the rest of the round, from one bad part. CanSetNetworkOwnership is
	-- the supported check and covers the welded-to-anchored case, which is not visible from
	-- the part's own Anchored flag.
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") and (part :: BasePart):CanSetNetworkOwnership() then
			(part :: BasePart):SetNetworkOwner(nil)
		end
	end

	task.wait()

	if animateScript and animateScript:IsA("Script") then
		animateScript.Enabled = true
	end

	local npcState = NPC.create(model)
	npcState.humanoid.WalkSpeed = typeConfig.walkSpeed

	-- Tagged only once the model is fully built and parented, never before. The client picks
	-- targets up via GetInstanceAddedSignal, and XRaySync silently skips any source without a
	-- HumanoidRootPart (buildClone returns nil). Tagging pre-parent races replication: the tag
	-- can reach the client before the rig's parts do, and the NPC is then dropped from the
	-- viewport for good with no error to explain it.
	CollectionService:AddTag(model, XRAY_TAG)

	EntityRegistry.register(npcName, model)
	DebugInspectorService.attachProvider(model, NPC.createDebugProvider(npcState))

	activeNPCs[model] = { infected = infected, npcType = npcType, npcState = npcState }

	model.AncestryChanged:Connect(function()
		if not model:IsDescendantOf(game) then
			onNPCRemoved(model)
		end
	end)

	NPC.run(npcState, {
		JoinQueue(QUEUE_ID),
		WalkTo(finishPart),
		{
			name = "Despawn",
			run = function(s, complete)
				EntityRegistry.unregister(npcName)
				DebugInspectorService.detachAll(model)
				s.npc:Destroy()
				complete()
			end,
		},
	})
end

-- ── Collision groups ──────────────────────────────────────────────────────────

local function assignCharacterGroup(character: Model)
	for _, part in character:GetDescendants() do
		if part:IsA("BasePart") then
			(part :: BasePart).CollisionGroup = PLAYER_GROUP
		end
	end
	-- Accessories and tools weld in after CharacterAdded fires; without this a late-added
	-- handle sits in Default and still shoves NPCs around.
	character.DescendantAdded:Connect(function(desc)
		if desc:IsA("BasePart") then
			(desc :: BasePart).CollisionGroup = PLAYER_GROUP
		end
	end)
end

local function setupCollisionGroups()
	PhysicsService:RegisterCollisionGroup(NPC_GROUP)
	PhysicsService:RegisterCollisionGroup(PLAYER_GROUP)
	PhysicsService:CollisionGroupSetCollidable(NPC_GROUP, PLAYER_GROUP, false)
	PhysicsService:CollisionGroupSetCollidable(NPC_GROUP, NPC_GROUP, false)

	local function onPlayer(player: Player)
		player.CharacterAdded:Connect(assignCharacterGroup)
		if player.Character then
			assignCharacterGroup(player.Character)
		end
	end

	Players.PlayerAdded:Connect(onPlayer)
	for _, player in Players:GetPlayers() do
		onPlayer(player)
	end
end

-- ── Weighted pool pick ────────────────────────────────────────────────────────

local function pickFromPool(): (string, boolean)
	local config = RoundService.getDayConfig()
	local pool = config.npcPool

	local total = 0
	for _, entry in pool do total += entry.weight end

	local roll = math.random() * total
	local acc = 0
	local chosen = pool[1]
	for _, entry in pool do
		acc += entry.weight
		if roll <= acc then chosen = entry; break end
	end

	local infected = if chosen.forceInfected ~= nil
		then chosen.forceInfected :: boolean
		else math.random() < config.infectedChance

	return chosen.npcType, infected
end

local function startSpawning()
	local config = RoundService.getDayConfig()

	spawnThread = task.spawn(function()
		while RoundService.getState() == "DAY_RUNNING" do
			local interval = math.random(config.spawnInterval.min, config.spawnInterval.max)
			task.wait(interval)
			if RoundService.getState() ~= "DAY_RUNNING" then break end
			local npcType, infected = pickFromPool()
			spawnNPC(npcType, infected)
		end
	end)

	if config.scheduledSpawns then
		for _, scheduled in config.scheduledSpawns do
			local t = task.delay(
				math.max(0, config.clockDuration - scheduled.atRemaining),
				function()
					local state = RoundService.getState()
					if state == "DAY_RUNNING" or state == "EVENT_PAUSED" then
						local inf = if scheduled.infected ~= nil
							then scheduled.infected :: boolean
							else math.random() < config.infectedChance
						spawnNPC(scheduled.npcType, inf)
					end
				end
			)
			table.insert(scheduledThreads, t)
		end
	end
end

local function stopSpawning()
	if spawnThread then
		task.cancel(spawnThread)
		spawnThread = nil
	end
	for _, t in scheduledThreads do task.cancel(t) end
	table.clear(scheduledThreads)
end

-- ── Public API ────────────────────────────────────────────────────────────────

local NPCSpawnerService = {}

function NPCSpawnerService.getEntry(model: Model): NPCEntry?
	return activeNPCs[model]
end

-- The spawned NPC currently at the front of a given queue, if any. Takes the queue id so
-- callers that control one of several queues (ButtonStationService) aren't tied to the single
-- queue this service happens to spawn into.
function NPCSpawnerService.getAtFrontOf(queueId: string): (Model?, NPCEntry?)
	for model, entry in activeNPCs do
		if Queue.isAtFront(queueId, model) then
			return model, entry
		end
	end
	return nil, nil
end

function NPCSpawnerService.getAtGateFront(): (Model?, NPCEntry?)
	return NPCSpawnerService.getAtFrontOf(QUEUE_ID)
end

function NPCSpawnerService.getActiveCount(): number
	local n = 0
	for _ in activeNPCs do n += 1 end
	return n
end

function NPCSpawnerService.spawnSpecific(npcType: string, overrides: { infected: boolean? }?)
	local infected = if overrides and overrides.infected ~= nil
		then overrides.infected :: boolean
		else math.random() < RoundService.getDayConfig().infectedChance
	spawnNPC(npcType, infected)
end

-- ── Init / Start ──────────────────────────────────────────────────────────────

function NPCSpawnerService.Init()
	setupCollisionGroups()

	local queueFolder = workspace:WaitForChild("Queue") :: Folder
	local numbered: { [number]: BasePart } = {}
	local maxN = 0
	for _, child in queueFolder:GetChildren() do
		if child:IsA("BasePart") then
			local n = tonumber(child.Name)
			if n then
				numbered[n] = child :: BasePart
				if n > maxN then maxN = n end
			end
		end
	end
	assert(maxN > 0, "[NPCSpawnerService] No numbered BasePart children in workspace.Queue")

	local slots: { BasePart } = {}
	for i = maxN, 1, -1 do
		if numbered[i] then table.insert(slots, numbered[i]) end
	end
	Queue.register({ id = QUEUE_ID, slots = slots, gated = true })

	spawnPoint = workspace:WaitForChild("NPCSpawn") :: BasePart
	finishPart = workspace:WaitForChild("Finish") :: BasePart

	-- Resources.NPC holds the shared Default rig plus a NPCVariants folder of cosmetic
	-- variants. Anything that isn't a Model (or that lacks a HumanoidRootPart, which
	-- NPC.create asserts on) is skipped here rather than erroring mid-round on spawn.
	local npcRoot = ReplicatedStorage:WaitForChild("Resources"):WaitForChild("NPC")
	local variantFolder = npcRoot:WaitForChild("NPCVariants")

	for _, child in variantFolder:GetChildren() do
		if child:IsA("Model") and child:FindFirstChild("HumanoidRootPart") then
			table.insert(variants, child)
		else
			warn(`[NPCSpawnerService] Skipping "{child.Name}" in NPCVariants — not a Model with a HumanoidRootPart`)
		end
	end

	assert(#variants > 0, "[NPCSpawnerService] No usable NPC variants in Resources.NPC.NPCVariants")

	local existing = workspace:FindFirstChild("SpawnedNPCs")
	if existing and existing:IsA("Folder") then
		npcFolder = existing :: Folder
	else
		local f = Instance.new("Folder")
		f.Name = "SpawnedNPCs"
		f.Parent = workspace
		npcFolder = f
	end

	RoundService.onChange(function(new, old)
		if new == "DAY_RUNNING" and (old == "LOBBY" or old == "DAY_END") then
			for model in activeNPCs do
				local entry = activeNPCs[model]
				if entry then NPC.destroy(entry.npcState) end
				model:Destroy()
			end
			table.clear(activeNPCs)
			startSpawning()

		elseif new == "DAY_RUNNING" and old == "EVENT_PAUSED" then
			startSpawning()

		elseif new == "DAY_CLEARING" then
			stopSpawning()
			if next(activeNPCs) == nil then
				RoundService.allNPCsCleared()
			end

		elseif new == "GAME_OVER" or new == "GAME_WIN" or new == "EVENT_PAUSED" then
			stopSpawning()
		end
	end)
end

function NPCSpawnerService.Start() end

return NPCSpawnerService
