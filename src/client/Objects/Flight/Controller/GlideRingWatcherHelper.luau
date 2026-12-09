--!strict
--!native
--!optimize 2

-- Services --
const Workspace = game:GetService("Workspace") :: Workspace

-- Libraries --
const GlideTypesHelper = require(script.Parent.GlideTypesHelper)

-- Variables --
local RingFolder: Instance? = nil

-- Tables --
const RingVisuals = {} :: { [Instance]: GlideTypesHelper.RingVisual }
local RingFolderConnections = {} :: { RBXScriptConnection }
const GlideRingWatcherHelper = {
	RingVisuals = RingVisuals,
}

-- Local Functions --
const function UnwatchRing(RingModel: Instance)
	const Entry = RingVisuals[RingModel]
	if not Entry then
		return
	end
	RingVisuals[RingModel] = nil
	for _, Connection: RBXScriptConnection in Entry.connections do
		Connection:Disconnect()
	end
	if Entry.identityConnection then
		Entry.identityConnection:Disconnect()
	end
end

const function WatchRing(RingModel: Instance)
	if RingVisuals[RingModel] then
		return
	end
	const Entry: GlideTypesHelper.RingVisual = {
		root = nil,
		base = nil,
		id = nil,
		queued = false,
		connections = {},
		identityConnection = nil,
	}
	RingVisuals[RingModel] = Entry

	local Refresh: () -> ()
	Refresh = function()
		Entry.queued = false
		if RingVisuals[RingModel] ~= Entry or RingModel.Parent ~= RingFolder then
			return
		end
		const RootInst = RingModel:FindFirstChild("RingRoot")
		const BaseInst = RingModel:FindFirstChild("YellowBase", true)
		const NextRoot = if RootInst and RootInst:IsA("BasePart") then RootInst else nil
		Entry.base = if BaseInst and BaseInst:IsA("BasePart") then BaseInst else nil
		if Entry.root ~= NextRoot then
			if Entry.identityConnection then
				Entry.identityConnection:Disconnect()
			end
			Entry.root = NextRoot
			Entry.identityConnection = if NextRoot
				then NextRoot:GetAttributeChangedSignal("RingId"):Connect(Refresh)
				else nil
		end
		const RingId = if NextRoot then NextRoot:GetAttribute("RingId") else nil
		Entry.id = if type(RingId) == "string" and RingId ~= "" then RingId else nil
	end

	const function QueueRefresh()
		if not Entry.queued then
			Entry.queued = true
			task.defer(Refresh)
		end
	end

	Entry.connections = {
		RingModel.DescendantAdded:Connect(QueueRefresh),
		RingModel.DescendantRemoving:Connect(QueueRefresh),
	}
	Refresh()
end

const function WatchRingFolder(TargetFolder: Instance?)
	if RingFolder == TargetFolder then
		return
	end
	for _, Connection: RBXScriptConnection in RingFolderConnections do
		Connection:Disconnect()
	end
	table.clear(RingFolderConnections)
	for RingModel: Instance in RingVisuals do
		UnwatchRing(RingModel)
	end
	RingFolder = TargetFolder
	if TargetFolder then
		RingFolderConnections = {
			TargetFolder.ChildAdded:Connect(WatchRing),
			TargetFolder.ChildRemoved:Connect(UnwatchRing),
		}
		for _, RingModel: Instance in TargetFolder:GetChildren() do
			WatchRing(RingModel)
		end
	end
end

-- Functions --
-- ============================================================================
-- 1. SPAWNED RINGS FOLDER WATCHER
-- ============================================================================

--[=[
	Starts watching Workspace.SpawnedRings for ring models and returns a teardown callback.
	@return () -> () -- Cleanup callback disconnecting all ring folder listeners.
]=]
function GlideRingWatcherHelper.MountWatcher(): () -> ()
	const AddedConn = Workspace.ChildAdded:Connect(function(Child: Instance)
		if Child.Name == "SpawnedRings" then
			WatchRingFolder(Child)
		end
	end)
	const RemovedConn = Workspace.ChildRemoved:Connect(function(Child: Instance)
		if Child == RingFolder then
			WatchRingFolder(Workspace:FindFirstChild("SpawnedRings"))
		end
	end)
	WatchRingFolder(Workspace:FindFirstChild("SpawnedRings"))

	return function()
		AddedConn:Disconnect()
		RemovedConn:Disconnect()
		WatchRingFolder(nil)
	end
end

return GlideRingWatcherHelper
