--!strict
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

local spawnPoint: BasePart = nil :: any
local finishPart: BasePart = nil :: any
local npcPrefab: Model     = nil :: any
local npcFolder: Folder    = nil :: any

local activeNPCs: { [Model]: NPCEntry } = {}
local spawnCount = 0
local spawnThread: thread? = nil
local scheduledThreads: { thread } = {}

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
	local model = npcPrefab:Clone() :: Model
	model.Name = npcName
	model:PivotTo(CFrame.new(spawnPoint.Position + Vector3.new(0, 3, 0)))

	local animateScript = model:FindFirstChild("Animate", true)
	if animateScript and animateScript:IsA("Script") then
		animateScript.Enabled = false
	end

	model.Parent = npcFolder

	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			(part :: BasePart):SetNetworkOwner(nil)
		end
	end

	task.wait()

	if animateScript and animateScript:IsA("Script") then
		animateScript.Enabled = true
	end

	local npcState = NPC.create(model)
	npcState.humanoid.WalkSpeed = typeConfig.walkSpeed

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

function NPCSpawnerService.getAtGateFront(): (Model?, NPCEntry?)
	for model, entry in activeNPCs do
		if Queue.isAtFront(QUEUE_ID, model) then
			return model, entry
		end
	end
	return nil, nil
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

	local assets = ReplicatedStorage:WaitForChild("Resources"):WaitForChild("Assets")
	npcPrefab = assets:WaitForChild("NPC") :: Model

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
