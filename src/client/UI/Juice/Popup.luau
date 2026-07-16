--!strict
-- A managed popup: springs Position directly (via spr). Matches the reference's
-- DailyRewardsPopup exactly, including the asymmetric direction - Open always snaps back
-- below the screen first, then springs up into its authored rest spot (enters from the
-- bottom every time, even if it just exited through the top); Close springs up and out
-- through the top. Same 0.7/4 spring the reference uses for both this and the blur.
-- Visible is never touched, same as the reference - being positioned off-screen is what
-- hides it.
local Shared = game:GetService("ReplicatedStorage").Shared
local Spr = require(Shared.Spr)
local Config = require(script.Parent.Config)

export type PopupDef = {
	Open: (instance: GuiObject, openPosition: UDim2, belowPosition: UDim2, abovePosition: UDim2) -> (),
	Close: (instance: GuiObject, openPosition: UDim2, belowPosition: UDim2, abovePosition: UDim2) -> (),
}

local defs: { [string]: PopupDef } = {}

local function register(name: string, def: PopupDef)
	defs[name] = def
end

local function get(name: string?): PopupDef?
	return defs[name or Config.Defaults.PopupAnimation]
end

register("SlidePop", {
	Open = function(instance, openPosition, belowPosition, _abovePosition)
		instance.Position = belowPosition
		Spr.stop(instance)
		Spr.target(instance, Config.Springs.Popup.damping, Config.Springs.Popup.frequency, {
			Position = openPosition,
		})
	end,
	Close = function(instance, _openPosition, _belowPosition, abovePosition)
		Spr.stop(instance)
		Spr.target(instance, Config.Springs.Popup.damping, Config.Springs.Popup.frequency, {
			Position = abovePosition,
		})
	end,
})

local Popup = {}
Popup.__index = Popup

export type Class = typeof(setmetatable(
	{} :: {
		Instance: GuiObject,
		Name: string,
		IsOpen: boolean,
		_openPosition: UDim2,
		_belowPosition: UDim2,
		_abovePosition: UDim2,
	},
	Popup
))

function Popup.new(instance: GuiObject): Class
	local openPosition = instance.Position
	local belowPosition = UDim2.new(
		openPosition.X.Scale,
		openPosition.X.Offset,
		openPosition.Y.Scale + 1,
		openPosition.Y.Offset
	)
	local abovePosition = UDim2.new(
		openPosition.X.Scale,
		openPosition.X.Offset,
		openPosition.Y.Scale - 1,
		openPosition.Y.Offset
	)

	instance.Position = belowPosition

	-- The art defaults these to Visible = false (the normal "closed" convention for a
	-- hand-built popup). This system hides/shows purely via Position instead, so force
	-- Visible on once here and never touch it again - matches the reference's own
	-- assumption that Visible stays true and off-screen Position is what actually hides it.
	instance.Visible = true

	local self = setmetatable({
		Instance = instance,
		Name = instance.Name,
		IsOpen = false,
		_openPosition = openPosition,
		_belowPosition = belowPosition,
		_abovePosition = abovePosition,
	}, Popup) :: Class

	instance.Destroying:Connect(function()
		Spr.stop(instance)
	end)

	return self
end

function Popup.Open(self: Class)
	if self.IsOpen then
		return
	end
	self.IsOpen = true

	local def = get(self.Instance:GetAttribute(Config.Attributes.PopupAnimation) :: string?)
	if def then
		def.Open(self.Instance, self._openPosition, self._belowPosition, self._abovePosition)
	end
end

function Popup.Close(self: Class)
	if not self.IsOpen then
		return
	end
	self.IsOpen = false

	local def = get(self.Instance:GetAttribute(Config.Attributes.PopupAnimation) :: string?)
	if def then
		def.Close(self.Instance, self._openPosition, self._belowPosition, self._abovePosition)
	end
end

return {
	Class = Popup,
	Register = register,
	Get = get,
}
