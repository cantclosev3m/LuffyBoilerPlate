--!strict
local TeleporterService = {}

local Players = game:GetService("Players")
local CollectionService = game:GetService("CollectionService")
local TeleportService = game:GetService("TeleportService")

local Shared = game.ReplicatedStorage.Shared
local TeleporterNetwork = require(Shared.TeleporterNetwork)
local PlaceIds = require(game.ReplicatedStorage.Config.PlaceIds)

local PARTY_TIMER = 15
local FILL_TIMER = 20
local READY_DELAY = 3
local MAX_PARTY = 4
local MIN_PARTY = 1

type TeleporterData = {
	id: string,
	part: BasePart,
	insidePart: BasePart?,
	outsidePart: BasePart?,
	queue: { Player },
	partySize: number,
	partySizeChosen: boolean,
	timerEnd: number?,
	readyThread: thread?,
	fillThread: thread?,
}

type TeleporterFolder = Folder & {
	TeleportPad: Part & {
		BillboardGui: BillboardGui,
	},
	Walls: Folder & {
		[string]: Part,
	},
	Inside: BasePart,
	Outside: BasePart,
}

local teleporters: { [string]: TeleporterData } = {}
local playerSlot: { [Player]: string } = {}

-- ─── Helpers ───────────────────────────────────────────────────────────────

local function teleportTo(player: Player, target: BasePart?)
	if not target then
		return
	end
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if hrp then
		hrp.CFrame = target.CFrame + Vector3.new(0, 4, 0)
	end
end

local function setBillboard(data: TeleporterData, top: string, bottom: string)
	local gui = data.part:FindFirstChildOfClass("BillboardGui") :: BillboardGui?
	if not gui then
		return
	end
	local topLabel = gui:FindFirstChild("TopText") :: TextLabel?
	local bottomLabel = gui:FindFirstChild("BottomText") :: TextLabel?
	if topLabel then
		topLabel.Text = top
	end
	if bottomLabel then
		bottomLabel.Text = bottom
	end
end

local function refreshBillboard(data: TeleporterData)
	if data.readyThread or data.fillThread then return end
	if #data.queue == 0 then
		setBillboard(data, "", "")
	elseif not data.partySizeChosen then
		setBillboard(data, "Choosing party size...", "")
	else
		setBillboard(data, "Waiting for players", #data.queue .. "/" .. data.partySize)
	end
end

-- ─── State push ────────────────────────────────────────────────────────────

local function stateForPlayer(player: Player, data: TeleporterData): string
	if data.readyThread then
		return "ready"
	elseif not data.partySizeChosen and data.queue[1] == player then
		return "selecting"
	else
		return "waiting"
	end
end

local function pushToPlayer(player: Player, data: TeleporterData)
	TeleporterNetwork.StateUpdate:Server():Fire(player, {
		state = stateForPlayer(player, data),
		partySize = data.partySize,
		queueCount = #data.queue,
		timerEnd = data.timerEnd,
	})
end

local function pushToAll(data: TeleporterData)
	for _, player in data.queue do
		pushToPlayer(player, data)
	end
end

local function pushIdle(player: Player)
	TeleporterNetwork.StateUpdate:Server():Fire(player, {
		state = "idle",
		partySize = 1,
		queueCount = 0,
		timerEnd = nil,
	})
end

-- ─── Logic ─────────────────────────────────────────────────────────────────

local function doTeleport(data: TeleporterData)
	local players = table.clone(data.queue)

	-- Reserve a private server so the whole party lands together
	local ok, reservationCode = pcall(function()
		return TeleportService:ReserveServer(PlaceIds.Game)
	end)

	if not ok then
		warn("[TeleporterService] ReserveServer failed:", reservationCode)
		data.readyThread = nil
		refreshBillboard(data)
		pushToAll(data)
		return
	end

	-- Clear state before teleporting
	for _, p in players do
		playerSlot[p] = nil
		pushIdle(p)
	end
	data.queue = {}
	data.partySize = MIN_PARTY
	data.partySizeChosen = false
	data.timerEnd = nil
	data.readyThread = nil
	if data.fillThread then
		task.cancel(data.fillThread)
		data.fillThread = nil
	end

	setBillboard(data, "Teleporting!", "")
	task.delay(2, function()
		if #data.queue == 0 then
			setBillboard(data, "", "")
		end
	end)

	local options = Instance.new("TeleportOptions")
	options.ReservedServerAccessCode = reservationCode

	local teleportOk, err = pcall(function()
		TeleportService:TeleportAsync(PlaceIds.Game, players, options)
	end)

	if not teleportOk then
		warn("[TeleporterService] TeleportAsync failed:", err)
	end
end

local function startReadyCountdown(data: TeleporterData)
	if data.readyThread then return end
	if data.fillThread then
		task.cancel(data.fillThread)
		data.fillThread = nil
	end
	pushToAll(data)
	data.readyThread = task.spawn(function()
		local remaining = READY_DELAY
		while remaining > 0 do
			setBillboard(data, "Teleporting in " .. remaining .. "...", #data.queue .. "/" .. data.partySize)
			task.wait(1)
			remaining -= 1
		end
		doTeleport(data)
	end)
end

local function startFillTimer(data: TeleporterData)
	if data.fillThread or data.readyThread then return end
	data.fillThread = task.spawn(function()
		local remaining = FILL_TIMER
		while remaining > 0 do
			setBillboard(data, "Starting in " .. remaining .. "s...", #data.queue .. "/" .. data.partySize)
			task.wait(1)
			remaining -= 1
			if data.readyThread then return end
		end
		data.fillThread = nil
		if not data.readyThread and data.partySizeChosen and #data.queue > 0 then
			startReadyCountdown(data)
		end
	end)
end

local function applyPartySize(data: TeleporterData, size: number)
	data.partySize = math.clamp(size, MIN_PARTY, MAX_PARTY)
	data.partySizeChosen = true
	data.timerEnd = nil
	pushToAll(data)

	if #data.queue >= data.partySize then
		startReadyCountdown(data)
	else
		startFillTimer(data)
	end
end

local function startSelectionTimer(data: TeleporterData)
	local deadline = os.clock() + PARTY_TIMER
	data.timerEnd = deadline
	pushToAll(data)
	refreshBillboard(data)

	task.delay(PARTY_TIMER, function()
		if not data.partySizeChosen and data.timerEnd == deadline and #data.queue > 0 then
			applyPartySize(data, #data.queue)
		end
	end)
end

local function playerEntered(player: Player, id: string)
	local data = teleporters[id]
	if not data or playerSlot[player] or data.readyThread then
		return
	end

	teleportTo(player, data.insidePart)

	playerSlot[player] = id
	table.insert(data.queue, player)

	if #data.queue == 1 then
		startSelectionTimer(data)
	else
		pushToAll(data)
		refreshBillboard(data)
		if data.partySizeChosen and #data.queue >= data.partySize then
			startReadyCountdown(data)
		end
	end
end

local function playerExited(player: Player)
	local id = playerSlot[player]
	if not id then
		return
	end

	local data = teleporters[id]
	if not data or data.readyThread then
		return
	end

	playerSlot[player] = nil
	local idx = table.find(data.queue, player)
	if idx then
		table.remove(data.queue, idx)
	end

	teleportTo(player, data.outsidePart)
	pushIdle(player)

	if #data.queue == 0 then
		data.partySize = MIN_PARTY
		data.partySizeChosen = false
		data.timerEnd = nil
		if data.fillThread then
			task.cancel(data.fillThread)
			data.fillThread = nil
		end
		refreshBillboard(data)
		return
	end

	if idx == 1 and not data.partySizeChosen then
		data.timerEnd = nil
		startSelectionTimer(data)
	else
		pushToAll(data)
		refreshBillboard(data)
	end
end

-- ─── Teleporter creation ────────────────────────────────────────────────────

local function buildTeleporter(folder: Instance)
	local id = folder.Name
	if teleporters[id] then
		return
	end

	local f = folder :: TeleporterFolder
	local data: TeleporterData = {
		id = id,
		part = f.TeleportPad,
		insidePart = folder:FindFirstChild("Inside") :: BasePart?,
		outsidePart = folder:FindFirstChild("Outside") :: BasePart?,
		queue = {},
		partySize = MIN_PARTY,
		partySizeChosen = false,
		timerEnd = nil,
		readyThread = nil,
		fillThread = nil,
	}
	teleporters[id] = data

	local entryDebounce: { [Player]: boolean } = {}

	-- Entry: player steps on the pad → teleport inside and join queue
	f.TeleportPad.Touched:Connect(function(hit)
		local char = hit.Parent
		local player = Players:GetPlayerFromCharacter(char)
		if not player or playerSlot[player] or entryDebounce[player] then
			return
		end
		entryDebounce[player] = true
		playerEntered(player, id)
		task.delay(1, function()
			entryDebounce[player] = nil
		end)
	end)
end

-- ─── Service lifecycle ──────────────────────────────────────────────────────

function TeleporterService.Init()
	TeleporterNetwork.SelectPartySize:Server():On(function(player, size: number)
		local id = playerSlot[player]
		if not id then
			return
		end
		local data = teleporters[id]
		if not data or data.queue[1] ~= player or data.partySizeChosen or data.readyThread then
			return
		end
		applyPartySize(data, size)
	end)

	TeleporterNetwork.LeaveQueue:Server():On(function(player)
		playerExited(player)
	end)

	-- One-way, no reservation needed - unlike doTeleport above (which keeps a party
	-- together via ReserveServer), returning to the Lobby is a solo trip.
	TeleporterNetwork.ReturnToLobby:Server():On(function(player)
		local ok, err = pcall(function()
			TeleportService:TeleportAsync(PlaceIds.Lobby, { player })
		end)
		if not ok then
			warn("[TeleporterService] ReturnToLobby TeleportAsync failed:", err)
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		playerExited(player)
		playerSlot[player] = nil
	end)
end

function TeleporterService.Start()
	for _, folder in CollectionService:GetTagged("TeleportPad") do
		buildTeleporter(folder)
	end
	CollectionService:GetInstanceAddedSignal("TeleportPad"):Connect(buildTeleporter)
end

return TeleporterService
