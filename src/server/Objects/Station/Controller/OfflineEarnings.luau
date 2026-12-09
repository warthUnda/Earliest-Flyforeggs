--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const NetworkController = SharedFolder:WaitForChild("Utilities"):WaitForChild("Network"):WaitForChild("Controller") :: Folder
const ObjectsFolder = script.Parent.Parent.Parent :: Folder
const ProgressionControllerFolder = ObjectsFolder:WaitForChild("Progression"):WaitForChild("Controller") :: Folder

-- Libraries --
const StationNetwork = require(NetworkController:WaitForChild("StationNetwork"))
const Berths = require(script.Parent:WaitForChild("Berths"))
const BossProgress = require(ProgressionControllerFolder:WaitForChild("BossProgress"))

-- Configs --
const POLL_INTERVAL = 0.1
const RETRY_WINDOW_SECONDS = 1

-- Variables --
local RelativePivot: CFrame? = nil
local RelativeBounds: CFrame? = nil
local BoundsSize: Vector3? = nil
local IsStarted = false

-- Tables --
const CharacterConnections = {} :: { [Player]: RBXScriptConnection }
const RequestedUntilByPlayer = {} :: { [Player]: number }
const OfflineEarnings = {}

-- Functions --
-- ============================================================================
-- 1. OFFLINE EARNINGS BOUNDS PUBLICATION & PICKUP CLAIM
-- ============================================================================

const function PublishBoundsFor(TargetPlayer: Player)
	const BerthNumber = Berths.berthOf(TargetPlayer)
	const WorldRecord = if BerthNumber then Berths.worldOf(BerthNumber) else nil
	if WorldRecord and RelativePivot and RelativeBounds and BoundsSize then
		TargetPlayer:SetAttribute("OfflineEarningsCFrame", WorldRecord.plate.CFrame * RelativePivot)
		TargetPlayer:SetAttribute("OfflineEarningsBounds", WorldRecord.plate.CFrame * RelativeBounds)
		TargetPlayer:SetAttribute("OfflineEarningsSize", BoundsSize)
	end
end

--[=[
	Validates player overlap with their station's offline earnings pickup bounds and claims accrued coins.
	@param TargetPlayer Player -- Player attempting to collect offline earnings.
	@return number -- Claimed coin amount (`0` when ineligible or out of bounds).
]=]
function OfflineEarnings.claim(TargetPlayer: Player): number
	const BerthNumber = Berths.berthOf(TargetPlayer)
	const WorldRecord = if BerthNumber then Berths.worldOf(BerthNumber) else nil
	const Character = TargetPlayer.Character
	const Humanoid = if Character then Character:FindFirstChildOfClass("Humanoid") else nil
	const RootPart = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
	if
		TargetPlayer.Parent ~= Players
		or not WorldRecord
		or not WorldRecord.plate:IsDescendantOf(Workspace)
		or not RelativeBounds
		or not BoundsSize
		or not Character
		or not Character:IsDescendantOf(Workspace)
		or not Humanoid
		or Humanoid.Health <= 0
		or not RootPart
		or not RootPart:IsA("BasePart")
	then
		return 0
	end

	const WorldBoundsFrame = WorldRecord.plate.CFrame * RelativeBounds
	const LocalPos = WorldBoundsFrame:PointToObjectSpace(RootPart.Position)
	if
		math.abs(LocalPos.X) > BoundsSize.X * 0.5 + 2
		or math.abs(LocalPos.Y) > BoundsSize.Y * 0.5 + 4
		or math.abs(LocalPos.Z) > BoundsSize.Z * 0.5 + 2
	then
		return 0
	end
	return BossProgress.claimOfflineEarnings(TargetPlayer)
end

const function WatchPlayer(TargetPlayer: Player)
	CharacterConnections[TargetPlayer] = TargetPlayer.CharacterAdded:Connect(function()
		PublishBoundsFor(TargetPlayer)
	end)
	PublishBoundsFor(TargetPlayer)
end

--[=[
	Archives the authored Offline Earnings pickup template to ReplicatedStorage and starts pickup polling.
]=]
function OfflineEarnings.start()
	if IsStarted then
		return
	end
	IsStarted = true

	const FirstWorld = Berths.worldOf(1)
	const SourceModel = Workspace:FindFirstChild("Offline Earnings")
		or ReplicatedStorage:FindFirstChild("OfflineEarningsTemplate")
	if not FirstWorld or not SourceModel or not SourceModel:IsA("Model") then
		warn("[OfflineEarnings] Authored Offline Earnings model is missing; pickup remains disabled")
		return
	end

	const BoundingFrame: CFrame, BoundingSize: Vector3 = SourceModel:GetBoundingBox()
	const StoredAnchor = SourceModel:GetAttribute("StationRelativePivot")
	const StationPivot = if typeof(StoredAnchor) == "CFrame"
		then StoredAnchor
		else FirstWorld.plate.CFrame:ToObjectSpace(SourceModel:GetPivot())

	SourceModel:SetAttribute("StationRelativePivot", StationPivot)
	RelativePivot = StationPivot
	RelativeBounds = StationPivot * SourceModel:GetPivot():ToObjectSpace(BoundingFrame)
	BoundsSize = BoundingSize

	for _, Descendant: Instance in ipairs(SourceModel:GetDescendants()) do
		if Descendant:IsA("BasePart") then
			Descendant.Anchored = true
			Descendant.CanCollide = false
			Descendant.CanTouch = false
			Descendant.CanQuery = false
		end
	end

	SourceModel.Name = "OfflineEarningsTemplate"
	SourceModel:SetAttribute("FlightWarmupDescendantCount", #SourceModel:GetDescendants())
	SourceModel.Parent = ReplicatedStorage

	StationNetwork.packets.OfflineEarningsRequest.listen(function(_Payload: nil, TargetPlayer: Player?)
		if not TargetPlayer or RequestedUntilByPlayer[TargetPlayer] then
			return
		end
		const ClaimedAmount = OfflineEarnings.claim(TargetPlayer)
		if ClaimedAmount > 0 then
			StationNetwork.packets.OfflineEarningsGranted.sendTo(ClaimedAmount, TargetPlayer)
		else
			RequestedUntilByPlayer[TargetPlayer] = os.clock() + RETRY_WINDOW_SECONDS
		end
	end)

	local PollElapsed = 0
	RunService.Heartbeat:Connect(function(DeltaTime: number)
		PollElapsed += DeltaTime
		if PollElapsed < POLL_INTERVAL then
			return
		end
		PollElapsed = 0

		for _, TargetPlayer: Player in ipairs(Players:GetPlayers()) do
			const PendingEarnings = TargetPlayer:GetAttribute("OfflineEarnings")
			if type(PendingEarnings) == "number" and PendingEarnings > 0 then
				const ClaimedAmount = OfflineEarnings.claim(TargetPlayer)
				if ClaimedAmount > 0 then
					RequestedUntilByPlayer[TargetPlayer] = nil
					StationNetwork.packets.OfflineEarningsGranted.sendTo(ClaimedAmount, TargetPlayer)
				end
			end
			const RetryDeadline = RequestedUntilByPlayer[TargetPlayer]
			if RetryDeadline and os.clock() >= RetryDeadline then
				RequestedUntilByPlayer[TargetPlayer] = nil
				StationNetwork.packets.OfflineEarningsGranted.sendTo(0, TargetPlayer)
			end
		end
	end)

	Players.PlayerAdded:Connect(WatchPlayer)
	Players.PlayerRemoving:Connect(function(LeavingPlayer: Player)
		const ExistingConnection = CharacterConnections[LeavingPlayer]
		if ExistingConnection then
			ExistingConnection:Disconnect()
		end
		CharacterConnections[LeavingPlayer] = nil
		RequestedUntilByPlayer[LeavingPlayer] = nil
	end)

	for _, PresentPlayer: Player in ipairs(Players:GetPlayers()) do
		WatchPlayer(PresentPlayer)
	end
end

return table.freeze(OfflineEarnings)
