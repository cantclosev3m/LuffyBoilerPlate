--!strict
-- XRaySync — clones character Models into a WorldModel for viewport rendering.
-- Parts are made invisible; a Highlight drives the xray visual.
-- Motor6D transforms are mirrored each RenderStepped so animations play through.
local RunService = game:GetService("RunService")

-- If a tagged Model has an "XRayRig" string attribute, that rig is cloned from
-- Resources/XRayRigs instead of the source model. The rig must share the same
-- Motor6D names and HumanoidRootPart as the source.
local XRAY_RIGS: Instance? = nil
do
	local resources = game.ReplicatedStorage:FindFirstChild("Resources")
	if resources then
		XRAY_RIGS = resources:FindFirstChild("XRayRigs")
	end
end

local XRaySync = {}
XRaySync.__index = XRaySync

export type Config = {
	fillColor: Color3,
	fillTransparency: number,
	outlineColor: Color3,
	outlineTransparency: number,
}

export type XRaySync = typeof(setmetatable(
	{} :: {
		_worldModel: WorldModel,
		_config: Config,
		_entries: { [Model]: { clone: Model, srcMotors: { [string]: Motor6D }, cloneMotors: { [string]: Motor6D } } },
		_renderConn: RBXScriptConnection?,
	},
	XRaySync
))

local DEFAULT_CONFIG: Config = {
	fillColor = Color3.fromRGB(100, 255, 80),
	fillTransparency = 0.4,
	outlineColor = Color3.fromRGB(100, 255, 80),
	outlineTransparency = 0,
}

local function getMotors(model: Model): { [string]: Motor6D }
	local motors: { [string]: Motor6D } = {}
	for _, desc in model:GetDescendants() do
		if desc:IsA("Motor6D") then
			motors[desc.Name] = desc
		end
	end
	return motors
end

local function resolveTemplate(source: Model): Model
	local rigName = source:GetAttribute("XRayRig")
	if rigName and XRAY_RIGS then
		local rig = XRAY_RIGS:FindFirstChild(rigName :: string) :: Model?
		if rig then
			return rig
		end
	end
	return source
end

-- Snaps part to attachPoint and welds them together so the item follows rig animation.
local function weldAndSnap(part: BasePart, attachPoint: BasePart)
	part.CFrame = attachPoint.CFrame
	local weld = Instance.new("Weld")
	weld.Part0 = attachPoint
	weld.Part1 = part
	weld.C0 = CFrame.new()
	weld.C1 = CFrame.new()
	weld.Parent = attachPoint
end

-- Finds a named attach point on the rig — checks direct children first,
-- then one level of subfolders (e.g. a WeldPoints folder).
local function findAttachPoint(rig: Model, name: string): BasePart?
	local direct = rig:FindFirstChild(name)
	if direct and direct:IsA("BasePart") then
		return direct
	end
	for _, child in rig:GetChildren() do
		if child:IsA("Folder") or child:IsA("Model") then
			local nested = child:FindFirstChild(name)
			if nested and nested:IsA("BasePart") then
				return nested :: BasePart
			end
		end
	end
	return nil
end

-- Clones each Model in source.XrayVisible, welds its Middle to the named attach
-- point on the rig, and reveals all non-Middle parts.
local function mountXrayVisible(source: Model, rig: Model)
	local xrayVisible = source:FindFirstChild("XrayVisible")
	if not xrayVisible then return end

	local existingSlot = rig:FindFirstChild("XrayVisible")
	local rigSlot: Instance = if existingSlot then existingSlot else Instance.new("Folder")
	if not existingSlot then
		rigSlot.Name = "XrayVisible"
		rigSlot.Parent = rig
	end

	for _, item in xrayVisible:GetChildren() do
		if not item:IsA("Model") then continue end

		local weldTo = item:FindFirstChild("WeldTo") :: StringValue?
		if not weldTo then continue end

		local attachPoint = findAttachPoint(rig, weldTo.Value)
		if not attachPoint then continue end

		local cloned = item:Clone()
		cloned.Parent = rigSlot

		local middle = cloned:FindFirstChild("Middle") :: BasePart?
		if middle then
			weldAndSnap(middle, attachPoint)
		end

		for _, desc in cloned:GetDescendants() do
			if desc:IsA("BasePart") and desc.Name ~= "Middle" then
				desc.Transparency = 0
				desc.CastShadow = false
			end
		end
	end
end

local function stripClone(clone: Model)
	for _, desc in clone:GetDescendants() do
		if desc:IsA("BaseScript") then
			desc:Destroy()
		end
	end
	local humanoid = clone:FindFirstChildOfClass("Humanoid")
	if humanoid then
		local animator = humanoid:FindFirstChildOfClass("Animator")
		if animator then
			for _, track in animator:GetPlayingAnimationTracks() do
				track:Stop(0)
			end
		end
	end
end

local function styleCloneParts(clone: Model, color: Color3)
	for _, desc in clone:GetDescendants() do
		if desc:IsA("BasePart") then
			desc.Color = color
			desc.Material = Enum.Material.Neon
			desc.Transparency = 0.4
			desc.CastShadow = false
		elseif desc:IsA("Decal") or desc:IsA("SpecialMesh") then
			if desc:IsA("Decal") then
				desc.Transparency = 1
			end
		end
	end
end

local function buildClone(source: Model, config: Config): Model?
	if not source:FindFirstChild("HumanoidRootPart") then return nil end

	local clone = resolveTemplate(source):Clone()
	stripClone(clone)
	styleCloneParts(clone, config.fillColor)

	if source:FindFirstChild("XrayVisible") then
		-- Show only the items from XrayVisible, welded to the rig's attach points.
		-- No body Highlight — only the mounted items are visible.
		mountXrayVisible(source, clone)
	end

	return clone
end

function XRaySync.new(viewport: ViewportFrame, config: Config?): XRaySync
	local existing = viewport:FindFirstChildOfClass("WorldModel")
	local worldModel: WorldModel
	if existing then
		worldModel = existing
	else
		local newModel = Instance.new("WorldModel")
		newModel.Parent = viewport
		worldModel = newModel
	end

	return setmetatable({
		_worldModel = worldModel :: WorldModel,
		_config = config or DEFAULT_CONFIG,
		_entries = {},
		_renderConn = nil,
	}, XRaySync) :: XRaySync
end

function XRaySync.Add(self: XRaySync, source: Model)
	if self._entries[source] then return end

	local clone = buildClone(source, self._config)
	if not clone then return end

	clone.Parent = self._worldModel

	local hrp = clone:FindFirstChild("HumanoidRootPart") :: BasePart?
	local cam = self._worldModel.Parent :: ViewportFrame
	if hrp and cam.CurrentCamera then
		cam.CurrentCamera.CFrame = hrp.CFrame * CFrame.new(0, 2, 6) * CFrame.Angles(0, math.pi, 0)
	end

	self._entries[source] = {
		clone = clone,
		srcMotors = getMotors(source),
		cloneMotors = getMotors(clone),
	}

	if not self._renderConn then
		self._renderConn = RunService.RenderStepped:Connect(function()
			self:_sync()
		end)
	end
end

function XRaySync.Remove(self: XRaySync, source: Model)
	local entry = self._entries[source]
	if not entry then return end
	entry.clone:Destroy()
	self._entries[source] = nil

	if next(self._entries) == nil and self._renderConn then
		self._renderConn:Disconnect()
		self._renderConn = nil
	end
end

function XRaySync.Clear(self: XRaySync)
	for _, entry in self._entries do
		entry.clone:Destroy()
	end
	table.clear(self._entries)

	if self._renderConn then
		self._renderConn:Disconnect()
		self._renderConn = nil
	end
end

function XRaySync._sync(self: XRaySync)
	local dead: { Model } = {}

	for source, entry in self._entries do
		if not source.Parent then
			table.insert(dead, source)
			continue
		end

		local srcHRP = source:FindFirstChild("HumanoidRootPart") :: BasePart?
		local cloneHRP = entry.clone:FindFirstChild("HumanoidRootPart") :: BasePart?
		if srcHRP and cloneHRP then
			cloneHRP.CFrame = srcHRP.CFrame
		end

		for name, srcMotor in entry.srcMotors do
			local cloneMotor = entry.cloneMotors[name]
			if cloneMotor then
				cloneMotor.Transform = srcMotor.Transform
			end
		end
	end

	for _, source in dead do
		self:Remove(source)
	end
end

function XRaySync.Destroy(self: XRaySync)
	self:Clear()
end

return XRaySync
