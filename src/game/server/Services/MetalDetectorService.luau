--!strict
-- MetalDetectorService — scans NPCs that walk through a detector arch.
--
-- Discovery is CollectionService-driven, so a second detector is a Studio job: duplicate the
-- model and tag it. Nothing here is tied to one instance.
--
--   Tag:       "MetalDetector" on the Model
--   Structure: Detector      (BasePart) — the trigger volume
--                Alert       (Sound)    — plays when an infected NPC passes
--                Pass        (Sound)    — plays when a clean NPC passes
--              ResultScreen  (BasePart) — recoloured with the verdict
--                <SurfaceGui>/TextBox   — the readout (found by name, any depth)
--
-- Verdict is read from NPCSpawnerService, which owns infection state on the server. The client
-- is never told — the whole point of the checkpoint is that a player has to look.
--
-- The screen holds the last verdict rather than resetting: it reads as a readout of who just
-- came through, and there's no obvious moment to blank it that isn't arbitrary. It starts dark
-- because nothing has been scanned yet.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Packages = ReplicatedStorage.Packages
local Trove = require(Packages.Trove)

local StatusHighlight = require(ReplicatedStorage.Shared.StatusHighlight)
local NPCSpawnerService = require(ServerStorage.Server.Services.NPCSpawnerService)

local DETECTOR_TAG = "MetalDetector"

local DETECTOR_NAME = "Detector"
local SCREEN_NAME = "ResultScreen"
local TEXT_NAME = "TextBox"
local ALERT_SOUND = "Alert"
local PASS_SOUND = "Pass"

local CLEARED_COLOR = Color3.fromRGB(105, 167, 72)
local DETECTED_COLOR = Color3.fromRGB(218, 133, 65)
local IDLE_COLOR = Color3.fromRGB(0, 0, 0)

local CLEARED_TEXT = "CLEARED"
local DETECTED_TEXT = "DETECTED"
local IDLE_TEXT = "RESULT"

-- Touched fires continuously for every limb in contact, so a single NPC walking through would
-- otherwise re-scan dozens of times a second. Long enough to cover a full walk-through, short
-- enough that an NPC sent back through is scanned again.
local RESCAN_COOLDOWN = 4

local detectorTroves: { [Instance]: typeof(Trove.new()) } = {}

-- Weak keys: entries vanish when the NPC is collected, so a round's worth of despawned NPCs
-- can't accumulate here. Nothing else needs to know a scan happened, so there's no cleanup to
-- hook — letting the GC handle it is the whole mechanism.
local lastScan: { [Model]: number } = setmetatable({}, { __mode = "k" }) :: any

-- ── Presentation ─────────────────────────────────────────────────────────────

local function setScreen(screen: BasePart, text: TextBox?, color: Color3, label: string)
	screen.Color = color
	if text then
		text.Text = label
	end
end

-- ── Scanning ─────────────────────────────────────────────────────────────────

local function scan(model: Model, infected: boolean, screen: BasePart, text: TextBox?, detector: BasePart)
	if infected then
		setScreen(screen, text, DETECTED_COLOR, DETECTED_TEXT)
		StatusHighlight.set(model, DETECTED_COLOR)
	else
		setScreen(screen, text, CLEARED_COLOR, CLEARED_TEXT)
		StatusHighlight.set(model, CLEARED_COLOR)
	end

	local sound = detector:FindFirstChild(if infected then ALERT_SOUND else PASS_SOUND)
	if sound and sound:IsA("Sound") then
		sound:Play()
	end
end

local function onTouched(hit: BasePart, screen: BasePart, text: TextBox?, detector: BasePart)
	-- Touched hands us a limb, not the character. Nearest Model ancestor is the rig; anything
	-- that isn't a spawned NPC (a player, a dropped prop) has no entry and is ignored.
	local model = hit:FindFirstAncestorOfClass("Model")
	if not model then
		return
	end

	local entry = NPCSpawnerService.getEntry(model)
	if not entry then
		return
	end

	local now = os.clock()
	local previous = lastScan[model]
	if previous and now - previous < RESCAN_COOLDOWN then
		return
	end
	lastScan[model] = now

	scan(model, entry.infected, screen, text, detector)
end

-- ── Wiring ───────────────────────────────────────────────────────────────────

local function addDetector(station: Instance)
	if detectorTroves[station] then
		return
	end

	local detector = station:FindFirstChild(DETECTOR_NAME)
	local screen = station:FindFirstChild(SCREEN_NAME)

	if not (detector and detector:IsA("BasePart")) then
		warn(`[MetalDetectorService] "{station:GetFullName()}" has no {DETECTOR_NAME} BasePart — skipping`)
		return
	end

	if not (screen and screen:IsA("BasePart")) then
		warn(`[MetalDetectorService] "{station:GetFullName()}" has no {SCREEN_NAME} BasePart — skipping`)
		return
	end

	local text = screen:FindFirstChild(TEXT_NAME, true) :: TextBox?
	if text then
		-- It's a readout, not an input. Left editable, a player can click in and retype the
		-- verdict.
		text.TextEditable = false
	end

	if not detector.CanTouch then
		warn(`[MetalDetectorService] "{detector:GetFullName()}" has CanTouch off — it will never fire`)
	end

	setScreen(screen :: BasePart, text, IDLE_COLOR, IDLE_TEXT)

	local trove = Trove.new()
	detectorTroves[station] = trove

	trove:Connect((detector :: BasePart).Touched, function(hit: BasePart)
		onTouched(hit, screen :: BasePart, text, detector :: BasePart)
	end)
end

local function removeDetector(station: Instance)
	local trove = detectorTroves[station]
	if not trove then
		return
	end
	trove:Destroy()
	detectorTroves[station] = nil
end

-- ── Init / Start ─────────────────────────────────────────────────────────────

local MetalDetectorService = {}

function MetalDetectorService.Init()
	for _, station in CollectionService:GetTagged(DETECTOR_TAG) do
		addDetector(station)
	end

	CollectionService:GetInstanceAddedSignal(DETECTOR_TAG):Connect(addDetector)
	CollectionService:GetInstanceRemovedSignal(DETECTOR_TAG):Connect(removeDetector)
end

function MetalDetectorService.Start() end

return MetalDetectorService
