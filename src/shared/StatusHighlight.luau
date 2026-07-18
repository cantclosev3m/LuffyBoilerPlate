--!strict
-- Outline-only status highlight for a Model.
--
-- Edges only: the fill is fully transparent, so a marked NPC is outlined rather than washed in
-- colour and you can still read their outfit, marks and animation underneath.
--
-- One Highlight per model, recoloured in place, rather than one per system that wants to mark
-- something. Two Highlights on the same model fight over the same pixels (and Roblox only
-- renders a limited number per place), so the systems that mark NPCs — the metal detector, the
-- reject button — share this one and the most recent mark wins. That is also the behaviour you
-- want: rejecting an NPC the detector just cleared should show the rejection, not both.
local StatusHighlight = {}

local HIGHLIGHT_NAME = "StatusHighlight"

-- Occluded so the outline shows through walls. These are status marks meant to be read across
-- the room, not a hover effect.
local DEPTH_MODE = Enum.HighlightDepthMode.Occluded

function StatusHighlight.set(model: Model, color: Color3)
	local existing = model:FindFirstChild(HIGHLIGHT_NAME)

	local highlight: Highlight
	if existing and existing:IsA("Highlight") then
		highlight = existing
	else
		highlight = Instance.new("Highlight")
		highlight.Name = HIGHLIGHT_NAME
		highlight.Parent = model
	end

	highlight.FillTransparency = 1
	highlight.OutlineTransparency = 0
	highlight.OutlineColor = color
	highlight.DepthMode = DEPTH_MODE
end

function StatusHighlight.clear(model: Model)
	local existing = model:FindFirstChild(HIGHLIGHT_NAME)
	if existing then
		existing:Destroy()
	end
end

function StatusHighlight.isSet(model: Model): boolean
	return model:FindFirstChild(HIGHLIGHT_NAME) ~= nil
end

return StatusHighlight
