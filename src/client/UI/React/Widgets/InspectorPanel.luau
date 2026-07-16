--!strict
local ReplicatedFirst = game:GetService("ReplicatedFirst")
local UI = ReplicatedFirst.UI
local React = require(UI.React.Common.React)

local e = React.createElement

export type DebugField = {
	Name: string,
	Value: string,
	Category: string?,
	UpdateMode: string?,
}

export type Props = {
	entityName: string,
	fields: { DebugField },
	onClose: () -> (),
	initialPosition: UDim2?,
}

local PANEL_W = 300
local PANEL_H = 420
local TITLE_H = 32
local ROW_H = 22
local HEADER_H = 24
local PAD = 8

local COLORS = {
	bg = Color3.fromHex("1a1a2e"),
	title = Color3.fromHex("16213e"),
	header = Color3.fromHex("0f3460"),
	row = Color3.fromHex("1a1a2e"),
	rowAlt = Color3.fromHex("1f1f38"),
	text = Color3.fromHex("e0e0e0"),
	label = Color3.fromHex("a0a0c0"),
	accent = Color3.fromHex("e94560"),
}

local function FieldRow(props: { field: DebugField, index: number })
	local bg = props.index % 2 == 0 and COLORS.row or COLORS.rowAlt
	return e("Frame", {
		Size = UDim2.new(1, 0, 0, ROW_H),
		BackgroundColor3 = bg,
		BorderSizePixel = 0,
	}, {
		Label = e("TextLabel", {
			Size = UDim2.new(0.45, -PAD, 1, 0),
			Position = UDim2.fromOffset(PAD, 0),
			BackgroundTransparency = 1,
			Text = props.field.Name,
			TextColor3 = COLORS.label,
			TextSize = 13,
			Font = Enum.Font.Gotham,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
		}),
		Value = e("TextLabel", {
			Size = UDim2.new(0.55, -PAD, 1, 0),
			Position = UDim2.fromScale(0.45, 0),
			BackgroundTransparency = 1,
			Text = props.field.Value,
			TextColor3 = COLORS.text,
			TextSize = 13,
			Font = Enum.Font.GothamBold,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
		}),
	})
end

local function CategorySection(props: { category: string, fields: { DebugField }, startIndex: number })
	local children: { [string]: any } = {
		Layout = e("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder }),
		Header = e("Frame", {
			Size = UDim2.new(1, 0, 0, HEADER_H),
			BackgroundColor3 = COLORS.header,
			BorderSizePixel = 0,
			LayoutOrder = 0,
		}, {
			Label = e("TextLabel", {
				Size = UDim2.new(1, -PAD * 2, 1, 0),
				Position = UDim2.fromOffset(PAD * 2, 0),
				BackgroundTransparency = 1,
				Text = string.upper(props.category),
				TextColor3 = COLORS.text,
				TextSize = 11,
				Font = Enum.Font.GothamBold,
				TextXAlignment = Enum.TextXAlignment.Left,
			}),
		}),
	}

	local rowIndex = 0
	for _, field in ipairs(props.fields) do
		rowIndex += 1
		children["Row_" .. rowIndex] = e(FieldRow, {
			field = field,
			index = props.startIndex + rowIndex,
		})
	end

	local totalH = HEADER_H + #props.fields * ROW_H

	return e("Frame", {
		Size = UDim2.new(1, 0, 0, totalH),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
	}, children)
end

local function InspectorPanel(props: Props)
	if not props.fields or not props.entityName then return nil :: any end
	local position, setPosition = React.useState(props.initialPosition or UDim2.fromOffset(40, 80))
	local dragging, setDragging = React.useState(false)
	local dragOffset = React.useRef(Vector2.new())

	local categoryOrder: { string } = {}
	local grouped: { [string]: { DebugField } } = {}
	for _, field in ipairs(props.fields) do
		local cat = field.Category or "General"
		if not grouped[cat] then
			grouped[cat] = {}
			table.insert(categoryOrder, cat)
		end
		table.insert(grouped[cat], field)
	end

	local sections: { [string]: any } = {
		Layout = e("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder }),
	}
	local rowOffset = 0
	for i, cat in ipairs(categoryOrder) do
		local fields = grouped[cat]
		sections["Section_" .. cat] = e(CategorySection, {
			category = cat,
			fields = fields,
			startIndex = rowOffset,
			LayoutOrder = i,
		})
		rowOffset += #fields
	end

	local contentH = 0
	for _, cat in ipairs(categoryOrder) do
		contentH += HEADER_H + #grouped[cat] * ROW_H
	end

	return e("Frame", {
		Position = position,
		Size = UDim2.fromOffset(PANEL_W, PANEL_H),
		BackgroundColor3 = COLORS.bg,
		BorderSizePixel = 0,
		ZIndex = 100,
		ClipsDescendants = true,
	}, {
		Corner = e("UICorner", { CornerRadius = UDim.new(0, 8) }),

		TitleBar = e("Frame", {
			Size = UDim2.new(1, 0, 0, TITLE_H),
			BackgroundColor3 = COLORS.title,
			BorderSizePixel = 0,
			ZIndex = 101,
			[React.Event.InputBegan] = function(_, input: InputObject)
				if input.UserInputType == Enum.UserInputType.MouseButton1 then
					setDragging(true)
					dragOffset.current = Vector2.new(
						input.Position.X - position.X.Offset,
						input.Position.Y - position.Y.Offset
					)
				end
			end,
			[React.Event.InputEnded] = function(_, input: InputObject)
				if input.UserInputType == Enum.UserInputType.MouseButton1 then
					setDragging(false)
				end
			end,
			[React.Event.InputChanged] = function(_, input: InputObject)
				if dragging and input.UserInputType == Enum.UserInputType.MouseMovement then
					setPosition(UDim2.fromOffset(
						input.Position.X - dragOffset.current.X,
						input.Position.Y - dragOffset.current.Y
					))
				end
			end,
		}, {
			Corner = e("UICorner", { CornerRadius = UDim.new(0, 8) }),
			Title = e("TextLabel", {
				Size = UDim2.new(1, -TITLE_H - PAD, 1, 0),
				Position = UDim2.fromOffset(PAD * 2, 0),
				BackgroundTransparency = 1,
				Text = props.entityName,
				TextColor3 = COLORS.text,
				TextSize = 14,
				Font = Enum.Font.GothamBold,
				TextXAlignment = Enum.TextXAlignment.Left,
			}),
			CloseBtn = e("TextButton", {
				Size = UDim2.fromOffset(TITLE_H, TITLE_H),
				Position = UDim2.new(1, -TITLE_H, 0, 0),
				BackgroundColor3 = COLORS.accent,
				BorderSizePixel = 0,
				Text = "x",
				TextColor3 = Color3.new(1, 1, 1),
				TextSize = 14,
				Font = Enum.Font.GothamBold,
				[React.Event.Activated] = props.onClose,
			}, {
				Corner = e("UICorner", { CornerRadius = UDim.new(0, 4) }),
			}),
		}),

		Scroll = e("ScrollingFrame", {
			Position = UDim2.fromOffset(0, TITLE_H),
			Size = UDim2.new(1, 0, 1, -TITLE_H),
			CanvasSize = UDim2.fromOffset(0, contentH),
			ScrollBarThickness = 4,
			ScrollBarImageColor3 = COLORS.accent,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
		}, sections),
	})
end

return InspectorPanel
