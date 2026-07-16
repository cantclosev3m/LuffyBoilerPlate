local TeleporterController = {}

local Players = game:GetService("Players")
local ReplicatedFirst = game:GetService("ReplicatedFirst")

-- Match UIController's access pattern exactly
local UI = ReplicatedFirst.UI
local Common = UI.React.Common
local Shared = game.ReplicatedStorage.Shared

local React = require(Common.React)
local ReactRoblox = require(Common.ReactRoblox)
local RootState = require(Common.RootState)
local TeleporterNetwork = require(Shared.TeleporterNetwork)
local TeleporterWidget = require(UI.React.Widgets.TeleporterWidget)

export type TeleporterState = {
	state: "idle" | "selecting" | "waiting" | "teleporting",
	partySize: number,
	queueCount: number,
	timerEnd: number?,
	teleportEnd: number?,
}

local IDLE: TeleporterState = {
	state = "idle",
	partySize = 4,
	queueCount = 0,
	timerEnd = nil,
	teleportEnd = nil,
}

-- Simple pub/sub so WidgetBridge can react to server state pushes without
-- needing React.createBinding (which has no public :subscribe in react-lua 17)
local currentState: TeleporterState = IDLE
local listeners: { [number]: (TeleporterState) -> () } = {}
local nextId = 0

local function subscribe(cb: (TeleporterState) -> ()): () -> ()
	nextId += 1
	local id = nextId
	listeners[id] = cb
	return function()
		listeners[id] = nil
	end
end

local function pushState(s: TeleporterState)
	currentState = s
	for _, cb in listeners do
		cb(s)
	end
end

local function selectPartySize(size: number)
	TeleporterNetwork.SelectPartySize:Client():Fire(size)
end

local function leaveQueue()
	TeleporterNetwork.LeaveQueue:Client():Fire()
end

-- Module-level so React sees a stable component identity across re-renders
local function WidgetBridge()
	local s, setS = React.useState(currentState)

	React.useEffect(function()
		setS(currentState)
		return subscribe(setS)
	end, {})

	return React.createElement(TeleporterWidget, {
		state = s.state,
		partySize = s.partySize,
		queueCount = s.queueCount,
		timerEnd = s.timerEnd,
		teleportEnd = s.teleportEnd,
		onSelectPartySize = selectPartySize,
		onLeaveQueue = leaveQueue,
	})
end

function TeleporterController.Init()
	TeleporterNetwork.StateUpdate:Client():On(function(data: any)
		pushState({
			state = data.state or "idle",
			partySize = data.partySize or 4,
			queueCount = data.queueCount or 0,
			timerEnd = data.timerEnd,
			teleportEnd = data.teleportEnd,
		})
	end)
end

function TeleporterController.Start()
	local player = Players.LocalPlayer
	local playerGui = player:WaitForChild("PlayerGui")
	local rootRef = React.createRef()
	local dummy = Instance.new("Folder")
	local root = ReactRoblox.createRoot(dummy)

	local gui = React.createElement("ScreenGui", {
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 500,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		ref = rootRef,
	}, {
		_root = React.createElement(RootState.Driver, { Root = rootRef }, {
			Widget = React.createElement(WidgetBridge),
		}),
	})

	root:render(ReactRoblox.createPortal({ TeleporterUI = gui }, playerGui))
end

return TeleporterController
