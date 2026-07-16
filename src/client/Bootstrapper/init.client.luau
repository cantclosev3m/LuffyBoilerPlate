--!strict

if shared.__BootstrapLock then
	return
end
shared.__BootstrapLock = true

while not game:IsLoaded() do
	game.Loaded:Wait()
end

print("Client loaded!")

local ReplicatedFirst = game:GetService("ReplicatedFirst")
local HttpService = game:GetService("HttpService")

local Shared = game.ReplicatedStorage.Shared
local RunContext = require(Shared.RunContext)

local DEV_HOOK = false
local DEBUG_DEV = false

if RunContext.IsStudio or DEBUG_DEV then
	if DEV_HOOK then
		local devHook = {}
		devHook.isDisabled = false
		devHook.supportsFiber = true

		local lastCommits = {}
		local LIVE_LOG = false

		devHook.inject = function(myInternals: any)
			print(myInternals)
			return 0xDEADBEEF
		end

		devHook.onCommitFiberRoot = function(id, root, priorityLevel, didError)
			table.insert(lastCommits, 1, {
				Time = os.clock(),
				Data = root.current.updateQueue,
			})

			while #lastCommits > 10 do
				table.remove(lastCommits)
			end

			if LIVE_LOG then
				print("commit", HttpService:JSONEncode(root.current.updateQueue))
			end
		end

		_G.__REACT_DEVTOOLS_GLOBAL_HOOK__ = devHook
	end

	_G.__DEV__ = true
	_G.__EXPERIMENTAL__ = false
	_G.__PROFILE__ = false

	-- Level 1: Roots + Commit time
	-- Level 10: Individual Fiber "units of work"
	_G.__REACT_MICROPROFILER_LEVEL = 1
end

local controller = script.Controller
local module = script.Module

local startEvent = Instance.new("BindableEvent")
startEvent.Parent = ReplicatedFirst
startEvent.Name = "StartEvent"

-- Unlike services, duplicate controllers aren't deduped — every match gets its own injected
-- boot script, so a name used twice means that controller is required, Init'd and Start'd
-- twice over. Easy to cause by accident: dev.project.json mounts the lobby and game client
-- trees side by side, so a name only has to be unique across BOTH places, not within one.
-- Shared controllers belong in src/client-shared/Controllers, which every place mounts once.
local controllerPaths: { [string]: string } = {}

for _, desc in ReplicatedFirst:GetDescendants() do
	if desc:IsA("ModuleScript") then
		local name = desc.Name

		if not name:match("Controller$") then
			continue
		end

		if controllerPaths[name] then
			warn(
				`[Bootstrap] Duplicate controller name "{name}":\n`
					.. `    {controllerPaths[name]}\n`
					.. `    {desc:GetFullName()}\n`
					.. `  Both will run Init and Start. Rename one, or move the shared copy to client-shared/Controllers.`
			)
		end
		controllerPaths[name] = desc:GetFullName()

		local boot: Script = controller:Clone()
		boot.Disabled = false
		boot.Parent = desc
	end
end

task.delay(0.1, function()
	startEvent:Fire()
	startEvent:AddTag("Started")

	if RunContext.IsStudio then
		print("Client started!")
	end

	for _, child in Shared:GetChildren() do
		if child:IsA("ModuleScript") then
			local boot = module:Clone()
			boot.Parent = child :: any
			boot.Disabled = false
		end
	end
end)

controller:Destroy()
module:Destroy()
