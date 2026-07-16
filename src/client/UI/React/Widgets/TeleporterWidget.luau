local ReplicatedFirst = game:GetService("ReplicatedFirst")
local UI = ReplicatedFirst.UI

local React = require(UI.React.Common.React)
local useTimer = require(UI.React.Hooks.useTimer)

local COLOR_BG     = Color3.fromHex("0f1117")
local COLOR_PANEL  = Color3.fromHex("1a1f2e")
local COLOR_CREATE = Color3.fromHex("22c55e")
local COLOR_LEAVE  = Color3.fromHex("ef4444")
local COLOR_ACCENT = Color3.fromHex("3b82f6")
local COLOR_WARN   = Color3.fromHex("f59e0b")
local COLOR_TEXT   = Color3.new(1, 1, 1)
local COLOR_MUTED  = Color3.fromHex("9ca3af")

export type Props = {
	state: string?,
	partySize: number?,
	queueCount: number?,
	timerEnd: number?,
	teleportEnd: number?,
	onSelectPartySize: ((size: number) -> ())?,
	onLeaveQueue: (() -> ())?,
}

-- ─── Btn: proper React component so hooks and event handlers are isolated ─────

local function Btn(props)
	local hovered, setHovered = React.useState(false)
	local col = if hovered then props.color:Lerp(Color3.new(1, 1, 1), 0.12) else props.color

	return React.createElement("TextButton", {
		Text = props.text,
		Size = props.size,
		Position = props.position,
		AnchorPoint = props.anchorPoint or Vector2.new(0, 0),
		BackgroundColor3 = col,
		TextColor3 = COLOR_TEXT,
		TextSize = props.textSize or 18,
		Font = Enum.Font.GothamBold,
		AutoButtonColor = false,
		BorderSizePixel = 0,
		[React.Event.MouseEnter] = function() setHovered(true) end,
		[React.Event.MouseLeave] = function() setHovered(false) end,
		[React.Event.Activated] = function()
			props.onClick()
		end,
	}, {
		Corner = React.createElement("UICorner", { CornerRadius = UDim.new(0, props.radius or 10) }),
	})
end

-- ─── Selecting state ─────────────────────────────────────────────────────────

local function SelectingView(props)
	local selected, setSelected = React.useState(props.partySize or 4)
	local timeLeft, setTimeLeft = React.useState(15)

	useTimer(4, function(_dt)
		if props.timerEnd then
			setTimeLeft(math.max(0, math.ceil(props.timerEnd - os.clock())))
		end
	end, { props.timerEnd })

	React.useEffect(function()
		if props.timerEnd then
			setTimeLeft(math.max(0, math.ceil(props.timerEnd - os.clock())))
		end
	end, { props.timerEnd })

	local timerColor = if timeLeft <= 5 then COLOR_LEAVE else COLOR_MUTED

	return React.createElement("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
	}, {
		Modal = React.createElement("Frame", {
			Size = UDim2.fromOffset(280, 260),
			Position = UDim2.new(0.5, 0, 0.5, -30),
			AnchorPoint = Vector2.new(0.5, 0.5),
			BackgroundColor3 = COLOR_PANEL,
			BorderSizePixel = 0,
		}, {
			Corner = React.createElement("UICorner", { CornerRadius = UDim.new(0, 16) }),
			Stroke = React.createElement("UIStroke", { Thickness = 1.5, Color = COLOR_ACCENT, Transparency = 0.5 }),

			Title = React.createElement("TextLabel", {
				Text = "Lobby Size",
				Size = UDim2.new(1, 0, 0, 40),
				Position = UDim2.new(0, 0, 0, 18),
				BackgroundTransparency = 1,
				TextColor3 = COLOR_TEXT,
				TextSize = 22,
				Font = Enum.Font.GothamBold,
				TextXAlignment = Enum.TextXAlignment.Center,
			}),

			ArrowRow = React.createElement("Frame", {
				Size = UDim2.new(1, -40, 0, 64),
				Position = UDim2.new(0, 20, 0, 68),
				BackgroundTransparency = 1,
			}, {
				Left = React.createElement(Btn, {
					text = "<",
					size = UDim2.fromOffset(52, 52),
					position = UDim2.new(0, 0, 0.5, 0),
					anchorPoint = Vector2.new(0, 0.5),
					color = COLOR_BG,
					textSize = 22,
					radius = 8,
					onClick = function()
						setSelected(math.max(1, selected - 1))
					end,
				}),

				Count = React.createElement("TextLabel", {
					Text = tostring(selected),
					Size = UDim2.new(1, -120, 1, 0),
					Position = UDim2.new(0, 60, 0, 0),
					BackgroundTransparency = 1,
					TextColor3 = COLOR_TEXT,
					TextSize = 42,
					Font = Enum.Font.GothamBold,
					TextXAlignment = Enum.TextXAlignment.Center,
				}),

				Right = React.createElement(Btn, {
					text = ">",
					size = UDim2.fromOffset(52, 52),
					position = UDim2.new(1, 0, 0.5, 0),
					anchorPoint = Vector2.new(1, 0.5),
					color = COLOR_BG,
					textSize = 22,
					radius = 8,
					onClick = function()
						setSelected(math.min(4, selected + 1))
					end,
				}),
			}),

			Timer = React.createElement("TextLabel", {
				Text = string.format("Party will be closed in %ds", timeLeft),
				Size = UDim2.new(1, 0, 0, 24),
				Position = UDim2.new(0, 0, 0, 144),
				BackgroundTransparency = 1,
				TextColor3 = timerColor,
				TextSize = 14,
				Font = Enum.Font.Gotham,
				TextXAlignment = Enum.TextXAlignment.Center,
			}),

			Create = React.createElement(Btn, {
				text = "CREATE",
				size = UDim2.new(1, -40, 0, 52),
				position = UDim2.new(0, 20, 0, 180),
				color = COLOR_CREATE,
				textSize = 20,
				radius = 12,
				onClick = function()
					props.onSelectPartySize(selected)
				end,
			}),
		}),

		Leave = React.createElement(Btn, {
			text = "LEAVE",
			size = UDim2.fromOffset(200, 52),
			position = UDim2.new(0.5, 0, 1, -28),
			anchorPoint = Vector2.new(0.5, 1),
			color = COLOR_LEAVE,
			textSize = 18,
			radius = 12,
			onClick = function()
				props.onLeaveQueue()
			end,
		}),
	})
end

-- ─── Waiting state ───────────────────────────────────────────────────────────

local function WaitingView(props)
	return React.createElement("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
	}, {
		TopBar = React.createElement("Frame", {
			Size = UDim2.new(1, 0, 0, 64),
			BackgroundColor3 = COLOR_BG,
			BackgroundTransparency = 0.25,
			BorderSizePixel = 0,
		}, {
			Left = React.createElement("TextLabel", {
				Text = "Waiting for players...",
				Size = UDim2.new(0.65, -16, 1, 0),
				Position = UDim2.new(0, 16, 0, 0),
				BackgroundTransparency = 1,
				TextColor3 = COLOR_TEXT,
				TextSize = 20,
				Font = Enum.Font.GothamBold,
				TextXAlignment = Enum.TextXAlignment.Left,
			}),

			Right = React.createElement("TextLabel", {
				Text = (props.queueCount or 0) .. "/" .. (props.partySize or 4),
				Size = UDim2.new(0.35, -16, 1, 0),
				Position = UDim2.new(0.65, 0, 0, 0),
				BackgroundTransparency = 1,
				TextColor3 = COLOR_TEXT,
				TextSize = 24,
				Font = Enum.Font.GothamBold,
				TextXAlignment = Enum.TextXAlignment.Right,
			}),
		}),

		Leave = React.createElement(Btn, {
			text = "LEAVE",
			size = UDim2.fromOffset(200, 52),
			position = UDim2.new(0.5, 0, 1, -28),
			anchorPoint = Vector2.new(0.5, 1),
			color = COLOR_LEAVE,
			textSize = 18,
			radius = 12,
			onClick = function()
				props.onLeaveQueue()
			end,
		}),
	})
end

-- ─── Teleporting state ───────────────────────────────────────────────────────

local function TeleportingView(props)
	local timeLeft, setTimeLeft = React.useState(10)

	useTimer(4, function(_dt)
		if props.teleportEnd then
			setTimeLeft(math.max(0, math.ceil(props.teleportEnd - os.clock())))
		end
	end, { props.teleportEnd })

	React.useEffect(function()
		if props.teleportEnd then
			setTimeLeft(math.max(0, math.ceil(props.teleportEnd - os.clock())))
		end
	end, { props.teleportEnd })

	return React.createElement("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
	}, {
		TopBar = React.createElement("Frame", {
			Size = UDim2.new(1, 0, 0, 64),
			BackgroundColor3 = COLOR_BG,
			BackgroundTransparency = 0.25,
			BorderSizePixel = 0,
		}, {
			Label = React.createElement("TextLabel", {
				Text = string.format("Teleporting in %ds", timeLeft),
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				TextColor3 = COLOR_WARN,
				TextSize = 24,
				Font = Enum.Font.GothamBold,
				TextXAlignment = Enum.TextXAlignment.Center,
			}),
		}),
	})
end

-- ─── Root ─────────────────────────────────────────────────────────────────────

local function TeleporterWidget(props)
	local state = props.state or "idle"
	local onSelectPartySize = props.onSelectPartySize or function() end
	local onLeaveQueue = props.onLeaveQueue or function() end

	if state == "idle" then
		return nil
	elseif state == "selecting" then
		return React.createElement(SelectingView, {
			partySize = props.partySize,
			timerEnd = props.timerEnd,
			onSelectPartySize = onSelectPartySize,
			onLeaveQueue = onLeaveQueue,
		})
	elseif state == "waiting" then
		return React.createElement(WaitingView, {
			partySize = props.partySize,
			queueCount = props.queueCount,
			onLeaveQueue = onLeaveQueue,
		})
	elseif state == "teleporting" then
		return React.createElement(TeleportingView, {
			teleportEnd = props.teleportEnd,
		})
	end

	return nil
end

return TeleporterWidget
