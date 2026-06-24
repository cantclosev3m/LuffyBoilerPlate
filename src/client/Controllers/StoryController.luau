--!strict
local StoryController = {}

local Players = game:GetService("Players")
local ReplicatedFirst = game:GetService("ReplicatedFirst")

function StoryController.Init()
	local UI = ReplicatedFirst:WaitForChild("UI")
	local Widgets = UI:WaitForChild("Widgets")

	local player = assert(Players.LocalPlayer, "LocalPlayer not found")
	local playerGui = player:WaitForChild("PlayerGui")

	local storyGui = Instance.new("ScreenGui")
	storyGui.Name = "StoryPreview"
	storyGui.IgnoreGuiInset = true
	storyGui.ResetOnSpawn = false
	storyGui.DisplayOrder = 999
	storyGui.Parent = playerGui

	local function mountStory(moduleName: string)
		local inst = Widgets:FindFirstChild(moduleName)
		if not inst then
			warn(`Story {moduleName} not found under Widgets`)
			return
		end
		if not inst:IsA("ModuleScript") then
			warn(`{moduleName} exists but is not a ModuleScript`)
			return
		end

		local story = require(inst) :: any
		local unmount = story(storyGui)
		print(`Mounted story: {moduleName}`)
		return unmount
	end

	mountStory("ExampleWidget.story")
end

return StoryController
