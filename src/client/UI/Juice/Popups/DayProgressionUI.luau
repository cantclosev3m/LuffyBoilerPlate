--!strict
-- Custom popup module for the "DAY PROGRESSION" transition screen (StarterGui.EdwardUis.
-- DayProgressionUI). Fires at the start of every day after the first: shows the day track
-- catching up - the day that just finished flips from CURRENT (orange) to COMPLETE (green),
-- the progress bar tweens across to the new day, then the new day's box unlocks (lock pops
-- off, box flips grey -> orange, "CURRENT DAY" banner pops in).
--
-- Every one of the 7 day-boxes in Studio (OutLine.BoxFrame..BoxFrame6) was normalized to
-- carry the full set of pieces (checkmark, "?" + LockIcon, FrameText banner) so any box can
-- represent any of the three states - originally only BoxFrame3 had the banner/current-day
-- checkmark and only BoxFrame4-6 had the lock/"?", baked as a single static example.
--
-- Owns zero networking, same split as DayCompletedUI - DayProgressionController fetches the
-- data and calls Reveal(data); this module only ever renders it, and closes itself back out
-- via the Controller's own timer, not from in here.
local TweenService = game:GetService("TweenService")

local GenericPopup = require(script.Parent.Parent.Popup)
local Shared = game:GetService("ReplicatedStorage").Shared
local SoundManager = require(Shared.SoundManager)

local START_DELAY = 0.45
-- The flip has two distinct halves on purpose: closing is quick (a snap shut), but opening
-- back up (which is also where the box grows/shrinks to its new size) runs longer with a
-- Back/Out ease so the resize actually reads as motion instead of popping to size instantly.
local FLIP_CLOSE_TIME = 0.14
local FLIP_OPEN_TIME = 0.3
local FLIP_MIN_SCALE = 0.04
local POST_FLIP_DELAY = 0.45
local BAR_TWEEN_TIME = 1.1
local UNLOCK_ANTICIPATION = 0.25
local LOCK_POP_TIME = 0.15
local LOCK_POP_SCALE = 1.4
local LOCK_FADE_TIME = 0.2
local LOCK_TO_FLIP_DELAY = 0.15
local FLIP_TO_BANNER_DELAY = 0.15
local BANNER_POP_TIME = 0.25
local BANNER_TO_PUNCH_DELAY = 0.2
local HOLD_BEFORE_DONE = 0.6

-- The current-day box in Studio's own example (Day 4) was baked noticeably bigger than the
-- rest - these are that box's measured Size ratio against a normal box, applied to whichever
-- box is actually Current so the effect follows the state instead of being stuck on one slot.
local CURRENT_SIZE_SCALE_X = 1.315790
local CURRENT_SIZE_SCALE_Y = 1.309524

local GREEN_BOX = "rbxassetid://128223966530297"
local GREEN_CHECK = "rbxassetid://119301783096310"
local ORANGE_BOX = "rbxassetid://113634615558204"
local ORANGE_CHECK = "rbxassetid://128931712683812"
local GREY_BOX = "rbxassetid://103412317998445"

local BOX_NAMES = { "BoxFrame", "BoxFrame1", "BoxFrame2", "BoxFrame3", "BoxFrame4", "BoxFrame5", "BoxFrame6" }

export type DayProgressionData = {
	previousDay: number,
	newDay: number,
	cashEarned: number,
	nextDayHint: string?,
}

type BoxState = "Complete" | "Current" | "Locked"

type BoxEntry = {
	frame: ImageLabel,
	checkmark: ImageLabel?,
	question: TextLabel?,
	lock: ImageLabel?,
	lockRestSize: UDim2,
	frameText: ImageLabel?,
	frameTextRestSize: UDim2,
	normalSize: UDim2,
	currentSize: UDim2,
	positionXScale: number,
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

-- Same leftover-tween problem as DayCompletedUI - track everything so a fresh Reveal (or a
-- Close mid-animation) can cancel it before touching anything.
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

-- Instant (non-animated) state setter - used both to lay down the starting baseline at the
-- top of every Reveal (whatever the track looked like right before this transition) and as
-- the mid-flip content swap once a box's Size has been flipped down to a sliver. Only touches
-- Size for the baseline case (callers mid-flip pass their own target into flipSwap instead -
-- setting Size here too would stomp the flip's shrink-down while it's mid-animation).
local function applyBoxState(box: BoxEntry, state: BoxState, setSize: boolean?)
	if setSize then
		box.frame.Size = if state == "Current" then box.currentSize else box.normalSize
	end

	if state == "Complete" then
		box.frame.Image = GREEN_BOX
		if box.checkmark then
			box.checkmark.Image = GREEN_CHECK
			box.checkmark.Visible = true
		end
		if box.question then
			box.question.Visible = false
		end
		if box.lock then
			box.lock.Visible = false
		end
		if box.frameText then
			box.frameText.Visible = false
		end
	elseif state == "Current" then
		box.frame.Image = ORANGE_BOX
		if box.checkmark then
			box.checkmark.Image = ORANGE_CHECK
			box.checkmark.Visible = true
		end
		if box.question then
			box.question.Visible = false
		end
		if box.lock then
			box.lock.Visible = false
		end
		if box.frameText then
			box.frameText.Visible = true
			box.frameText.Size = box.frameTextRestSize
		end
	else
		box.frame.Image = GREY_BOX
		if box.checkmark then
			box.checkmark.Visible = false
		end
		if box.question then
			box.question.Visible = true
			box.question.TextTransparency = 0
		end
		if box.lock then
			box.lock.Visible = true
			box.lock.Size = box.lockRestSize
			box.lock.ImageTransparency = 0
		end
		if box.frameText then
			box.frameText.Visible = false
		end
	end
end

-- Card-flip: shrinks the box down to a sliver on X (from whatever size it's currently at),
-- swaps its contents at the midpoint (an Image id swap can't be tweened directly), then flips
-- back open to targetSize - reads as an actual state change instead of an instant snap,
-- without needing duplicate overlapping ImageLabels. targetSize is the CALLER's job to pick
-- (box.normalSize when leaving Current, box.currentSize when entering it) so the box also
-- grows/shrinks as part of the same flip instead of snapping size separately.
local function flipSwap(self: any, box: BoxEntry, targetSize: UDim2, apply: () -> ())
	local liveSize = box.frame.Size
	trackedTween(self, box.frame, FLIP_CLOSE_TIME, {
		Size = UDim2.new(liveSize.X.Scale * FLIP_MIN_SCALE, liveSize.X.Offset, liveSize.Y.Scale, liveSize.Y.Offset),
	}).Completed:Wait()
	apply()
	trackedTween(
		self, box.frame, FLIP_OPEN_TIME, { Size = targetSize },
		Enum.EasingStyle.Back, Enum.EasingDirection.Out
	).Completed:Wait()
end

-- Per user preference: lock pops up briefly, then shrinks + fades out along with the "?".
-- Blocks until the fade is fully done - the caller waits this out before starting the box
-- flip instead of letting the two animations run over each other.
local function popAndFadeLock(self: any, box: BoxEntry)
	if not box.lock then
		return
	end
	local restSize = box.lockRestSize
	trackedTween(self, box.lock, LOCK_POP_TIME, {
		Size = UDim2.new(restSize.X.Scale * LOCK_POP_SCALE, restSize.X.Offset, restSize.Y.Scale * LOCK_POP_SCALE, restSize.Y.Offset),
	}, Enum.EasingStyle.Back, Enum.EasingDirection.Out).Completed:Wait()

	local fade = trackedTween(self, box.lock, LOCK_FADE_TIME, {
		Size = UDim2.new(0, 0, 0, 0),
		ImageTransparency = 1,
	})
	if box.question then
		trackedTween(self, box.question, LOCK_FADE_TIME, { TextTransparency = 1 })
	end
	fade.Completed:Wait()
end

-- Blocks until the pop-in tween finishes, same reasoning as popAndFadeLock - the caller
-- holds a beat before the sound lands instead of firing everything at once.
local function bannerPopIn(self: any, box: BoxEntry)
	if not box.frameText then
		return
	end
	box.frameText.Visible = true
	box.frameText.Size = UDim2.new(0, 0, 0, 0)
	trackedTween(self, box.frameText, BANNER_POP_TIME, { Size = box.frameTextRestSize }, Enum.EasingStyle.Back, Enum.EasingDirection.Out).Completed:Wait()
end

local DayProgressionPopup = {}
DayProgressionPopup.__index = DayProgressionPopup

export type Class = typeof(setmetatable(
	{} :: {
		Instance: GuiObject,
		IsOpen: boolean,
		_generic: GenericPopup.Class,
		_revealToken: number,
		_activeTweens: { Tween },
		_barFill: Frame,
		_barRestSizeY: UDim,
		_boxes: { BoxEntry },
		_cashLine: TextLabel,
		_cashAmount: TextLabel,
		_cashLabel: TextLabel,
		_hintLabel: TextLabel,
	},
	DayProgressionPopup
))

function DayProgressionPopup.new(instance: GuiObject): Class
	local bg = instance:WaitForChild("BGDayProgression")
	local outline = bg:WaitForChild("OutLine")
	local barFill = outline:WaitForChild("in") :: Frame
	local checkPointBox = bg:WaitForChild("CheckPointBox")
	local charBox = bg:WaitForChild("CharBox")

	local boxes: { BoxEntry } = {}
	for _, name in BOX_NAMES do
		local box = outline:WaitForChild(name) :: ImageLabel
		local checkmark = (box:FindFirstChild("CheckMarkIcon") or box:FindFirstChild("CheckMarkIcon2")) :: ImageLabel?
		local question = box:FindFirstChild("TextLabel1") :: TextLabel?
		local lock = box:FindFirstChild("LockIcon") :: ImageLabel?
		local frameText = box:FindFirstChild("FrameText") :: ImageLabel?

		local normalSize = box.Size
		local currentSize = UDim2.new(
			normalSize.X.Scale * CURRENT_SIZE_SCALE_X, normalSize.X.Offset,
			normalSize.Y.Scale * CURRENT_SIZE_SCALE_Y, normalSize.Y.Offset
		)

		table.insert(boxes, {
			frame = box,
			checkmark = checkmark,
			question = question,
			lock = lock,
			lockRestSize = if lock then lock.Size else UDim2.new(),
			frameText = frameText,
			frameTextRestSize = if frameText then frameText.Size else UDim2.new(),
			normalSize = normalSize,
			currentSize = currentSize,
			positionXScale = box.Position.X.Scale,
		})
	end

	local self = setmetatable({
		Instance = instance,
		IsOpen = false,
		_generic = GenericPopup.Class.new(instance),
		_revealToken = 0,
		_activeTweens = {},
		_barFill = barFill,
		_barRestSizeY = barFill.Size.Y,
		_boxes = boxes,
		_cashLine = checkPointBox:WaitForChild("TextLabel1") :: TextLabel,
		_cashAmount = bg:WaitForChild("TextLabel2") :: TextLabel,
		_cashLabel = bg:WaitForChild("TextLabel1") :: TextLabel,
		_hintLabel = charBox:WaitForChild("TextLabel1") :: TextLabel,
	}, DayProgressionPopup) :: Class

	return self
end

function DayProgressionPopup.Open(self: Class)
	self.IsOpen = true
	self._generic:Open()
end

function DayProgressionPopup.Close(self: Class)
	self.IsOpen = false
	self._generic:Close()
	self._revealToken += 1 -- cancels any in-flight Reveal
end

function DayProgressionPopup.Reveal(self: Class, data: DayProgressionData)
	self._revealToken += 1
	local token = self._revealToken
	cancelActiveTweens(self)

	local boxes = self._boxes
	local previousDay = data.previousDay
	local newDay = data.newDay

	-- Instant baseline: render exactly how the track looked right before this transition.
	for i, box in boxes do
		if i < previousDay then
			applyBoxState(box, "Complete", true)
		elseif i == previousDay then
			applyBoxState(box, "Current", true)
		else
			applyBoxState(box, "Locked", true)
		end
	end

	local fromScale = if boxes[previousDay] then boxes[previousDay].positionXScale else 0
	self._barFill.Size = UDim2.new(fromScale, 0, self._barRestSizeY.Scale, self._barRestSizeY.Offset)

	local isFirstDay = data.previousDay <= 0

	self._cashLine.Text = if isFirstDay then "GOOD LUCK OUT THERE" else `+{data.cashEarned} cash - day passed!`
	self._cashAmount.Text = `+{data.cashEarned}`
	self._cashAmount.Visible = not isFirstDay
	self._cashLabel.Visible = not isFirstDay
	self._hintLabel.Text = data.nextDayHint or if isFirstDay then "Stay sharp out there." else "Good work. Stay sharp tomorrow."

	task.wait(START_DELAY)
	if self._revealToken ~= token then return end

	-- Beat 1: the day that just finished flips CURRENT (orange) -> COMPLETE (green).
	local prevBox = boxes[previousDay]
	if prevBox then
		flipSwap(self, prevBox, prevBox.normalSize, function()
			applyBoxState(prevBox, "Complete")
		end)
		if self._revealToken ~= token then return end
		SoundManager.PlaySound("Neutral")
	end

	task.wait(POST_FLIP_DELAY)
	if self._revealToken ~= token then return end

	-- Beat 2: the progress bar catches up to the new day's position.
	local toScale = if boxes[newDay] then boxes[newDay].positionXScale else fromScale
	trackedTween(self, self._barFill, BAR_TWEEN_TIME, {
		Size = UDim2.new(toScale, 0, self._barRestSizeY.Scale, self._barRestSizeY.Offset),
	}).Completed:Wait()
	if self._revealToken ~= token then return end

	task.wait(UNLOCK_ANTICIPATION)
	if self._revealToken ~= token then return end

	-- Beat 3: the new day unlocks - lock pops off, box flips grey -> orange, banner pops in.
	-- Each step fully finishes and gets its own held beat before the next one starts, so the
	-- unlock reads as a sequence of distinct hits instead of everything landing at once.
	local nextBox = boxes[newDay]
	if nextBox then
		popAndFadeLock(self, nextBox)
		if self._revealToken ~= token then return end
		task.wait(LOCK_TO_FLIP_DELAY)
		if self._revealToken ~= token then return end

		flipSwap(self, nextBox, nextBox.currentSize, function()
			applyBoxState(nextBox, "Current")
		end)
		if self._revealToken ~= token then return end
		task.wait(FLIP_TO_BANNER_DELAY)
		if self._revealToken ~= token then return end

		bannerPopIn(self, nextBox)
		if self._revealToken ~= token then return end
		task.wait(BANNER_TO_PUNCH_DELAY)
		if self._revealToken ~= token then return end

		SoundManager.PlaySound("LevelUp")
	end

	task.wait(HOLD_BEFORE_DONE)
end

-- Juice/init.luau's createHandler calls require(customModule).new(instance) directly on
-- this module's top-level return (not .Class.new like the generic Popup fallback), so this
-- has to be the class table itself.
return DayProgressionPopup
