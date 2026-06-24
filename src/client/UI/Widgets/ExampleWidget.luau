--!strict
local ReplicatedFirst = game:GetService("ReplicatedFirst")
local UI = script:FindFirstAncestor("UI")

local Ripple = require(ReplicatedFirst.UI.Common.Ripple)
local React = require(UI.Common.React)
local useMotion = require(UI.Hooks.useMotion)

export type Props = {
	startCount: number?,
	maxCount: number?,
	fadeTime: number?,
}

local function asNumber(v: any, default: number): number
	if typeof(v) == "number" then
		return v
	end
	if type(v) == "table" and type(v.getValue) == "function" then
		local ok, n = pcall(function()
			return v:getValue()
		end)
		if ok and typeof(n) == "number" then
			return n
		end
	end
	return default
end

local function ExampleWidget(props: Props)
	local maxCount = asNumber(props.maxCount, 50)
	local fadeTime = asNumber(props.fadeTime, 0.4)

	local count, setCount = React.useState(asNumber(props.startCount, 0))

	React.useEffect(function()
		if props.startCount ~= nil then
			setCount(asNumber(props.startCount, 0))
		end
	end, { props.startCount })

	local fadeBind, fadeMotion = useMotion(0)
	local disabled = count >= maxCount

	React.useEffect(function()
		if count >= maxCount then
			fadeMotion:tween(
				1,
				{
					style = Enum.EasingStyle.Cubic,
					time = fadeTime,
				} :: Ripple.TweenOptions
			)
		else
			fadeMotion:immediate(0)
		end
	end, { count, maxCount, fadeTime })

	local function onActivated()
		if not disabled then
			setCount(function(c)
				return math.clamp(c + 1, 0, maxCount)
			end)
		end
	end

	return React.createElement("CanvasGroup", {
		Size = UDim2.fromOffset(220, 56),
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -68, 1, -135),
		BackgroundTransparency = 1,
		GroupTransparency = fadeBind,
		Visible = fadeBind:map(function(v)
			return v < 1
		end),
	}, {
		Button = React.createElement("TextButton", {
			Size = UDim2.fromScale(1, 1),
			Text = string.format("Pressed %d/%d", count, maxCount),
			Font = Enum.Font.SourceSansSemibold,
			TextScaled = true,
			TextColor3 = Color3.new(1, 1, 1),
			BackgroundColor3 = Color3.fromHex("3B82F6"),
			AutoButtonColor = not disabled,
			[React.Event.Activated] = onActivated,
		}, {
			Corner = React.createElement("UICorner", { CornerRadius = UDim.new(0, 8) }),
			Padding = React.createElement("UIPadding", {
				PaddingLeft = UDim.new(0, 12),
				PaddingRight = UDim.new(0, 12),
				PaddingTop = UDim.new(0, 6),
				PaddingBottom = UDim.new(0, 6),
			}),
			Stroke = React.createElement("UIStroke", {
				Thickness = 1,
				Transparency = 0.3,
				Color = Color3.fromHex("#196a7e"),
			}),
		}),
	})
end

return ExampleWidget
