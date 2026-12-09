--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const LocalPlayer = Players.LocalPlayer :: Player
const OfflineTemplate = ReplicatedStorage:WaitForChild("OfflineEarningsTemplate") :: Model

-- Libraries --
const Janitor = require(ReplicatedStorage.Packages.Janitor)
const StationNetwork = require(ReplicatedStorage.Shared.Utilities.Network.Controller.StationNetwork)
const RewardHandoff = require(ReplicatedStorage.Shared.Utilities.UI.Controller.RewardHandoff)

-- Configs --
const WATCHED_ATTRIBUTES = {
	"OfflineEarnings",
	"OfflineEarningsCFrame",
	"OfflineEarningsBounds",
	"OfflineEarningsSize",
	"PlayerDataReady",
}

-- Variables --
local IsClaimed = false :: boolean
local IsStopped = false :: boolean
local IsRequesting = false :: boolean
local MustLeaveBounds = false :: boolean
local ActivePile: Model? = nil
local ClaimedAmount = 0 :: number
local HasArrived = false :: boolean
local HasDelivered = false :: boolean
local IsRefreshQueued = false :: boolean
local RefreshPile: () -> ()

-- Tables --
const Cleanup = Janitor.new()

-- Local Functions --
const function DeliverCoinsIfReady()
	if not IsClaimed or not HasArrived or HasDelivered then
		return
	end
	HasDelivered = true
	RewardHandoff.release("coins", ClaimedAmount)
end

const function AnimateCoinPickup(Amount: number)
	const RewardScope = Janitor.new()
	Cleanup:Add(RewardScope, "Destroy", "Reward")
	RewardHandoff.play("coins", Amount, RewardScope, function()
		HasArrived = true
		DeliverCoinsIfReady()
	end)
end

const function ComputeLowerOffset(Amount: number): number
	if Amount < 200000 then
		return 5
	elseif Amount < 500000 then
		return 4
	elseif Amount < 1000000 then
		return 3
	elseif Amount < 2500000 then
		return 2
	end
	return 0
end

const function DetectPickupOverlap()
	const BoundsAttr = LocalPlayer:GetAttribute("OfflineEarningsBounds")
	const SizeAttr = LocalPlayer:GetAttribute("OfflineEarningsSize")
	const Character = LocalPlayer.Character
	const HumanoidInstance = Character and Character:FindFirstChildOfClass("Humanoid")
	const RootPart = Character and Character:FindFirstChild("HumanoidRootPart")
	if
		typeof(BoundsAttr) ~= "CFrame"
		or typeof(SizeAttr) ~= "Vector3"
		or not Character
		or not Character:IsDescendantOf(Workspace)
		or not HumanoidInstance
		or HumanoidInstance.Health <= 0
		or not RootPart
		or not RootPart:IsA("BasePart")
	then
		return
	end

	const LocalPosition = BoundsAttr:PointToObjectSpace(RootPart.Position)
	const IsInside = math.abs(LocalPosition.X) <= SizeAttr.X * 0.5 + 2
		and math.abs(LocalPosition.Y) <= SizeAttr.Y * 0.5 + 4
		and math.abs(LocalPosition.Z) <= SizeAttr.Z * 0.5 + 2

	if not IsInside then
		if MustLeaveBounds then
			MustLeaveBounds = false
			RefreshPile()
		end
		return
	end

	const EarningsAmount = LocalPlayer:GetAttribute("OfflineEarnings")
	if
		MustLeaveBounds
		or IsRequesting
		or IsClaimed
		or type(EarningsAmount) ~= "number"
		or EarningsAmount <= 0
		or EarningsAmount >= math.huge
	then
		return
	end

	IsRequesting = true
	MustLeaveBounds = true
	HasArrived = false
	if ActivePile then
		ActivePile.Parent = nil
	end
	Cleanup:Add(task.spawn(AnimateCoinPickup, EarningsAmount), true, "AnimationTask")
	StationNetwork.packets.OfflineEarningsRequest.send(nil)
end

RefreshPile = function()
	const EarningsAmount = LocalPlayer:GetAttribute("OfflineEarnings")
	const PivotAttr = LocalPlayer:GetAttribute("OfflineEarningsCFrame")
	const CanShowPile = not IsStopped
		and not IsClaimed
		and LocalPlayer:GetAttribute("PlayerDataReady") == true
		and type(EarningsAmount) == "number"
		and EarningsAmount > 0
		and typeof(PivotAttr) == "CFrame"

	if not CanShowPile then
		if ActivePile then
			ActivePile.Parent = nil
		end
		Cleanup:Remove("PickupDetector")
		return
	end

	if not Cleanup:Get("PickupDetector") then
		Cleanup:Add(RunService.Heartbeat:Connect(DetectPickupOverlap), "Disconnect", "PickupDetector")
	end

	if not ActivePile then
		const ExpectedCount = OfflineTemplate:GetAttribute("FlightWarmupDescendantCount")
		if type(ExpectedCount) ~= "number" or #OfflineTemplate:GetDescendants() < ExpectedCount then
			return
		end
	end

	const CurrentPile: Model = ActivePile or OfflineTemplate:Clone()
	if not ActivePile then
		CurrentPile.Name = "Offline Earnings"
		Cleanup:Add(CurrentPile, "Destroy", "Pile")
		ActivePile = CurrentPile
	end

	const AmountValue = EarningsAmount :: number
	const TargetFrame = (PivotAttr :: CFrame) - Vector3.new(0, ComputeLowerOffset(AmountValue), 0)
	if CurrentPile:GetPivot() ~= TargetFrame then
		CurrentPile:PivotTo(TargetFrame)
	end
	CurrentPile.Parent = if IsRequesting or MustLeaveBounds then nil else Workspace
end

const function ScheduleRefresh()
	if IsRefreshQueued then
		return
	end
	IsRefreshQueued = true
	Cleanup:Add(
		task.defer(function()
			IsRefreshQueued = false
			RefreshPile()
		end),
		true,
		"Refresh"
	)
end

const function OnTemplateArrived()
	if not ActivePile then
		ScheduleRefresh()
	end
end

-- Functions --
-- ============================================================================
-- 1. OFFLINE EARNINGS PICKUP & REMOTE BINDING
-- ============================================================================

Cleanup:Add(function()
	IsStopped = true
end)

script.Destroying:Connect(function()
	Cleanup:Destroy()
end)

Cleanup:Add(StationNetwork.packets.OfflineEarningsGranted.listen(function(GrantedAmount: number)
	if type(GrantedAmount) == "number" and GrantedAmount > 0 and GrantedAmount < math.huge and not IsClaimed then
		const WasPredicted = IsRequesting
		IsClaimed = true
		ClaimedAmount = GrantedAmount
		IsRequesting = false
		Cleanup:Remove("Pile")
		ActivePile = nil
		RefreshPile()
		if WasPredicted then
			DeliverCoinsIfReady()
		else
			HasArrived = false
			Cleanup:Add(task.spawn(AnimateCoinPickup, GrantedAmount), true, "AnimationTask")
		end
		return
	end

	if GrantedAmount == 0 and IsRequesting and not IsClaimed then
		IsRequesting = false
		MustLeaveBounds = true
		Cleanup:Remove("AnimationTask")
		Cleanup:Remove("Reward")
		HasArrived = false
	end
end), true)

for _, AttributeName: string in ipairs(WATCHED_ATTRIBUTES) do
	Cleanup:Add(LocalPlayer:GetAttributeChangedSignal(AttributeName):Connect(ScheduleRefresh))
end

Cleanup:Add(OfflineTemplate.DescendantAdded:Connect(OnTemplateArrived))
Cleanup:Add(OfflineTemplate:GetAttributeChangedSignal("FlightWarmupDescendantCount"):Connect(OnTemplateArrived))
Cleanup:Add(LocalPlayer.CharacterAdded:Connect(ScheduleRefresh))

if not IsStopped then
	RefreshPile()
end
