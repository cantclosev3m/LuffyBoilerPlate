local ReplicatedFirst = game:GetService("ReplicatedFirst")
local UI = ReplicatedFirst.UI

local React = require(UI.React.Common.React)
local StoryBuilder = require(UI.React.Common.StoryBuilder)
local TeleporterWidget = require(script.Parent.TeleporterWidget)

local function Story(props)
	return React.createElement(TeleporterWidget, {
		state = props.state or "selecting",
		partySize = props.partySize or 4,
		queueCount = props.queueCount or 1,
		timerEnd = props.timerEnd,
		teleportEnd = props.teleportEnd,
		onSelectPartySize = function(size)
			print("[Story] Created party, size:", size)
		end,
		onLeaveQueue = function()
			print("[Story] Left queue")
		end,
	})
end

-- Change `state` attribute to "selecting", "waiting", or "teleporting" to preview each view.
-- "selecting" shows the modal with < N > arrows and CREATE button.
-- "waiting"   shows the top HUD with player count and LEAVE.
-- "teleporting" shows the countdown bar.
return StoryBuilder.Custom(Story, {
	state = "selecting",
	partySize = 4,
	queueCount = 1,
	timerEnd = os.clock() + 20,
	teleportEnd = os.clock() + 10,
})
