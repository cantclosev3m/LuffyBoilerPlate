--!strict
-- Thin adapter from the Juice system's named sound hooks onto the shared SoundManager,
-- which caches Sound instances found under ReplicatedStorage.Resources.Sounds (nested
-- anywhere, e.g. Resources/Sounds/UI/Hover and .../UI/Click already exist there) plus
-- anything registered by raw asset id.
--
-- Built-in sounds are addressed by path ("UI/Click"), not bare name. SoundManager's cache is
-- flat while the folders are not, so a bare "Click" resolves to whichever of UI/Click and
-- World/Click the scan reaches last — which was World/Click, meaning every button press fired
-- the world click at volume 3 instead of the UI click at 0.5. Names registered by callers via
-- Sounds.Register have no folder and stay bare.
local Shared = game:GetService("ReplicatedStorage").Shared
local SoundManager = require(Shared.SoundManager)

local Sounds = {}

-- Paths, so these can never be hijacked by a same-named sound in another folder.
Sounds.Click = "UI/Click"
Sounds.Hover = "UI/Hover"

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
