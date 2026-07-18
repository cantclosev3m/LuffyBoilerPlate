--!strict
-- Named click animation registry, driven by spr directly on Size. "ButtonSize" punches
-- down to 90% of the button's current hover-target size, then rebounds back to the hover
-- size after a short delay - matches the reference's ClickEffects.ButtonSize exactly,
-- including tracking the delayed rebound as a cancellable task (so a MouseLeave firing
-- mid-punch doesn't get stomped by the rebound completing afterward).
local Shared = game:GetService("ReplicatedStorage").Shared
local Spr = require(Shared.Spr)
local Config = require(script.Parent.Config)
local Sounds = require(script.Parent.Sounds)

type ButtonState = Config.ButtonState

export type ClickDef = {
	Click: (button: GuiButton, state: ButtonState) -> (),
}

local defs: { [string]: ClickDef } = {}

local function register(name: string, def: ClickDef)
	defs[name] = def
end

local function get(name: string?): ClickDef?
	return defs[name or Config.Defaults.ClickAnimation]
end

register("ButtonSize", {
	Click = function(button, state)
		if state.PendingTask then
			task.cancel(state.PendingTask)
			state.PendingTask = nil
		end

		local punchTarget = Config.ScaleUDim2(state.HoverTarget, Config.ClickPunchFactor)

		Spr.stop(button)
		Spr.target(button, Config.Springs.Button.damping, Config.Springs.Button.frequency, {
			Size = punchTarget,
		})
		Sounds.Play(Sounds.Click)

		state.PendingTask = task.delay(Config.PunchDelay, function()
			state.PendingTask = nil
			Spr.stop(button)
			Spr.target(button, Config.Springs.Button.damping, Config.Springs.Button.frequency, {
				Size = state.HoverTarget,
			})
		end)
	end,
})

return {
	Register = register,
	Get = get,
}
