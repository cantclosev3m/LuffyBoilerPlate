--!strict
-- ButtonStationService — the physical accept/reject console that gates a queue.
--
-- Discovery is CollectionService-driven, so adding a second station is a Studio job with no
-- code change: duplicate the model, tag it, point its QueueId at another queue.
--
--   Tag:        "ButtonStation" on the Model
--   Attribute:  QueueId (string, optional) — which queue it gates. Defaults to "main".
--   Structure:  Buttons/Accept  (BasePart) — green: let the NPC at the front through
--               Buttons/Reject  (BasePart) — red: mark that NPC instead
--
-- Each button may carry a ClickDetector, a ProximityPrompt, or both — whichever are present
-- get wired. An Attachment inside a button defines how far it travels when pressed; without
-- one the button still works, it just doesn't move.
--
-- Reject currently only highlights the NPC. It deliberately does not score, jail, or remove
-- anything yet — the highlight is a placeholder for whatever the jail path becomes, and the
-- NPC stays at the front until someone presses Accept.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local TweenService = game:GetService("TweenService")

local Packages = ReplicatedStorage.Packages
local Trove = require(Packages.Trove)

local Queue = require(ReplicatedStorage.Shared.NPC.Queue)
local SoundManager = require(ReplicatedStorage.Shared.SoundManager)
local StatusHighlight = require(ReplicatedStorage.Shared.StatusHighlight)

local NPCSpawnerService = require(ServerStorage.Server.Services.NPCSpawnerService)
local RoundService = require(ServerStorage.Server.Services.RoundService)
local ScoringService = require(ServerStorage.Server.Services.ScoringService)

local STATION_TAG = "ButtonStation"
local QUEUE_ATTRIBUTE = "QueueId"
local DEFAULT_QUEUE_ID = "main"

local ACCEPT_NAME = "Accept"
local REJECT_NAME = "Reject"

-- Addressed by path, not the bare name: there is also a UI/Click, and bare names collide in
-- SoundManager's flat cache. See the duplicate-name warning there.
local CLICK_SOUND = "World/Click"

-- Marks the NPC the reject button was pressed on. The highlight instance IS the state — no
-- parallel table to keep in sync, and it dies with the NPC. Shared with the metal detector via
-- StatusHighlight, so the two can't stack competing outlines on one NPC.
local REJECT_COLOR = Color3.fromRGB(255, 45, 45)

-- Down fast so the press feels like contact; back up slower with a little overshoot so it
-- reads as sprung rather than as a part teleporting home.
local PRESS_DOWN = TweenInfo.new(0.06, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local PRESS_UP = TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out)

local stationTroves: { [Instance]: typeof(Trove.new()) } = {}

-- Rest pose is captured once at wire-up rather than read at press time, so a press landing
-- mid-animation still returns the button to its true home instead of wherever it currently is.
local activeTweens: { [BasePart]: Tween } = {}

-- ── Presentation ─────────────────────────────────────────────────────────────

local function animatePress(button: BasePart, restCFrame: CFrame, offset: Vector3?)
	if not offset then
		return
	end

	-- Cancel rather than debounce: mashing the button should keep feeling responsive, and a
	-- second press restarts the travel instead of being swallowed. Cancelling also stops the
	-- old tween fighting the new one over the same property.
	local previous = activeTweens[button]
	if previous then
		previous:Cancel()
	end

	local down = TweenService:Create(button, PRESS_DOWN, { CFrame = restCFrame * CFrame.new(offset) })
	activeTweens[button] = down
	down:Play()

	down.Completed:Connect(function(state)
		-- A cancelled down means a newer press already owns this button; leaving it alone
		-- prevents the stale thread from yanking the button back up mid-press.
		if state ~= Enum.PlaybackState.Completed then
			return
		end
		local up = TweenService:Create(button, PRESS_UP, { CFrame = restCFrame })
		activeTweens[button] = up
		up:Play()
	end)
end

local function playClick(button: BasePart)
	-- Parented to the button so it plays positionally at the station rather than globally.
	SoundManager.PlaySound(CLICK_SOUND, { parent = button })
end

local function setRejected(model: Model, rejected: boolean)
	if rejected then
		StatusHighlight.set(model, REJECT_COLOR)
	else
		StatusHighlight.clear(model)
	end
end

-- ── Behaviour ────────────────────────────────────────────────────────────────

local function isRoundActive(): boolean
	local state = RoundService.getState()
	return state == "DAY_RUNNING" or state == "DAY_CLEARING"
end

local function onAccept(player: Player, queueId: string)
	-- Slot 1 is assigned logically the instant the previous NPC leaves, while its successor
	-- is still walking up. Requiring physical arrival is what stops button-mashing from
	-- farming score off an NPC that hasn't reached the front yet: isFrontReady flips false
	-- the moment releaseGate consumes it, so repeat presses do nothing until the next NPC
	-- finishes its walk.
	if not Queue.isFrontReady(queueId) then
		return
	end

	local model, entry = NPCSpawnerService.getAtFrontOf(queueId)
	if not (model and entry) then
		return
	end

	ScoringService.onGateResult(player, entry.infected)
	-- Clear before releasing: once the gate opens this NPC walks off and stops being the
	-- front of the queue, so there'd be no handle on it to un-highlight afterwards.
	setRejected(model, false)
	Queue.releaseGate(queueId)
end

local function onReject(_player: Player, queueId: string)
	-- Same arrival rule as Accept: an NPC can only be marked once it has actually
	-- finished walking to the front.
	if not Queue.isFrontReady(queueId) then
		return
	end

	local model = NPCSpawnerService.getAtFrontOf(queueId)
	if model then
		setRejected(model, true)
	end
end

-- ── Wiring ───────────────────────────────────────────────────────────────────

local function wireButton(
	trove: typeof(Trove.new()),
	button: BasePart,
	queueId: string,
	handler: (player: Player, queueId: string) -> ()
)
	local restCFrame = button.CFrame
	local attachment = button:FindFirstChildOfClass("Attachment")
	local offset: Vector3? = if attachment then attachment.Position else nil

	if not attachment then
		warn(`[ButtonStationService] "{button:GetFullName()}" has no Attachment — it will not animate on press`)
	end

	local function press(player: Player)
		-- Feedback fires regardless of round state: a dead button feels broken, whereas a
		-- button that clicks and does nothing reads as "not right now".
		animatePress(button, restCFrame, offset)
		playClick(button)

		if not isRoundActive() then
			return
		end
		handler(player, queueId)
	end

	local clickDetector = button:FindFirstChildOfClass("ClickDetector")
	if clickDetector then
		trove:Connect(clickDetector.MouseClick, press)
	end

	local prompt = button:FindFirstChildOfClass("ProximityPrompt")
	if prompt then
		trove:Connect(prompt.Triggered, press)
	end

	if not clickDetector and not prompt then
		warn(`[ButtonStationService] "{button:GetFullName()}" has no ClickDetector or ProximityPrompt — it cannot be pressed`)
	end
end

local function addStation(station: Instance)
	if stationTroves[station] then
		return
	end

	local buttons = station:FindFirstChild("Buttons")
	if not buttons then
		warn(`[ButtonStationService] "{station:GetFullName()}" is tagged {STATION_TAG} but has no Buttons folder — skipping`)
		return
	end

	local accept = buttons:FindFirstChild(ACCEPT_NAME)
	local reject = buttons:FindFirstChild(REJECT_NAME)

	if not (accept and accept:IsA("BasePart")) or not (reject and reject:IsA("BasePart")) then
		warn(
			`[ButtonStationService] "{station:GetFullName()}" needs Buttons.{ACCEPT_NAME} and Buttons.{REJECT_NAME} `
				.. `as BaseParts — skipping`
		)
		return
	end

	local queueId = station:GetAttribute(QUEUE_ATTRIBUTE)
	if type(queueId) ~= "string" then
		queueId = DEFAULT_QUEUE_ID
	end

	local trove = Trove.new()
	stationTroves[station] = trove

	wireButton(trove, accept :: BasePart, queueId :: string, onAccept)
	wireButton(trove, reject :: BasePart, queueId :: string, onReject)
end

local function removeStation(station: Instance)
	local trove = stationTroves[station]
	if not trove then
		return
	end
	trove:Destroy()
	stationTroves[station] = nil
end

-- ── Init / Start ─────────────────────────────────────────────────────────────

local ButtonStationService = {}

function ButtonStationService.Init()
	for _, station in CollectionService:GetTagged(STATION_TAG) do
		addStation(station)
	end

	CollectionService:GetInstanceAddedSignal(STATION_TAG):Connect(addStation)
	CollectionService:GetInstanceRemovedSignal(STATION_TAG):Connect(removeStation)
end

function ButtonStationService.Start() end

return ButtonStationService
