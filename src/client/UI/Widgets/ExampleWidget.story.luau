--!strict
local UI = script:FindFirstAncestor("UI")
local StoryBuilder = require(UI.Common.StoryBuilder)

local ExampleWidget = require(script.Parent:WaitForChild("ExampleWidget"))

return StoryBuilder.Custom(ExampleWidget, {
	startCount = 0,
	maxCount = 50,
	fadeTime = 0.4,
})
