--!strict
-- Creates the two RemoteEvents used by the debug inspector.
-- Server creates them; client waits for them.
--
-- Message shapes:
--   Server → Client (ToClient):
--     { type = "Open",          entityName: string }
--     { type = "Update",        fields: { DebugField } }
--     { type = "EnterClickMode" }
--     { type = "Error",         message: string }
--
--   Client → Server (ToServer):
--     { type = "Close" }
--     { type = "ClickedEntity", entityName: string }

local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ToClient: RemoteEvent
local ToServer: RemoteEvent

if RunService:IsServer() then
	ToClient = Instance.new("RemoteEvent")
	ToClient.Name = "DebugInspector_ToClient"
	ToClient.Parent = ReplicatedStorage

	ToServer = Instance.new("RemoteEvent")
	ToServer.Name = "DebugInspector_ToServer"
	ToServer.Parent = ReplicatedStorage
else
	ToClient = ReplicatedStorage:WaitForChild("DebugInspector_ToClient") :: RemoteEvent
	ToServer = ReplicatedStorage:WaitForChild("DebugInspector_ToServer") :: RemoteEvent
end

return {
	ToClient = ToClient,
	ToServer = ToServer,
}
