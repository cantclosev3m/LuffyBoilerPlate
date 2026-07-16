--!strict
-- Tunable constants for the UI Juice system: tag/attribute names, spring params, sizes.
-- Springs use spr's own parameterization directly - damping ratio (shape) and undamped
-- frequency in Hz (speed) - see src/shared/Spr.luau. Numbers match the reference exactly:
-- damping 0.5/frequency 4 for button size+wiggle, 0.8/1.5 for the shine gradient sweep,
-- and 0.7/4 for both blur and the default popup Position slide (the reference uses that
-- same pair for its DailyRewardsPopup's Position spring and its UIFocusBlur target).
-- SizeMultiplier defaulting to 1.2 and the 90% click-punch-of-hover-size also match the
-- reference's own defaults.

export type SpringOptions = { damping: number, frequency: number }

export type ButtonState = {
	StartSize: UDim2,
	HoverTarget: UDim2,
	StartImageColor: Color3?,
	Hovered: boolean,
	ToggleState: boolean,
	PendingTask: thread?,
}

local Config = {
	Tags = {
		Button = "UIButton",
		Popup = "UIPopup",
		PopupClose = "UIPopupClose",
		TabGroup = "UITabGroup",
		TabPanel = "UITabPanel",
		TabButton = "UITabButton",
		-- World-space ProximityPrompt objects that open a popup - reuses the exact same
		-- OpensPopup/SelectTab attributes as UIButton so there's one mechanism, not two,
		-- for "interacting with this opens that popup" (see UIJuiceController).
		Interactable = "Interactable",
	},

	Attributes = {
		HoverAnimation = "HoverAnimation",
		ClickAnimation = "ClickAnimation",
		ClickBehavior = "ClickBehavior",
		PopupAnimation = "PopupAnimation",
		Keybind = "Keybind",
		AdditionalKeybind = "AdditionalKeybind",
		OpensPopup = "OpensPopup",
		SelectTab = "SelectTab",
		NoBlur = "NoBlur",
		NoCameraZoom = "NoCameraZoom",
		SizeMultiplier = "SizeMultiplier",
		GoalColor = "GoalColor",
		DoNotWiggle = "DoNotWiggle",
		DefaultTab = "DefaultTab",
		TabTarget = "TabTarget",
		TabOrder = "TabOrder",
		SelectedTabImage = "SelectedTabImage",
		UnselectedTabImage = "UnselectedTabImage",
	},

	Defaults = {
		HoverAnimation = "ButtonSize",
		ClickAnimation = "ButtonSize",
		PopupAnimation = "SlidePop",
	},

	Springs = {
		Button = { damping = 0.5, frequency = 4 } :: SpringOptions,
		Shine = { damping = 0.8, frequency = 1.5 } :: SpringOptions,
		Popup = { damping = 0.7, frequency = 4 } :: SpringOptions,
		Blur = { damping = 0.7, frequency = 4 } :: SpringOptions,
		Camera = { damping = 0.7, frequency = 4 } :: SpringOptions,
	},

	ClickPunchFactor = 0.9,
	PunchDelay = 0.1,
	WiggleDelay = 0.1,
	WiggleMin = 8,
	WiggleMax = 12,
	ImageDarkenAmount = Color3.fromRGB(40, 40, 40),
	BlurSize = 24,
	CameraFOVBoost = 10,
}

-- Per-button multiplier (attribute "SizeMultiplier", default 1.2) applied directly to
-- Size - matches the reference's own `button:GetAttribute("SizeMultiplier") or 1.2`.
function Config.GetSizeMultiplier(button: Instance): number
	local value = button:GetAttribute(Config.Attributes.SizeMultiplier)
	if type(value) == "number" then
		return value
	end
	return 1.2
end

function Config.ScaleUDim2(size: UDim2, multiplier: number): UDim2
	return UDim2.new(
		size.X.Scale * multiplier,
		size.X.Offset * multiplier,
		size.Y.Scale * multiplier,
		size.Y.Offset * multiplier
	)
end

return table.freeze(Config)
