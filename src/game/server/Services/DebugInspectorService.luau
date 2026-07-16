--!strict
-- Manages per-player inspector sessions. Each session corresponds to one open
-- inspector window on the client and streams field updates for a single entity.
-- Multiple sessions per player are supported (one per open window).
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Trove = require(ReplicatedStorage.Packages.Trove)
local DebugNetwork = require(ReplicatedStorage.Shared.Debug.DebugNetwork)
local EntityRegistry = require(ReplicatedStorage.Shared.Debug.EntityRegistry)

type Session = { trove: any, entity: any, entityName: string, windowId: string }

-- { [entity]: { provider }[] }
local providerRegistry: { [any]: { any } } = {}

-- { [Player]: { [windowId]: Session } }
local sessions: { [Player]: { [string]: Session } } = {}

local INSPECT_TAG = "Inspectable"

local nextId = 0
local function newWindowId(): string
	nextId += 1
	return tostring(nextId)
end

local DebugInspectorService = {}

function DebugInspectorService.Init()
	DebugNetwork.ToServer.OnServerEvent:Connect(function(player: Player, msg: { type: string, [string]: any })
		if msg.type == "Close" then
			if msg.windowId then
				DebugInspectorService.endSession(player, msg.windowId :: string)
			else
				DebugInspectorService.endAllSessions(player)
			end
		elseif msg.type == "OpenEntity" or msg.type == "ClickedEntity" then
			local entity, name = EntityRegistry.find(msg.entityName :: string)
			if entity and name then
				DebugInspectorService.openForPlayer(player, entity, name)
			else
				DebugNetwork.ToClient:FireClient(player, {
					type = "Error",
					message = 'Entity "' .. tostring(msg.entityName) .. '" not found',
				})
			end
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		DebugInspectorService.endAllSessions(player)
	end)
end

function DebugInspectorService.Start() end

function DebugInspectorService.attachProvider(entity: any, provider: any)
	if not providerRegistry[entity] then
		providerRegistry[entity] = {}
		-- Tag so the client can identify inspectable entities via CollectionService
		if typeof(entity) == "Instance" then
			CollectionService:AddTag(entity :: Instance, INSPECT_TAG)
		end
	end
	table.insert(providerRegistry[entity], provider)
end

-- Called when an entity is destroyed. Closes all open sessions for it and
-- removes its providers so no stale references remain.
function DebugInspectorService.detachAll(entity: any)
	if typeof(entity) == "Instance" then
		CollectionService:RemoveTag(entity :: Instance, INSPECT_TAG)
	end
	for player, playerSessions in sessions do
		local toClose: { string } = {}
		for windowId, session in playerSessions do
			if session.entity == entity then
				table.insert(toClose, windowId)
			end
		end
		for _, windowId in toClose do
			DebugInspectorService.endSession(player, windowId)
		end
	end
	providerRegistry[entity] = nil
end

-- Opens a new inspector window for the player for the given entity.
-- Does NOT close existing windows — every call opens an additional window.
function DebugInspectorService.openForPlayer(player: Player, entity: any, entityName: string)
	local providers = providerRegistry[entity]
	if not providers or #providers == 0 then
		DebugNetwork.ToClient:FireClient(player, {
			type = "Error",
			message = "No debug providers registered for '" .. entityName .. "'",
		})
		return
	end

	local windowId = newWindowId()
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
		DebugNetwork.ToClient:FireClient(player, {
			type = "Update",
			windowId = windowId,
			fields = gatherFields(),
		})
	end

	local trove = Trove.new()

	for _, provider in ipairs(providers) do
		trove:Connect(provider.Changed, sendUpdate)
	end

	-- Run once to populate hasContinuous before the conditional below
	gatherFields()

	if hasContinuous then
		local thread = task.spawn(function()
			while true do
				task.wait(0.3)
				sendUpdate()
			end
		end)
		trove:Add(function() task.cancel(thread) end)
	end

	if not sessions[player] then
		sessions[player] = {}
	end
	sessions[player][windowId] = {
		trove = trove,
		entity = entity,
		entityName = entityName,
		windowId = windowId,
	}

	-- Open fires first so the client creates the window, then the initial data follows
	DebugNetwork.ToClient:FireClient(player, { type = "Open", windowId = windowId, entityName = entityName })
	sendUpdate()
end

function DebugInspectorService.endSession(player: Player, windowId: string)
	local playerSessions = sessions[player]
	if not playerSessions then return end
	local session = playerSessions[windowId]
	if not session then return end
	session.trove:Clean()
	playerSessions[windowId] = nil
	DebugNetwork.ToClient:FireClient(player, { type = "Close", windowId = windowId })
end

function DebugInspectorService.endAllSessions(player: Player)
	local playerSessions = sessions[player]
	if not playerSessions then return end
	local ids: { string } = {}
	for windowId in playerSessions do
		table.insert(ids, windowId)
	end
	for _, windowId in ids do
		DebugInspectorService.endSession(player, windowId)
	end
	sessions[player] = nil
end

return DebugInspectorService
