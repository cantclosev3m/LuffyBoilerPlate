--!strict
-- Wraps an AnimationController, caching tracks so LoadAnimation is only called once per name.
-- Deliberately NOT named AnimController — the Bootstrapper auto-boots anything ending in "Controller".
local Anim = {}
Anim.__index = Anim

export type Anim = typeof(setmetatable({} :: {
	_animator: Animator,
	_cache: { [string]: AnimationTrack },
}, Anim))

function Anim.new(controller: AnimationController): Anim
	assert(controller:IsA("AnimationController"), "Expected AnimationController")
	local animator = controller:FindFirstChildOfClass("Animator")
	assert(animator, "[Anim] Animator not found inside AnimationController")
	return setmetatable({
		_animator = animator :: Animator,
		_cache = {},
	}, Anim) :: Anim
end

-- Load every Animation object inside a folder (e.g. gun.Animations).
function Anim.LoadFolder(self: Anim, folder: Instance)
	for _, obj in folder:GetChildren() do
		if obj:IsA("Animation") then
			self._cache[obj.Name] = self._animator:LoadAnimation(obj :: Animation)
		end
	end
end

function Anim.SetPriority(self: Anim, name: string, priority: Enum.AnimationPriority)
	local track = self._cache[name]
	if track then
		track.Priority = priority
	end
end

function Anim.Play(self: Anim, name: string, fadeTime: number?, weight: number?, speed: number?): AnimationTrack?
	local track = self._cache[name]
	if not track then
		warn("[Anim] Not loaded:", name)
		return nil
	end
	track:Play(fadeTime or 0.1, weight or 1, speed or 1)
	return track
end

function Anim.Stop(self: Anim, name: string, fadeTime: number?)
	local track = self._cache[name]
	if track and track.IsPlaying then
		track:Stop(fadeTime or 0.1)
	end
end

function Anim.StopAll(self: Anim, fadeTime: number?)
	for _, track in self._cache do
		if track.IsPlaying then
			track:Stop(fadeTime or 0.1)
		end
	end
end

function Anim.IsPlaying(self: Anim, name: string): boolean
	local track = self._cache[name]
	if not track then return false end
	return track.IsPlaying
end

function Anim.GetLength(self: Anim, name: string): number
	local track = self._cache[name]
	return if track then track.Length else 0
end

return Anim
