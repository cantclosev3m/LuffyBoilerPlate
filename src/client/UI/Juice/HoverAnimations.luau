--!strict
-- Named hover animation registry, driven by spr directly on the button's own Size/
-- ImageColor3/Rotation properties (no UIScale indirection) - matches the reference's
-- getScaledSize + spr.target-on-the-instance approach.
local Shared = game:GetService("ReplicatedStorage").Shared
local Spr = require(Shared.Spr)
local Config = require(script.Parent.Config)
local Sounds = require(script.Parent.Sounds)

type ButtonState = Config.ButtonState

export type HoverDef = {
	MouseEnter: (button: GuiButton, state: ButtonState) -> (),
	MouseLeave: (button: GuiButton, state: ButtonState) -> (),
}

local defs: { [string]: HoverDef } = {}

local function register(name: string, def: HoverDef)
	defs[name] = def
end

local function get(name: string?): HoverDef?
	return defs[name or Config.Defaults.HoverAnimation]
end

local function subtractColor3(color: Color3, amount: Color3): Color3
	return Color3.new(color.R - amount.R, color.G - amount.G, color.B - amount.B)
end

local function cancelPending(state: ButtonState)
	if state.PendingTask then
		task.cancel(state.PendingTask)
		state.PendingTask = nil
	end
end

local function growSize(button: GuiButton, state: ButtonState)
	cancelPending(state)
	Spr.stop(button)
	Spr.target(button, Config.Springs.Button.damping, Config.Springs.Button.frequency, {
		Size = state.HoverTarget,
	})
end

local function shrinkSize(button: GuiButton, state: ButtonState)
	cancelPending(state)
	Spr.stop(button)
	Spr.target(button, Config.Springs.Button.damping, Config.Springs.Button.frequency, {
		Size = state.StartSize,
	})
end

register("ButtonSize", {
	MouseEnter = function(button, state)
		growSize(button, state)
		Sounds.Play(Sounds.Hover)
	end,
	MouseLeave = function(button, state)
		shrinkSize(button, state)
	end,
})

register("ButtonSizeWithShine", {
	MouseEnter = function(button, state)
		growSize(button, state)
		Sounds.Play(Sounds.Hover)

		local gradient = button:FindFirstChildWhichIsA("UIGradient")
		if gradient then
			Spr.stop(gradient)
			gradient.Offset = Vector2.new(-1, 0)
			Spr.target(gradient, Config.Springs.Shine.damping, Config.Springs.Shine.frequency, {
				Offset = Vector2.new(1, 0),
			})
		end
	end,
	MouseLeave = function(button, state)
		shrinkSize(button, state)
	end,
})

register("ButtonSizeWithWiggle", {
	MouseEnter = function(button, state)
		growSize(button, state)
		Sounds.Play(Sounds.Hover)

		for _, child in button:GetChildren() do
			if child:IsA("ImageLabel") and not child:GetAttribute(Config.Attributes.DoNotWiggle) then
				Spr.stop(child)
				Spr.target(child, Config.Springs.Button.damping, Config.Springs.Button.frequency, {
					Rotation = math.random(Config.WiggleMin, Config.WiggleMax),
				})
				task.delay(Config.WiggleDelay, function()
					Spr.stop(child)
					Spr.target(child, Config.Springs.Button.damping, Config.Springs.Button.frequency, {
						Rotation = 0,
					})
				end)
			end
		end
	end,
	MouseLeave = function(button, state)
		shrinkSize(button, state)

		for _, child in button:GetChildren() do
			if child:IsA("ImageLabel") and not child:GetAttribute(Config.Attributes.DoNotWiggle) then
				Spr.stop(child)
				Spr.target(child, Config.Springs.Button.damping, Config.Springs.Button.frequency, {
					Rotation = 0,
				})
			end
		end
	end,
})

register("ImageColor", {
	MouseEnter = function(button, state)
		if not state.StartImageColor then
			return
		end

		local target = button:GetAttribute(Config.Attributes.GoalColor)
		if typeof(target) ~= "Color3" then
			target = subtractColor3(state.StartImageColor, Config.ImageDarkenAmount)
		end

		Spr.stop(button)
		Spr.target(button, Config.Springs.Button.damping, Config.Springs.Button.frequency, {
			ImageColor3 = target :: Color3,
		})
	end,
	MouseLeave = function(button, state)
		if not state.StartImageColor then
			return
		end

		Spr.stop(button)
		Spr.target(button, Config.Springs.Button.damping, Config.Springs.Button.frequency, {
			ImageColor3 = state.StartImageColor,
		})
	end,
})

return {
	Register = register,
	Get = get,
}
