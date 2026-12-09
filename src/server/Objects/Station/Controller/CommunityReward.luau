--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const UtilitiesFolder = SharedFolder:WaitForChild("Utilities") :: Folder
const ObjectsFolder = script.Parent.Parent.Parent :: Folder
const ProgressionControllerFolder = ObjectsFolder:WaitForChild("Progression"):WaitForChild("Controller") :: Folder

-- Libraries --
const GliderNetwork = require(UtilitiesFolder.Network.Controller.GliderNetwork)
const StationNetwork = require(UtilitiesFolder.Network.Controller.StationNetwork)
const Berths = require(script.Parent:WaitForChild("Berths"))
const BossProgress = require(ProgressionControllerFolder:WaitForChild("BossProgress"))

-- Configs --
const ACCESS_RANGE = 14
const REQUEST_COOLDOWN = 3
const PENDING_EXPIRY_SECONDS = 120

type PendingClaim = {
	part: BasePart,
	expires: number,
}

-- Variables --
local IsStarted = false

-- Tables --
const PendingByPlayer = {} :: { [Player]: PendingClaim }
const LastRequestByPlayer = {} :: { [Player]: number }
const CommunityReward = {}

-- Functions --
-- ============================================================================
-- 1. COMMUNITY REWARD CHEST PROXIMITY & CLAIM FLOW
-- ============================================================================

const function CanAccessChest(TargetPlayer: Player, ChestPart: BasePart): boolean
	const BerthNumber = Berths.berthOf(TargetPlayer)
	const WorldRecord = if BerthNumber then Berths.worldOf(BerthNumber) else nil
	const Character = TargetPlayer.Character
	const RootPart = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
	const Humanoid = if Character then Character:FindFirstChildOfClass("Humanoid") else nil
	return TargetPlayer.Parent == Players
		and WorldRecord ~= nil
		and ChestPart.Parent == WorldRecord.plate:FindFirstChild("CommunityRewardChest")
		and ChestPart:IsDescendantOf(Workspace)
		and BossProgress.dataOf(TargetPlayer) ~= nil
		and RootPart ~= nil
		and RootPart:IsA("BasePart")
		and Humanoid ~= nil
		and Humanoid.Health > 0
		and (RootPart.Position - ChestPart.Position).Magnitude <= ACCESS_RANGE
end

--[=[
	Initializes CommunityRewardChest prompts, ClickDetectors, and claim verification across all stations.
]=]
function CommunityReward.start()
	if IsStarted then
		return
	end
	IsStarted = true

	const function BeginClaimPrompt(TargetPlayer: Player, ChestPart: BasePart)
		const Now = os.clock()
		if Now - (LastRequestByPlayer[TargetPlayer] or -math.huge) < REQUEST_COOLDOWN then
			return
		end
		LastRequestByPlayer[TargetPlayer] = Now
		if not CanAccessChest(TargetPlayer, ChestPart) then
			return
		end
		const PlayerData = BossProgress.dataOf(TargetPlayer)
		if not PlayerData or PlayerData.FavoriteRewardClaimed then
			GliderNetwork.packets.StationNotice.sendTo("You've already claimed your $10M Cash!", TargetPlayer)
			return
		end
		const ExistingPending = PendingByPlayer[TargetPlayer]
		if ExistingPending and ExistingPending.expires > Now then
			return
		end
		PendingByPlayer[TargetPlayer] = {
			part = ChestPart,
			expires = Now + PENDING_EXPIRY_SECONDS,
		}
		StationNetwork.packets.CommunityRewardPrompt.sendTo(nil, TargetPlayer)
	end

	for BerthNumber = 1, Berths.stationCount do
		const WorldRecord = Berths.worldOf(BerthNumber)
		const ChestModel = if WorldRecord then WorldRecord.plate:FindFirstChild("CommunityRewardChest") else nil
		const ChestPart = if ChestModel then ChestModel:FindFirstChild("Chest") else nil
		if not ChestPart or not ChestPart:IsA("BasePart") then
			continue
		end

		const Prompt = Instance.new("ProximityPrompt")
		Prompt.Name = "CommunityRewardPrompt"
		Prompt.ObjectText = "$10M Cash"
		Prompt.ActionText = "Claim reward"
		Prompt.KeyboardKeyCode = Enum.KeyCode.E
		Prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
		Prompt.MaxActivationDistance = ACCESS_RANGE
		Prompt.RequiresLineOfSight = false
		Prompt.Triggered:Connect(function(TargetPlayer: Player)
			BeginClaimPrompt(TargetPlayer, ChestPart)
		end)
		Prompt.Parent = ChestPart

		const Detector = Instance.new("ClickDetector")
		Detector.MaxActivationDistance = ACCESS_RANGE
		Detector.MouseClick:Connect(function(TargetPlayer: Player)
			BeginClaimPrompt(TargetPlayer, ChestPart)
		end)
		Detector.Parent = ChestPart
	end

	StationNetwork.packets.CommunityRewardVerify.listen(function(Verified: boolean, TargetPlayer: Player?)
		if not TargetPlayer then
			return
		end
		const PendingRequest = PendingByPlayer[TargetPlayer]
		if not PendingRequest then
			return
		end
		PendingByPlayer[TargetPlayer] = nil
		if PendingRequest.expires < os.clock() or not CanAccessChest(TargetPlayer, PendingRequest.part) then
			return
		end
		if Verified == true and BossProgress.claimFavoriteReward(TargetPlayer) then
			GliderNetwork.packets.StationNotice.sendTo("Thanks for the support! +$10M Cash!", TargetPlayer)
		elseif Verified ~= true then
			GliderNetwork.packets.StationNotice.sendTo(
				"Favorite the game and allow the check to claim your reward. Please try again.",
				TargetPlayer
			)
		end
	end)

	Players.PlayerRemoving:Connect(function(LeavingPlayer: Player)
		PendingByPlayer[LeavingPlayer] = nil
		LastRequestByPlayer[LeavingPlayer] = nil
	end)
end

return table.freeze(CommunityReward)
