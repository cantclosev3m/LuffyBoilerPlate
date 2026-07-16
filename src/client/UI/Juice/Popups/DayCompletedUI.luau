--!strict
-- Custom popup module for the "DAY COMPLETED" tally screen (StarterGui.EdwardUis.
-- DayCompletedUI). Delegates Open/Close to the generic Popup class (same slide-in/out
-- spring every other popup uses) and adds Reveal(data), which DayEndController calls right
-- after opening to run the sequential stat-tally animation.
--
-- Owns zero networking - Reveal only ever receives an already-fetched plain results table
-- and renders it. CONTINUE is tagged UIPopupClose in Studio (just dismisses, same as the X),
-- and RETURN TO LOBBY is wired directly by DayEndController onto the raw Instance since it's
-- the one control that actually needs to fire a Remote - see Juice/init.luau's header
-- comment for why that split exists.
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local GenericPopup = require(script.Parent.Parent.Popup)
local Shared = game:GetService("ReplicatedStorage").Shared
local SoundManager = require(Shared.SoundManager)
local Spr = require(Shared.Spr)
local JuiceConfig = require(script.Parent.Parent.Config)

local REVEAL_START_DELAY = 0.5
local ROW_COUNT_TIME = 0.5
local ROW_SLIDE_TIME = 0.3
local ROW_STAGGER = 0.5
local BOX_SLIDE_TIME = 0.45
local BAR_TWEEN_TIME = 1.4
local IMPACT_PAUSE = 0.15
local SECTION_DELAY = 0.4
local STAMP_TWEEN_TIME = 0.45
local STAMP_START_SCALE = 2.8
local STAMP_ROTATION_KICK = 14
local CAMERA_PUNCH_FOV = 8
local CAMERA_PUNCH_SPRING = { damping = 0.3, frequency = 7 }

-- Same crawl-hard-into-the-final-value curve as HUDController's cash counter, reused here
-- for consistency across the UI.
local COUNT_EASE_POWER = 8

local FAIL_COLOR = Color3.fromRGB(252, 43, 44)

export type DayResults = {
	day: number,
	score: number,
	threshold: number,
	passed: boolean,
	checked: number,
	mistakes: number,
	infectedCaught: number,
	cashEarned: number,
	goalDescription: string,
	hasNextDay: boolean,
	nextDayHint: string?,
}

local ROWS = {
	{ container = "1", key = "checked" :: string, sound = function(_v: number) return "Neutral" end },
	{ container = "2", key = "mistakes" :: string, sound = function(v: number) return if v > 0 then "Bad" else "Neutral" end },
	{ container = "3", key = "infectedCaught" :: string, sound = function(v: number) return if v > 0 then "Good" else "Neutral" end },
	{ container = "4", key = "cashEarned" :: string, sound = function(v: number) return if v > 0 then "Good" else "Neutral" end },
}

local function tween(
	instance: Instance,
	duration: number,
	props: { [string]: any },
	easingStyle: Enum.EasingStyle?,
	easingDirection: Enum.EasingDirection?
)
	local info = TweenInfo.new(duration, easingStyle or Enum.EasingStyle.Quad, easingDirection or Enum.EasingDirection.Out)
	local t = TweenService:Create(instance, info, props)
	t:Play()
	return t
end

-- TweenService doesn't auto-cancel a previous tween on the same instance/property - without
-- this, a tween left running from an interrupted or overlapping Reveal (e.g. the popup
-- closing mid-animation, or a new day's results arriving quickly) keeps animating toward its
-- OLD target and fights every fresh reset. trackedTween registers into self._activeTweens so
-- the next Reveal can cancel it before touching anything.
local function trackedTween(
	self: any,
	instance: Instance,
	duration: number,
	props: { [string]: any },
	easingStyle: Enum.EasingStyle?,
	easingDirection: Enum.EasingDirection?
): Tween
	local t = tween(instance, duration, props, easingStyle, easingDirection)
	table.insert(self._activeTweens, t)
	return t
end

local function cancelActiveTweens(self: any)
	for _, t in self._activeTweens do
		t:Cancel()
	end
	table.clear(self._activeTweens)
end

local function easeOutPower(t: number): number
	return 1 - (1 - t) ^ COUNT_EASE_POWER
end

-- Quick FOV kick, through the same spr spring system Juice/Camera.luau uses for the popup's
-- own steady "pull back" boost, so this reads as one consistent feel rather than two
-- competing camera systems. Springs up fast, then settles back to whatever FOV the camera
-- was actually at when the punch fired (the popup's own boosted baseline), never overriding
-- Camera.SetActive's ownership long-term.
local function cameraPunch()
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end

	local baseline = camera.FieldOfView
	Spr.target(camera, CAMERA_PUNCH_SPRING.damping, CAMERA_PUNCH_SPRING.frequency, {
		FieldOfView = baseline + CAMERA_PUNCH_FOV,
	})
	task.delay(0.1, function()
		if camera.Parent then
			Spr.target(camera, JuiceConfig.Springs.Camera.damping, JuiceConfig.Springs.Camera.frequency, {
				FieldOfView = baseline,
			})
		end
	end)
end

local function countUp(label: TextLabel, target: number, duration: number)
	local startClock = os.clock()
	while true do
		local t = math.clamp((os.clock() - startClock) / duration, 0, 1)
		label.Text = tostring(math.floor(target * easeOutPower(t) + 0.5))
		if t >= 1 then
			break
		end
		RunService.Heartbeat:Wait()
	end
	label.Text = tostring(target)
end

-- Same as countUp but for the "score / threshold" progress label - only the numerator
-- counts up, threshold stays fixed. Blocks for `duration`, so calling this in place of a
-- plain task.wait(BAR_TWEEN_TIME) doubles as the bar-fill tween's wait AND keeps the number
-- in sync with it instead of jumping to its final value the instant the fill starts.
local function countUpProgress(label: TextLabel, target: number, threshold: number, duration: number)
	local startClock = os.clock()
	while true do
		local t = math.clamp((os.clock() - startClock) / duration, 0, 1)
		local shown = math.floor(target * easeOutPower(t) + 0.5)
		label.Text = `{shown} / {threshold}`
		if t >= 1 then
			break
		end
		RunService.Heartbeat:Wait()
	end
	label.Text = `{target} / {threshold}`
end

local DayCompletedPopup = {}
DayCompletedPopup.__index = DayCompletedPopup

export type Class = typeof(setmetatable(
	{} :: {
		Instance: GuiObject,
		IsOpen: boolean,
		_generic: GenericPopup.Class,
		_revealToken: number,
		_activeTweens: { Tween },
		_positionsCaptured: boolean,
		_details: Instance,
		_title: TextLabel,
		_rows: { { frame: Frame, value: TextLabel, restPosition: UDim2, startPosition: UDim2 } },
		_barFill: Frame,
		_barFullScale: number,
		_barPassColor: Color3,
		_checkIcon: GuiObject,
		_goalBox: GuiObject,
		_goalBoxRestPosition: UDim2,
		_goalBoxStartPosition: UDim2,
		_goalDesc: TextLabel,
		_goalProgress: TextLabel,
		_goalMetLabel: TextLabel,
		_goalMetPassColor: Color3,
		_passStamp: TextLabel,
		_passStampRestSize: UDim2,
		_passStampRestRotation: number,
		_failStamp: TextLabel,
		_failStampRestSize: UDim2,
		_failStampRestRotation: number,
		_warningHolder: GuiObject,
		_warningLabel: TextLabel,
	},
	DayCompletedPopup
))

function DayCompletedPopup.new(instance: GuiObject): Class
	local bg = instance:WaitForChild("BGDayCompleted")
	local details = bg:WaitForChild("DetailsHolder"):WaitForChild("Container")
	local goalBox = bg:WaitForChild("GoalMetBox")
	local warningHolder = bg:WaitForChild("WarningHolder") :: GuiObject

	-- Row Position/startPosition are placeholders here - real values get captured lazily on
	-- the first Reveal (see _captureRowPositions below), not here. This runs as part of
	-- UIJuiceController.Start(), right as the GUI is first cloned in - too early for
	-- Container's live UIListLayout to have actually computed each row's distinct position
	-- yet, which was silently capturing the same stale Position for every row.
	local rows = {}
	for _, row in ROWS do
		local container = details:WaitForChild(row.container) :: Frame
		table.insert(rows, {
			frame = container,
			value = container:WaitForChild("TextLabel6") :: TextLabel,
			restPosition = UDim2.new(),
			startPosition = UDim2.new(),
		})
	end

	local barFill = goalBox:WaitForChild("Out"):WaitForChild("Frame") :: Frame
	local goalMetLabel = goalBox:WaitForChild("TextLabel4") :: TextLabel
	local passStamp = bg:WaitForChild("PassStamp") :: TextLabel
	local failStamp = bg:WaitForChild("FailStamp") :: TextLabel

	local self = setmetatable({
		Instance = instance,
		IsOpen = false,
		_generic = GenericPopup.Class.new(instance),
		_revealToken = 0,
		_activeTweens = {},
		_positionsCaptured = false,
		_details = details,
		_title = bg:WaitForChild("title"):WaitForChild("TextLabel1") :: TextLabel,
		_rows = rows,
		_barFill = barFill,
		_barFullScale = barFill.Size.X.Scale,
		_barPassColor = barFill.BackgroundColor3,
		_checkIcon = goalBox:WaitForChild("CheckIcon") :: GuiObject,
		_goalBox = goalBox :: GuiObject,
		_goalBoxRestPosition = UDim2.new(),
		_goalBoxStartPosition = UDim2.new(),
		_goalDesc = goalBox:WaitForChild("TextLabel2") :: TextLabel,
		_goalProgress = goalBox:WaitForChild("TextLabel3") :: TextLabel,
		_goalMetLabel = goalMetLabel,
		_goalMetPassColor = goalMetLabel.TextColor3,
		_passStamp = passStamp,
		_passStampRestSize = passStamp.Size,
		_passStampRestRotation = passStamp.Rotation,
		_failStamp = failStamp,
		_failStampRestSize = failStamp.Size,
		_failStampRestRotation = failStamp.Rotation,
		_warningHolder = warningHolder,
		_warningLabel = warningHolder:WaitForChild("TextLabel2") :: TextLabel,
	}, DayCompletedPopup) :: Class

	return self
end

function DayCompletedPopup.Open(self: Class)
	self.IsOpen = true
	self._generic:Open()
end

function DayCompletedPopup.Close(self: Class)
	self.IsOpen = false
	self._generic:Close()
	self._revealToken += 1 -- cancels any in-flight Reveal
end

-- UIListLayout arranges children visually without necessarily writing distinct values back
-- to their own Position property (these rows were almost certainly duplicated from row 1 in
-- Studio, so their stored Position is likely identical - the layout only affects what
-- actually renders). AbsolutePosition/AbsoluteSize always reflect the true rendered result
-- regardless of what's stored, so derive each row's real relative Position from those
-- instead, accounting for AnchorPoint.
local function relativePositionOf(frame: Frame, parent: GuiObject): UDim2
	local anchorPixel = frame.AbsolutePosition + frame.AnchorPoint * frame.AbsoluteSize
	local localPixel = anchorPixel - parent.AbsolutePosition
	return UDim2.fromScale(localPixel.X / parent.AbsoluteSize.X, localPixel.Y / parent.AbsoluteSize.Y)
end

-- pos/size assumed to share AnchorPoint's frame of reference; recomputes Position so
-- re-anchoring to center doesn't visually shift the object.
local function centerAnchorPosition(pos: UDim2, size: UDim2, anchor: Vector2): UDim2
	return UDim2.new(
		pos.X.Scale + size.X.Scale * (0.5 - anchor.X), pos.X.Offset + size.X.Offset * (0.5 - anchor.X),
		pos.Y.Scale + size.Y.Scale * (0.5 - anchor.Y), pos.Y.Offset + size.Y.Offset * (0.5 - anchor.Y)
	)
end

-- Runs once, on the first Reveal (real gameplay time, GUI has been alive and laid out for
-- ages by then):
--  - captures each row's true rendered resting Position, then removes Container's
--    UIListLayout so Reveal's own Position writes below stop getting fought/overwritten
--    (UIListLayout has no Enabled property, so this destroys it outright - safe, since this
--    runs on the client's own PlayerGui copy of the popup, not the StarterGui template)
--  - captures GoalMetBox's resting Position (not layout-managed, so its own Position is
--    already trustworthy) for the same slide-in treatment as the rows
--  - re-anchors the PASS/FAIL stamps (authored AnchorPoint 0,0) to center, so scaling them
--    for the stamp-slam animation grows symmetrically instead of drifting from a corner
local function prepareOnFirstReveal(self: Class)
	if self._positionsCaptured then
		return
	end
	self._positionsCaptured = true

	local container = self._details :: GuiObject
	for _, row in self._rows do
		local restPosition = relativePositionOf(row.frame, container)
		row.restPosition = restPosition
		row.startPosition = UDim2.new(
			restPosition.X.Scale, restPosition.X.Offset,
			restPosition.Y.Scale - row.frame.Size.Y.Scale, restPosition.Y.Offset
		)
	end

	local listLayout = container:FindFirstChildWhichIsA("UIListLayout")
	if listLayout then
		listLayout:Destroy()
	end

	local goalRestPosition = self._goalBox.Position
	self._goalBoxRestPosition = goalRestPosition
	self._goalBoxStartPosition = UDim2.new(
		goalRestPosition.X.Scale, goalRestPosition.X.Offset,
		goalRestPosition.Y.Scale - self._goalBox.Size.Y.Scale, goalRestPosition.Y.Offset
	)

	for _, stamp in { self._passStamp, self._failStamp } do
		local centered = centerAnchorPosition(stamp.Position, stamp.Size, stamp.AnchorPoint)
		stamp.AnchorPoint = Vector2.new(0.5, 0.5)
		stamp.Position = centered
	end
end

function DayCompletedPopup.Reveal(self: Class, data: DayResults)
	prepareOnFirstReveal(self)

	self._revealToken += 1
	local token = self._revealToken

	-- Stop anything still animating from a previous/interrupted Reveal before resetting -
	-- otherwise a leftover tween keeps chasing its old target and fights the reset below
	-- (this is what was making the bar not actually start from 0 every time).
	cancelActiveTweens(self)

	self._title.Text = `DAY {data.day} COMPLETED`

	-- Reset to a blank slate so re-opening on a later day doesn't flash stale numbers: pull
	-- every row (and the goal box) back up above its slot and hide everything until its own
	-- reveal step.
	for _, row in self._rows do
		row.value.Text = "0"
		row.frame.Position = row.startPosition
		row.frame.Visible = false
	end
	self._barFill.Size = UDim2.new(0, 0, self._barFill.Size.Y.Scale, self._barFill.Size.Y.Offset)
	self._checkIcon.Visible = false
	self._goalDesc.Text = data.goalDescription
	self._goalProgress.Text = `0 / {data.threshold}`
	self._goalBox.Position = self._goalBoxStartPosition
	self._goalBox.Visible = false
	self._passStamp.Visible = false
	self._failStamp.Visible = false
	self._warningHolder.Visible = false

	task.wait(REVEAL_START_DELAY)
	if self._revealToken ~= token then return end
	SoundManager.PlaySound("Printer")

	-- Each row slides fully into place before its number starts counting - a clean beat per
	-- stat instead of the slide and the count happening on top of each other.
	for i, row in ROWS do
		if self._revealToken ~= token then return end

		local uiRow = self._rows[i]
		local amount = (data :: any)[row.key] :: number

		uiRow.frame.Visible = true
		trackedTween(self, uiRow.frame, ROW_SLIDE_TIME, { Position = uiRow.restPosition }).Completed:Wait()
		if self._revealToken ~= token then return end

		countUp(uiRow.value, amount, ROW_COUNT_TIME)
		SoundManager.PlaySound(row.sound(amount))

		task.wait(ROW_STAGGER)
	end

	if self._revealToken ~= token then return end
	task.wait(SECTION_DELAY)
	if self._revealToken ~= token then return end

	-- The goal box itself slides in too, same as the rows.
	self._goalBox.Visible = true
	trackedTween(self, self._goalBox, BOX_SLIDE_TIME, { Position = self._goalBoxRestPosition }).Completed:Wait()
	if self._revealToken ~= token then return end

	-- Hold a beat once the box has fully landed before the bar starts filling - gives the
	-- box's arrival its own moment instead of the fill starting the instant it lands.
	task.wait(SECTION_DELAY)
	if self._revealToken ~= token then return end

	-- Bar starts from 0 (set in the reset above) and fills while the description/progress
	-- text is already readable, then the checkmark + stamp + pass/fail sound all land
	-- together right as it finishes - the payoff beat.
	local fraction = math.clamp(data.score / math.max(1, data.threshold), 0, 1)
	trackedTween(self, self._barFill, BAR_TWEEN_TIME, {
		Size = UDim2.new(self._barFullScale * fraction, 0, self._barFill.Size.Y.Scale, self._barFill.Size.Y.Offset),
	})
	self._barFill.BackgroundColor3 = if data.passed then self._barPassColor else FAIL_COLOR
	self._goalMetLabel.Text = if data.passed then "GOAL MET!" else "GOAL FAILED"
	self._goalMetLabel.TextColor3 = if data.passed then self._goalMetPassColor else FAIL_COLOR

	-- Doubles as the wait for the bar tween above - counts the numerator up in step with the
	-- fill instead of jumping straight to its final value while the bar is still animating.
	countUpProgress(self._goalProgress, data.score, data.threshold, BAR_TWEEN_TIME)
	if self._revealToken ~= token then return end

	-- A short held beat between the bar finishing and the payoff landing - the anticipation
	-- is what makes the hit actually read as an impact instead of just another tween.
	task.wait(IMPACT_PAUSE)
	if self._revealToken ~= token then return end

	self._checkIcon.Visible = data.passed
	SoundManager.PlaySound(if data.passed then "Good" else "Bad")
	cameraPunch()

	-- Classic rubber-stamp slam: starts oversized and rotated further off its resting tilt,
	-- Back/Out easing overshoots past both targets and settles back - the bounce is what
	-- sells the "impact" without needing a separate multi-stage animation.
	local stamp = if data.passed then self._passStamp else self._failStamp
	local restSize = if data.passed then self._passStampRestSize else self._failStampRestSize
	local restRotation = if data.passed then self._passStampRestRotation else self._failStampRestRotation
	stamp.Size = UDim2.fromScale(restSize.X.Scale * STAMP_START_SCALE, restSize.Y.Scale * STAMP_START_SCALE)
	stamp.Rotation = restRotation + (if data.passed then -STAMP_ROTATION_KICK else STAMP_ROTATION_KICK)
	stamp.Visible = true
	trackedTween(
		self, stamp, STAMP_TWEEN_TIME,
		{ Size = restSize, Rotation = restRotation },
		Enum.EasingStyle.Back, Enum.EasingDirection.Out
	)

	if not data.hasNextDay then
		return
	end

	task.wait(SECTION_DELAY)
	if self._revealToken ~= token then return end

	self._warningLabel.Text = data.nextDayHint or "Tomorrow will be tougher."
	self._warningHolder.Visible = true
	SoundManager.PlaySound("Radio")
end

-- Juice/init.luau's createHandler calls require(customModule).new(instance) directly on
-- this module's top-level return (not .Class.new like the generic Popup fallback), so this
-- has to be the class table itself.
return DayCompletedPopup
