--!strict
-- Public API for the UI Juice system. UIJuiceController.luau does the CollectionService
-- discovery/wiring; this module is the extensibility surface (Register*) plus the popup
-- state singleton other code can subscribe to or drive imperatively.
--
-- Per-popup behavior: drop a ModuleScript named after a popup Instance under a sibling
-- "Popups" folder (src/client/UI/Juice/Popups/<PopupName>.luau) and it takes over that
-- popup entirely - own tweening, own Open/Close, own game logic - matching the reference's
-- per-popup module pattern (`.new(guiObject)` returning something with `.IsOpen`,
-- `:Open()`, `:Close()`). Popups with no matching module fall back to the generic
-- Popup.luau (SlidePop by default, or whatever its PopupAnimation attribute names).
--
-- GAME STATE STAYS OUT OF THIS FOLDER. A popup module (and a ClickBehavior def) must never
-- fire a RemoteEvent/RemoteFunction or touch a DataStore directly - that's exactly what the
-- reference's DailyRewardsPopup got wrong (it called DailyRewardRemote:FireAsync(...) from
-- inside the popup itself). This codebase already has the right split, just look at
-- TeleporterController/TeleporterWidget: the Controller owns all state + networking and
-- pushes data into the (dumb) UI; the UI only calls back out through callbacks the
-- Controller gave it. Do the same here - a feature's Controller (e.g. a future
-- ShopController) should require Juice, call Juice.GetPopupHandler("ShopMenuUI") once the
-- popup exists, and call whatever refresh-style method that handler exposes whenever state
-- changes. The popup module itself should have zero knowledge of Remotes, Services, or
-- DataStores - only Open/Close animation plus rendering whatever data it's handed.
local Sounds = require(script.Sounds)
local HoverAnimations = require(script.HoverAnimations)
local ClickAnimations = require(script.ClickAnimations)
local ClickBehaviors = require(script.ClickBehaviors)
local PopupModule = require(script.Popup)
local Blur = require(script.Blur)
local Camera = require(script.Camera)
local Config = require(script.Config)

local Juice = {}

Juice.RegisterHoverAnimation = HoverAnimations.Register
Juice.RegisterClickAnimation = ClickAnimations.Register
Juice.RegisterClickBehavior = ClickBehaviors.Register
Juice.RegisterPopupAnimation = PopupModule.Register
Juice.RegisterSound = Sounds.Register

export type PopupHandler = {
	IsOpen: boolean,
	Open: (self: PopupHandler) -> (),
	Close: (self: PopupHandler) -> (),
	[any]: any,
}

type PopupEntry = {
	Instance: GuiObject,
	Handler: PopupHandler,
}

local popupsFolder = script:FindFirstChild("Popups")

local popups: { [string]: PopupEntry } = {}
local openName: string? = nil
local listeners: { [number]: (string?) -> () } = {}
local nextListenerId = 0

local function notify()
	for _, cb in listeners do
		cb(openName)
	end
end

function Juice.Subscribe(cb: (string?) -> ()): () -> ()
	nextListenerId += 1
	local id = nextListenerId
	listeners[id] = cb
	return function()
		listeners[id] = nil
	end
end

function Juice.GetOpenPopup(): string?
	return openName
end

function Juice.IsPopupOpen(name: string): boolean
	return openName == name
end

-- Lets a Controller that owns some feature's state reach into a popup's handler (e.g. to
-- call a custom :Refresh(data) it exposes) without the popup module ever needing to know
-- the Controller, or any Remote, exists. Returns nil until the popup Instance has actually
-- been tagged UIPopup and discovered by UIJuiceController.
function Juice.GetPopupHandler(name: string): PopupHandler?
	local entry = popups[name]
	return entry and entry.Handler
end

-- Raw Instance access for cases like SelectTab (jumping straight to a tab inside the popup
-- that a button just opened) that need the actual GuiObject, not just its handler.
function Juice.GetPopupInstance(name: string): GuiObject?
	local entry = popups[name]
	return entry and entry.Instance
end

local function createHandler(instance: GuiObject): PopupHandler
	local customModule = popupsFolder and popupsFolder:FindFirstChild(instance.Name)

	if customModule and customModule:IsA("ModuleScript") then
		local ok, handlerOrErr = pcall(function()
			return (require(customModule) :: any).new(instance)
		end)

		if ok then
			return handlerOrErr :: PopupHandler
		end

		warn(`[Juice] Custom popup module for "{instance.Name}" errored, falling back to the generic popup: {handlerOrErr}`)
	end

	return (PopupModule.Class.new(instance) :: any) :: PopupHandler
end

function Juice.RegisterPopupInstance(instance: GuiObject): PopupHandler
	local existing = popups[instance.Name]
	if existing and existing.Instance == instance then
		return existing.Handler
	end

	local handler = createHandler(instance)
	popups[instance.Name] = { Instance = instance, Handler = handler }
	return handler
end

function Juice.UnregisterPopupInstance(instance: GuiObject)
	local existing = popups[instance.Name]
	if not existing or existing.Instance ~= instance then
		return
	end

	popups[instance.Name] = nil

	if openName == instance.Name then
		openName = nil
		Blur.SetActive(false)
		Camera.SetActive(false)
		notify()
	end
end

local function setOpen(name: string?)
	if openName == name then
		return
	end

	local previousEntry = openName and popups[openName]
	if previousEntry then
		previousEntry.Handler:Close()
	end

	openName = name

	local nextEntry = name and popups[name]
	if nextEntry then
		nextEntry.Handler:Open()
		local noBlur = nextEntry.Instance:GetAttribute(Config.Attributes.NoBlur) == true
		local noCameraZoom = nextEntry.Instance:GetAttribute(Config.Attributes.NoCameraZoom) == true
		Blur.SetActive(not noBlur)
		Camera.SetActive(not noCameraZoom)
	else
		Blur.SetActive(false)
		Camera.SetActive(false)
	end

	notify()
end

function Juice.OpenPopup(name: string)
	setOpen(name)
end

function Juice.ClosePopup(name: string)
	if openName == name then
		setOpen(nil)
	end
end

function Juice.CloseAllPopups()
	setOpen(nil)
end

function Juice.TogglePopup(name: string)
	if openName == name then
		setOpen(nil)
	else
		setOpen(name)
	end
end

return Juice
