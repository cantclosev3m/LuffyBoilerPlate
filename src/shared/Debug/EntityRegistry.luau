--!strict
-- Central lookup for anything that can be inspected.
-- Systems register entities with a string ID on spawn and unregister on despawn.
-- The inspector uses this to find targets for /inspect <name>.
local Players = game:GetService("Players")

type Entry = { id: string, instance: any }

local registry: { [string]: any } = {}

local EntityRegistry = {}

function EntityRegistry.register(id: string, instance: any)
	registry[id] = instance
end

function EntityRegistry.unregister(id: string)
	registry[id] = nil
end

-- Returns (instance, resolvedName) or (nil, nil) if not found.
function EntityRegistry.find(query: string): (any?, string?)
	if registry[query] then
		return registry[query], query
	end

	local player = Players:FindFirstChild(query)
	if player then
		return player, player.Name
	end

	local found = workspace:FindFirstChild(query, true)
	if found then
		return found, found.Name
	end

	return nil, nil
end

function EntityRegistry.getAll(): { Entry }
	local result: { Entry } = {}
	for id, instance in pairs(registry) do
		table.insert(result, { id = id, instance = instance })
	end
	for _, player in ipairs(Players:GetPlayers()) do
		table.insert(result, { id = player.Name, instance = player })
	end
	return result
end

return EntityRegistry
