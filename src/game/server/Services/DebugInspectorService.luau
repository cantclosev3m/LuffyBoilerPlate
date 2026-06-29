--!strict
-- Manages inspector sessions per player.
-- Systems attach DebugProviders to entities via AttachProvider().
-- When a session is active, providers push updates to the client via DebugNetwork.
-- Zero overhead when no session is open for a given entity.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Trove = require(ReplicatedStorage.Packages.Trove)
local DebugNetwork = require(ReplicatedStorage.Shared.Debug.DebugNetwork)
local EntityRegistry = require(ReplicatedStorage.Shared.Debug.EntityRegistry)

type Session = { trove: any, entity: any, entityName: string }

-- { [entity]: { DebugProvider }[] }
local providerRegistry: { [any]: { any } } = {}

-- { [Player]: Session }
local sessions: { [Player]: Session } = {}

local DebugInspectorService = {}

function DebugInspectorService.Init()
	DebugNetwork.ToServer.OnServerEvent:Connect(function(player: Player, msg: { type: string, [string]: any })
		if msg.type == "Close" then
			DebugInspectorService.endSession(player)
		elseif msg.type == "ClickedEntity" then
			local entity, name = EntityRegistry.find(msg.entityName)
			if entity and name then
				DebugInspectorService.openForPlayer(player, entity, name)
			end
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		DebugInspectorService.endSession(player)
	end)
end

function DebugInspectorService.Start() end

-- Called by systems when they initialise an entity (e.g. NPCService when spawning an NPC).
function DebugInspectorService.attachProvider(entity: any, provider: any)
	if not providerRegistry[entity] then
		providerRegistry[entity] = {}
	end
	table.insert(providerRegistry[entity], provider)
end

-- Called when the entity is destroyed, to prevent stale provider references.
function DebugInspectorService.detachAll(entity: any)
	providerRegistry[entity] = nil
end

-- Opens the inspector for a player and sends an initial snapshot.
function DebugInspectorService.openForPlayer(player: Player, entity: any, entityName: string)
	DebugInspectorService.startSession(player, entity, entityName)
	DebugNetwork.ToClient:FireClient(player, { type = "Open", entityName = entityName })
end

function DebugInspectorService.startSession(player: Player, entity: any, entityName: string)
	DebugInspectorService.endSession(player)

	local providers = providerRegistry[entity]
	if not providers or #providers == 0 then
		DebugNetwork.ToClient:FireClient(player, {
			type = "Error",
			message = "No debug providers registered for '" .. entityName .. "'",
		})
		return
	end

	local hasContinuous = false

	local function gatherFields()
		local allFields = {}
		for _, provider in ipairs(providers) do
			for _, field in ipairs(provider.GetDebugFields()) do
				table.insert(allFields, field)
				if field.UpdateMode == "continuous" then
					hasContinuous = true
				end
			end
		end
		return allFields
	end

	local function sendUpdate()
		DebugNetwork.ToClient:FireClient(player, { type = "Update", fields = gatherFields() })
	end

	local trove = Trove.new()

	-- Event-driven: fire whenever any provider's data changes.
	for _, provider in ipairs(providers) do
		trove:Connect(provider.Changed, sendUpdate)
	end

	-- Check for continuous fields in the initial snapshot.
	gatherFields()

	-- Rate-limited heartbeat only for entities that have continuous fields (position, distance, etc.).
	if hasContinuous then
		local thread = task.spawn(function()
			while true do
				task.wait(0.3)
				sendUpdate()
			end
		end)
		trove:Add(function() task.cancel(thread) end)
	end

	sessions[player] = { trove = trove, entity = entity, entityName = entityName }

	-- Send initial snapshot immediately.
	sendUpdate()
end

function DebugInspectorService.endSession(player: Player)
	local session = sessions[player]
	if session then
		session.trove:Clean()
		sessions[player] = nil
	end
end

return DebugInspectorService
