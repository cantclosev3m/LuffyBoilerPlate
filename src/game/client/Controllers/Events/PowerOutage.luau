--!strict
local Lighting = game:GetService("Lighting")

local originalBrightness = Lighting.Brightness
local originalAmbient    = Lighting.Ambient

return {
	id = "PowerOutage",

	onStart = function()
		originalBrightness = Lighting.Brightness
		originalAmbient    = Lighting.Ambient

		-- Animate lights cutting out
		Lighting.Brightness = 0
		Lighting.Ambient    = Color3.new(0.05, 0.05, 0.05)

		-- TODO: show event overlay UI, play sound
	end,

	onEnd = function()
		Lighting.Brightness = originalBrightness
		Lighting.Ambient    = originalAmbient
		-- TODO: hide overlay
	end,
}
