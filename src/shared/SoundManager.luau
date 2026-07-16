--!strict
-- Generic named-sound cache/player. Scans ReplicatedStorage.Resources.Sounds once (any
-- nesting - UI/, Music/, World/ etc. all exist there already) and caches a clone of every
-- Sound instance found, keyed by its Name, then preloads them via ContentProvider.
-- AddSound also accepts a raw asset id for sounds that don't have a placed instance yet.
--
-- Lives in Shared (not UI) since it plays World/Music sounds too, not just UI juice - and
-- Shared is mapped into every project file, unlike src/client/Modules.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ContentProvider = game:GetService("ContentProvider")
local SoundService = game:GetService("SoundService")

local RandomGenerator = Random.new()

local SoundsFolder = ReplicatedStorage:WaitForChild("Resources"):WaitForChild("Sounds")

local SoundManager = {}

local sounds: { [string]: Sound } = {}
local lastPlayedAt: { [string]: number } = {}

export type PlayOptions = {
	parent: Instance?,
	returnSound: boolean?,
	dontAutoPlay: boolean?,
	playbackSpeed: number?,
	useStoredSoundDirectly: boolean?,
	cooldown: number?,
}

local function createSound(soundId: string | number): Sound
	local sound = Instance.new("Sound")
	sound.SoundId = `rbxassetid://{soundId}`
	return sound
end

function SoundManager.AddSound(soundOrId: Sound | string | number, name: string)
	local existing = sounds[name]
	if existing then
		existing:Destroy()
	end

	local sound: Sound
	if typeof(soundOrId) == "Instance" and soundOrId:IsA("Sound") then
		sound = soundOrId:Clone()
	elseif typeof(soundOrId) == "string" or typeof(soundOrId) == "number" then
		sound = createSound(soundOrId)
	else
		return
	end

	sound.Name = name
	sounds[name] = sound
end

function SoundManager.FindSound(name: string): Sound?
	return sounds[name]
end

local function playInstance(source: Sound, opts: PlayOptions): Sound?
	if opts.parent and not opts.useStoredSoundDirectly then
		local clone = source:Clone()
		clone.Parent = opts.parent

		if opts.playbackSpeed then
			clone.PlaybackSpeed = opts.playbackSpeed
		end

		if not opts.dontAutoPlay then
			clone:Play()
		end

		if opts.returnSound then
			return clone
		end

		task.delay(clone.TimeLength * clone.PlaybackSpeed + 5, function()
			clone:Destroy()
		end)

		return clone
	end

	if opts.playbackSpeed then
		source.PlaybackSpeed = opts.playbackSpeed
	end

	SoundService:PlayLocalSound(source)
	return nil
end

function SoundManager.PlaySound(name: string, options: PlayOptions?): Sound?
	local cached = sounds[name]
	if not cached then
		return nil
	end

	local opts = options or {}

	if opts.cooldown then
		local lastPlayed = lastPlayedAt[name]
		if lastPlayed and time() - lastPlayed < opts.cooldown then
			return nil
		end
		lastPlayedAt[name] = time()
	end

	return playInstance(cached, opts)
end

function SoundManager.PlayRandomFromFolder(folder: Folder, options: PlayOptions?): Sound?
	local children = folder:GetChildren()
	if #children == 0 then
		return nil
	end

	local chosen = children[RandomGenerator:NextInteger(1, #children)]
	if not chosen:IsA("Sound") then
		return nil
	end

	return playInstance(chosen, options or {})
end

for _, descendant in SoundsFolder:GetDescendants() do
	if descendant:IsA("Sound") then
		SoundManager.AddSound(descendant, descendant.Name)
	end
end

task.spawn(function()
	ContentProvider:PreloadAsync(SoundsFolder:GetDescendants())
end)

return SoundManager
