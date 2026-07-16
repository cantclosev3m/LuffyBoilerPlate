--!strict
local DayConfig = require(script.Parent.Parent.Shared.Round.DayConfig)

local Days: { DayConfig.DayConfig } = {
	require(script.Day1),
	require(script.Day2),
	require(script.Day3),
}

return Days
