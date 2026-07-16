--!strict
-- Owns a dedicated "UIFocusBlur" BlurEffect, separate from any other BlurEffect that might
-- exist in the project so nothing else ever fights over its .Size. Popups are mutually
-- exclusive (see Juice/init.luau's PopupManager), so a single active/inactive spring
-- target is enough - no reference counting needed.
--
-- Uses the exact spr.target call shape and damping/frequency/target the reference used
-- for its blur: spr.target(UIFocusBlur, 0.7, 4, { Size = 24 }).
local Lighting = game:GetService("Lighting")
local Shared = game:GetService("ReplicatedStorage").Shared
local Spr = require(Shared.Spr)
local Config = require(script.Parent.Config)

local Blur = {}

local blurEffect: BlurEffect

function Blur.Init()
	if blurEffect then
		return
	end

	blurEffect = Instance.new("BlurEffect")
	blurEffect.Name = "UIFocusBlur"
	blurEffect.Size = 0
	blurEffect.Parent = Lighting
end

function Blur.SetActive(active: boolean)
	Spr.stop(blurEffect)
	Spr.target(blurEffect, Config.Springs.Blur.damping, Config.Springs.Blur.frequency, {
		Size = if active then Config.BlurSize else 0,
	})
end

return Blur
