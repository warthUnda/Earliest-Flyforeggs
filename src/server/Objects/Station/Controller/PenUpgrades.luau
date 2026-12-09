--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const UtilitiesFolder = SharedFolder:WaitForChild("Utilities") :: Folder
const ObjectsFolder = script.Parent.Parent.Parent :: Folder
const EggsPetsControllerFolder = ObjectsFolder:WaitForChild("EggsPets"):WaitForChild("Controller") :: Folder
const ProgressionControllerFolder = ObjectsFolder:WaitForChild("Progression"):WaitForChild("Controller") :: Folder

-- Libraries --
const EggPetPools = require(UtilitiesFolder.EggsPets.info.EggPetPools)
const EggPetIncomeHelper = require(UtilitiesFolder.EggsPets.Rewards.EggPetIncomeHelper)
const UpgradeEconomy = require(UtilitiesFolder.Economy.Core.UpgradeEconomy)
const StationNetwork = require(UtilitiesFolder.Network.Controller.StationNetwork)
const Berths = require(script.Parent:WaitForChild("Berths"))
const BossProgress = require(ProgressionControllerFolder:WaitForChild("BossProgress"))
const ProgressAnalytics = require(ProgressionControllerFolder:WaitForChild("ProgressAnalytics"))

-- Configs --
const SIGN_RANGE = 18
const TOGGLE_COOLDOWN = 0.2
const UPGRADE_COOLDOWN = 0.5

-- Variables --
local IsStarted = false

-- Tables --
const LastPressByPlayer = {} :: { [Player]: number }
const LastToggleByPlayer = {} :: { [Player]: number }
const OwnedSignsByPlayer = {} :: { [Player]: Model }
const ConnectionsByPlayer = {} :: { [Player]: RBXScriptConnection }
const PenUpgrades = {}

-- Functions --
-- ============================================================================
-- 1. PEN CAPACITY UPGRADE & LOCK SIGN MANAGEMENT
-- ============================================================================

const function ApplySignAttributes(SignModel: Model, Capacity: number, OwnerUserId: number?)
	const Level = EggPetIncomeHelper.penLevel(Capacity)
	SignModel:SetAttribute("PenCapacity", Capacity)
	SignModel:SetAttribute("PenLevel", Level)
	SignModel:SetAttribute("UpgradeCost", UpgradeEconomy.cost("pen", Level))
	SignModel:SetAttribute("Maxed", Level == #EggPetPools.penCapacities)
	SignModel:SetAttribute("OwnerUserId", OwnerUserId)
end

const function RefreshSignFor(TargetPlayer: Player)
	const BerthNumber = Berths.berthOf(TargetPlayer)
	const WorldRecord = if BerthNumber then Berths.worldOf(BerthNumber) else nil
	const SignModel = if WorldRecord then WorldRecord.plate:FindFirstChild("UpgradeSign") else nil
	if not SignModel or not SignModel:IsA("Model") then
		return
	end
	OwnedSignsByPlayer[TargetPlayer] = SignModel
	const PlayerData = BossProgress.dataOf(TargetPlayer)
	const Capacity = if PlayerData then PlayerData.EggPets.capacity else EggPetPools.penCapacities[1]
	const OwnerUserId = if PlayerData then TargetPlayer.UserId else nil
	ApplySignAttributes(SignModel, Capacity, OwnerUserId)
end

const function GetNearbySign(TargetPlayer: Player): Model?
	const BerthNumber = Berths.berthOf(TargetPlayer)
	const WorldRecord = if BerthNumber then Berths.worldOf(BerthNumber) else nil
	const SignModel = if WorldRecord then WorldRecord.plate:FindFirstChild("UpgradeSign") else nil
	const DisplayPart = if SignModel then SignModel:FindFirstChild("DisplayPart") else nil
	const Character = TargetPlayer.Character
	const RootPart = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
	const Humanoid = if Character then Character:FindFirstChildOfClass("Humanoid") else nil
	if
		not SignModel
		or not SignModel:IsA("Model")
		or not DisplayPart
		or not DisplayPart:IsA("BasePart")
		or not RootPart
		or not RootPart:IsA("BasePart")
		or not Humanoid
		or Humanoid.Health <= 0
	then
		return nil
	end
	if (RootPart.Position - DisplayPart.Position).Magnitude > SIGN_RANGE then
		return nil
	end
	return SignModel
end

--[=[
	Toggles whether active pets on the player's station plate remain penned inside the grow patch.
	@param TargetPlayer Player -- Station owner requesting the toggle.
	@param IsLocked boolean -- Desired penned state.
	@return boolean -- True when the state was updated.
]=]
function PenUpgrades.setPenned(TargetPlayer: Player, IsLocked: boolean): boolean
	const SignModel = GetNearbySign(TargetPlayer)
	const PlatePart = if SignModel then SignModel.Parent else nil
	if
		type(IsLocked) ~= "boolean"
		or not PlatePart
		or not PlatePart:IsA("BasePart")
		or not BossProgress.dataOf(TargetPlayer)
	then
		return false
	end
	const Now = os.clock()
	if Now - (LastToggleByPlayer[TargetPlayer] or -math.huge) < TOGGLE_COOLDOWN then
		return false
	end
	LastToggleByPlayer[TargetPlayer] = Now
	PlatePart:SetAttribute("PetsPenned", IsLocked)
	return true
end

--[=[
	Purchases the next pet pen capacity level for a player standing near their upgrade sign.
	@param TargetPlayer Player -- Station owner purchasing the pen upgrade.
	@return boolean -- True when the purchase succeeded.
]=]
function PenUpgrades.upgradeFor(TargetPlayer: Player): boolean
	const PlayerData = BossProgress.dataOf(TargetPlayer)
	const SignModel = GetNearbySign(TargetPlayer)
	if not PlayerData or PlayerData.Onboarding.step ~= "Complete" or not SignModel then
		return false
	end
	const Now = os.clock()
	if Now - (LastPressByPlayer[TargetPlayer] or -math.huge) < UPGRADE_COOLDOWN then
		return false
	end
	const CurrentLevel = EggPetIncomeHelper.penLevel(PlayerData.EggPets.capacity)
	const NextCapacity = EggPetPools.penCapacities[CurrentLevel + 1]
	if not NextCapacity then
		return false
	end
	LastPressByPlayer[TargetPlayer] = Now

	const UpgradeCost = UpgradeEconomy.cost("pen", CurrentLevel)
	const CurrentCoins = BossProgress.settlePetIncome(TargetPlayer)
	if not UpgradeCost or CurrentCoins == nil or CurrentCoins < UpgradeCost or CurrentCoins - UpgradeCost >= CurrentCoins then
		return false
	end

	PlayerData.Coins = CurrentCoins - UpgradeCost
	PlayerData.EggPets.capacity = NextCapacity
	ProgressAnalytics.purchase(TargetPlayer, UpgradeCost, false)
	ProgressAnalytics.milestone(TargetPlayer, "FirstPenUpgrade")
	TargetPlayer:SetAttribute("Coins", PlayerData.Coins)
	BossProgress.save(TargetPlayer)
	ApplySignAttributes(SignModel, NextCapacity, TargetPlayer.UserId)

	const EggPets = require(EggsPetsControllerFolder:WaitForChild("EggPets"))
	EggPets.reconcile(TargetPlayer)
	return true
end

const function WatchPlayer(TargetPlayer: Player)
	ConnectionsByPlayer[TargetPlayer] = TargetPlayer:GetAttributeChangedSignal("PlayerDataReady"):Connect(function()
		RefreshSignFor(TargetPlayer)
	end)
	RefreshSignFor(TargetPlayer)
end

--[=[
	Initializes pen upgrade signs across all station berths and connects remote handlers.
]=]
function PenUpgrades.start()
	if IsStarted then
		return
	end
	IsStarted = true

	for BerthNumber = 1, Berths.stationCount do
		const WorldRecord = Berths.worldOf(BerthNumber)
		const SignModel = if WorldRecord then WorldRecord.plate:FindFirstChild("UpgradeSign") else nil
		if WorldRecord and SignModel and SignModel:IsA("Model") then
			WorldRecord.plate:SetAttribute("PetsPenned", false)
			ApplySignAttributes(SignModel, EggPetPools.penCapacities[1], nil)
		end
	end

	StationNetwork.packets.UpgradePen.listen(function(_Payload: nil, TargetPlayer: Player?)
		if TargetPlayer then
			PenUpgrades.upgradeFor(TargetPlayer)
		end
	end)
	StationNetwork.packets.SetPetsPenned.listen(function(IsLocked: boolean, TargetPlayer: Player?)
		if TargetPlayer then
			PenUpgrades.setPenned(TargetPlayer, IsLocked)
		end
	end)

	Players.PlayerAdded:Connect(WatchPlayer)
	Players.PlayerRemoving:Connect(function(LeavingPlayer: Player)
		const OwnedSign = OwnedSignsByPlayer[LeavingPlayer]
		if OwnedSign and OwnedSign.Parent then
			OwnedSign.Parent:SetAttribute("PetsPenned", false)
			ApplySignAttributes(OwnedSign, EggPetPools.penCapacities[1], nil)
		end
		const ExistingConnection = ConnectionsByPlayer[LeavingPlayer]
		if ExistingConnection then
			ExistingConnection:Disconnect()
		end
		OwnedSignsByPlayer[LeavingPlayer] = nil
		ConnectionsByPlayer[LeavingPlayer] = nil
		LastPressByPlayer[LeavingPlayer] = nil
		LastToggleByPlayer[LeavingPlayer] = nil
	end)

	for _, PresentPlayer: Player in ipairs(Players:GetPlayers()) do
		WatchPlayer(PresentPlayer)
	end
end

return table.freeze(PenUpgrades)
