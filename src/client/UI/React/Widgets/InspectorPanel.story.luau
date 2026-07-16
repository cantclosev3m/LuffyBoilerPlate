local UI = script:FindFirstAncestor("UI")
local React = require(UI.React.Common.React)
local StoryBuilder = require(UI.React.Common.StoryBuilder)
local InspectorPanel = require(script.Parent.InspectorPanel)

local MOCK_FIELDS = {
	{ Name = "Behavior",   Value = "JoinQueue",      Category = "AI" },
	{ Name = "PlanDepth",  Value = "1",              Category = "AI" },
	{ Name = "Generation", Value = "3",              Category = "AI" },
	{ Name = "Watchers",   Value = "2",              Category = "AI" },
	{ Name = "Queue",      Value = "security_main",  Category = "Queue" },
	{ Name = "Slot",       Value = "2 / 8",          Category = "Queue" },
	{ Name = "InFront",    Value = "1",              Category = "Queue" },
	{ Name = "Gate",       Value = "Not at front",   Category = "Queue" },
	{ Name = "PathStatus", Value = "Arrived",        Category = "Navigation" },
	{ Name = "LastTarget", Value = "12.5, 0, -34.2", Category = "Navigation" },
	{ Name = "Position",   Value = "12.5, 0, -34.2", Category = "Navigation", UpdateMode = "continuous" },
	{ Name = "mood",       Value = "0.72",           Category = "Character" },
	{ Name = "patience",   Value = "0.91",           Category = "Character" },
}

local function Story(props)
	return React.createElement(InspectorPanel, {
		entityName = props.entityName or "Passenger_12",
		fields = MOCK_FIELDS,
		onClose = function()
			print("[InspectorPanel.story] closed")
		end,
	})
end

return StoryBuilder.Custom(Story, {
	entityName = "Passenger_12",
})
