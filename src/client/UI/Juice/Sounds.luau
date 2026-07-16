--!strict
-- Thin adapter from the Juice system's named sound hooks onto the shared SoundManager,
-- which caches Sound instances found under ReplicatedStorage.Resources.Sounds (nested
-- anywhere, e.g. Resources/Sounds/UI/Hover and .../UI/Click already exist there) plus
-- anything registered by raw asset id.
local Shared = game:GetService("ReplicatedStorage").Shared
local SoundManager = require(Shared.SoundManager)

local Sounds = {}

local DEFAULT_PITCH_RANGE = NumberRange.new(0.97, 1.03)

function Sounds.Register(name: string, soundId: string)
	SoundManager.AddSound(soundId, name)
end

function Sounds.Play(name: string, pitchRange: NumberRange?)
	local range = pitchRange or DEFAULT_PITCH_RANGE
	local pitch = range.Min + math.random() * (range.Max - range.Min)

	SoundManager.PlaySound(name, { playbackSpeed = pitch })
end

return Sounds
