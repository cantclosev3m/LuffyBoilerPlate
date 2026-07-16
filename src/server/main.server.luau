--!strict

local ServerStorage = game:GetService("ServerStorage")
local Shared = game.ReplicatedStorage.Shared
local RunContext = require(Shared.RunContext)

type Service = {
	Init: (Service) -> ()?,
	Start: (Service) -> ()?,
}

local Services = {} :: {
	[string]: Service,
}

-- Services are keyed by name, so two modules sharing one name means the second silently
-- replaces the first and only one of them ever reaches Start (both still get Init'd, which
-- is worse — half-applied duplicate setup). That is easy to cause by accident: dev.project
-- .json mounts the lobby and game server trees side by side, so a name only has to be unique
-- across BOTH places, not within one. Warn rather than error — a duplicate is recoverable,
-- and erroring here would take the whole server down at boot.
local servicePaths: { [string]: string } = {}

for _, desc in ServerStorage:GetDescendants() do
	if desc:IsA("ModuleScript") then
		local name = desc.Name

		if not name:match("Service$") then
			continue
		end

		if servicePaths[name] then
			warn(
				`[Bootstrap] Duplicate service name "{name}":\n`
					.. `    {servicePaths[name]}\n`
					.. `    {desc:GetFullName()}\n`
					.. `  Both will Init, but only one will Start. Rename one, or move the shared copy to ServerShared.`
			)
		end
		servicePaths[name] = desc:GetFullName()

		local success, service = xpcall(require, function(err)
			error(`!! FATAL ERROR REQUIRING SERVICE {desc:GetFullName()}\n{err}\n{debug.traceback()}`)
		end, desc)

		if success then
			local init = service.Init
			local didInit = true

			if type(init) == "function" then
				didInit = xpcall(init, function(err)
					error(`!! FATAL ERROR INITIALIZING SERVICE {desc:GetFullName()}\n{err}\n{debug.traceback()}`)
				end, service)
			end

			if didInit then
				Services[name] = service
			end
		end
	end
end

for _, service in pairs(Services) do
	local start = service.Start

	if type(start) == "function" then
		task.spawn(start, service)
	end
end

if RunContext.IsStudio then
	print("Server started!")
end

for _, child in Shared:GetChildren() do
	if child:IsA("ModuleScript") then
		task.spawn(xpcall, require, function(err)
			error(`!! FATAL ERROR LOADING SHARED MODULE {child:GetFullName()}\n{err}\n{debug.traceback()}`)
		end, child)
	end
end
