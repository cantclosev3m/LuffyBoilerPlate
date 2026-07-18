--!strict
-- Reveals infection marks on an XRay clone.
--
-- The Default rig ships with an InfectionMarks folder of MeshParts welded across the body
-- (torso, arms, legs), all at Transparency 1. A clean NPC shows none of them; an infected one
-- shows a random handful, so the tool reads as "spotting infection" rather than a boolean.
--
-- Which marks show is derived from the NPC's InfectionSeed attribute rather than rolled
-- locally, so the same NPC shows the same marks on every client and every time the tool is
-- re-equipped. Rolling per-equip would reshuffle the marks each time you looked at the same
-- NPC, which reads as a rendering bug.
--
-- Nothing here knows how the seed is delivered beyond `getSeed` — see the note in
-- NPCSpawnerService.spawnNPC about tightening that later.
local InfectionMarks = {}

local FOLDER_NAME = "InfectionMarks"
local SEED_ATTRIBUTE = "InfectionSeed"

-- How many of the available marks an infected NPC shows. Enough to be unmistakable, few
-- enough that the count varies visibly between NPCs.
local MIN_MARKS = 4
local MAX_MARKS = 8

-- Clones render with their own materials and colours, so a mark is visible simply by being
-- opaque — nothing recolours it.
local VISIBLE_TRANSPARENCY = 0

-- Absent attribute = clean. Returns nil rather than false so callers can't accidentally treat
-- "clean" and "seed 0" differently.
function InfectionMarks.getSeed(source: Model): number?
	local seed = source:GetAttribute(SEED_ATTRIBUTE)
	return if type(seed) == "number" then seed else nil
end

function InfectionMarks.isInfected(source: Model): boolean
	return InfectionMarks.getSeed(source) ~= nil
end

-- Hides every mark, then reveals a seeded subset if the source is infected. Safe to call on
-- any clone: a rig with no InfectionMarks folder is a no-op.
function InfectionMarks.apply(source: Model, clone: Model)
	local folder = clone:FindFirstChild(FOLDER_NAME)
	if not folder then
		return
	end

	local marks: { BasePart } = {}
	for _, child in folder:GetChildren() do
		if child:IsA("BasePart") then
			-- Hide first rather than trusting the template: a rig authored with a mark left
			-- visible would otherwise leak infection onto every clean NPC.
			child.Transparency = 1
			table.insert(marks, child)
		end
	end

	if #marks == 0 then
		return
	end

	local seed = InfectionMarks.getSeed(source)
	if not seed then
		return
	end

	-- Sort by name before selecting. GetChildren order is not a documented guarantee, and if
	-- it varied between clients the same seed would pick different marks for the same NPC —
	-- exactly the inconsistency the seed exists to prevent.
	table.sort(marks, function(a, b)
		return a.Name < b.Name
	end)

	local rng = Random.new(seed)
	local count = math.min(rng:NextInteger(MIN_MARKS, MAX_MARKS), #marks)

	-- Partial Fisher-Yates: picks `count` distinct marks uniformly in count swaps, without
	-- shuffling the whole array or retrying on collisions.
	for i = 1, count do
		local j = rng:NextInteger(i, #marks)
		marks[i], marks[j] = marks[j], marks[i]
		marks[i].Transparency = VISIBLE_TRANSPARENCY
	end
end

return InfectionMarks
