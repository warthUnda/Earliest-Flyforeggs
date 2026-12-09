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
const FlightControllerFolder = ObjectsFolder:WaitForChild("Flight"):WaitForChild("Controller") :: Folder
const ProgressionControllerFolder = ObjectsFolder:WaitForChild("Progression"):WaitForChild("Controller") :: Folder

-- Libraries --
const SledCatalog = require(UtilitiesFolder.Flight.Core.SledCatalog)
const UpgradeEconomy = require(UtilitiesFolder.Economy.Core.UpgradeEconomy)
const Berths = require(script.Parent:WaitForChild("Berths"))
const StationButtons = require(script.Parent:WaitForChild("StationButtons"))
const Sleds = require(script.Parent:WaitForChild("Sleds"))
const SledEquipment = require(FlightControllerFolder:WaitForChild("SledEquipment"))
const BossProgress = require(ProgressionControllerFolder:WaitForChild("BossProgress"))

-- Configs --
const CLICK_RANGE = 90
const PRESS_LOCKOUT = 0.5

-- Variables --
local IsStarted = false

-- Tables --
const LastPressByPlayer = {} :: { [Player]: number }
const ConnectionsByPlayer = {} :: { [Player]: RBXScriptConnection }
const OwnedButtonsByPlayer = {} :: { [Player]: Model }
const SledUpgrades = {}

-- Functions --
-- ============================================================================
-- 1. SLED UPGRADE PREVIEW, PURCHASE & RESTORATION
-- ============================================================================

const function ShowNextPreview(ButtonInstance: Instance, CurrentSledId: string, OnboardingStage: unknown?)
	const NextItem = SledCatalog.nextOf(CurrentSledId)
	ButtonInstance:SetAttribute("PreviewSledId", if NextItem then NextItem.Id else CurrentSledId)
	ButtonInstance:SetAttribute("Maxed", NextItem == nil)
	ButtonInstance:SetAttribute(
		"UpgradeCost",
		if NextItem then UpgradeEconomy.cost("sled", NextItem.Id, OnboardingStage) else nil
	)
end

--[=[
	Refreshes the sled upgrade button preview attributes for a player's station.
	@param TargetPlayer Player -- Station owner whose button display should update.
]=]
function SledUpgrades.refreshFor(TargetPlayer: Player)
	if TargetPlayer.Parent ~= Players then
		return
	end
	const BerthNumber = Berths.berthOf(TargetPlayer)
	const WorldRecord = if BerthNumber then Berths.worldOf(BerthNumber) else nil
	const ButtonModel = if WorldRecord then WorldRecord.plate:FindFirstChild("SledButton") else nil
	if ButtonModel and ButtonModel:IsA("Model") then
		OwnedButtonsByPlayer[TargetPlayer] = ButtonModel
		ShowNextPreview(
			ButtonModel,
			SledEquipment.highestOf(TargetPlayer),
			TargetPlayer:GetAttribute("OnboardingStage")
		)
	end
end

const function ApplyUpgradeFor(TargetPlayer: Player, ButtonInstance: Instance): boolean
	const WorldRecord = Berths.buttonWorldFor(TargetPlayer, ButtonInstance, "SledButton", CLICK_RANGE)
	if not WorldRecord then
		return false
	end
	const Now = os.clock()
	if Now - (LastPressByPlayer[TargetPlayer] or -math.huge) < PRESS_LOCKOUT then
		return false
	end
	const NextItem = SledCatalog.nextOf(SledEquipment.highestOf(TargetPlayer))
	if not NextItem or not Sleds.preparedOf(NextItem.Id) then
		return false
	end
	LastPressByPlayer[TargetPlayer] = Now
	if not SledEquipment.unlockAndEquip(TargetPlayer, NextItem.Id) then
		return false
	end
	ShowNextPreview(ButtonInstance, NextItem.Id)

	const Ride = require(FlightControllerFolder:WaitForChild("Ride"))
	if Ride.phaseOf(TargetPlayer) == nil and Ride.occupantOf(WorldRecord.ramp) == nil then
		const ActiveSled = Sleds.of(WorldRecord.ramp)
		if ActiveSled then
			Sleds.mount(ActiveSled, NextItem.Id)
		else
			Sleds.spawn(WorldRecord.ramp)
		end
	end
	return true
end

--[=[
	Purchases and applies the next sled upgrade rung for the player when eligible.
	@param TargetPlayer Player -- Player purchasing the sled upgrade.
	@param ButtonInstance Instance -- Station `SledButton` model.
	@return boolean -- True when the purchase succeeded.
]=]
function SledUpgrades.advanceFor(TargetPlayer: Player, ButtonInstance: Instance): boolean
	const NextItem = SledCatalog.nextOf(SledEquipment.highestOf(TargetPlayer))
	if not NextItem then
		return false
	end
	const WasUpgraded = BossProgress.purchaseUpgrade(TargetPlayer, "sled", NextItem.Id, function(): boolean
		return ApplyUpgradeFor(TargetPlayer, ButtonInstance)
	end)
	SledUpgrades.refreshFor(TargetPlayer)
	return WasUpgraded
end

--[=[
	Restores a player's saved sled upgrade progression onto their station ramp.
	@param TargetPlayer Player -- Player whose persisted sled tier is being restored.
	@return boolean -- True when restoration completed cleanly.
]=]
function SledUpgrades.restoreFor(TargetPlayer: Player): boolean
	const PlayerData = BossProgress.dataOf(TargetPlayer)
	if not PlayerData then
		return false
	end
	const BerthNumber = Berths.berthOf(TargetPlayer)
	const WorldRecord = if BerthNumber then Berths.worldOf(BerthNumber) else nil
	const Ride = require(FlightControllerFolder:WaitForChild("Ride"))
	if
		not WorldRecord
		or Ride.occupantOf(WorldRecord.ramp) ~= nil
		or not SledEquipment.restoreUnlocked(TargetPlayer, PlayerData.UpgradeProgress.sled)
	then
		return false
	end

	const ActiveSled = Sleds.of(WorldRecord.ramp)
	if ActiveSled then
		Sleds.mount(ActiveSled, PlayerData.UpgradeProgress.sled)
	else
		Sleds.spawn(WorldRecord.ramp)
	end
	SledUpgrades.refreshFor(TargetPlayer)
	return true
end

const function WatchPlayer(TargetPlayer: Player)
	ConnectionsByPlayer[TargetPlayer] = TargetPlayer:GetAttributeChangedSignal("SledUpgradeId"):Connect(function()
		SledUpgrades.refreshFor(TargetPlayer)
	end)
	SledUpgrades.refreshFor(TargetPlayer)
	task.defer(SledUpgrades.refreshFor, TargetPlayer)
end

--[=[
	Binds sled upgrade buttons across all station berths and connects player lifecycle handlers.
]=]
function SledUpgrades.start()
	if IsStarted then
		return
	end
	IsStarted = true

	for BerthNumber = 1, Berths.stationCount do
		const WorldRecord = Berths.worldOf(BerthNumber)
		const ButtonModel = if WorldRecord then WorldRecord.plate:FindFirstChild("SledButton") else nil
		const ButtonPart = if ButtonModel then ButtonModel:FindFirstChild("Button") else nil
		if not ButtonModel or not ButtonModel:IsA("Model") or not ButtonPart or not ButtonPart:IsA("BasePart") then
			continue
		end
		ShowNextPreview(ButtonModel, SledCatalog.DefaultId)
		StationButtons.bind(ButtonPart, CLICK_RANGE, "Upgrade sled", "Sled", function(TargetPlayer: Player): boolean
			return SledUpgrades.advanceFor(TargetPlayer, ButtonModel)
		end)
	end

	Players.PlayerAdded:Connect(WatchPlayer)
	Players.PlayerRemoving:Connect(function(LeavingPlayer: Player)
		const ExistingConnection = ConnectionsByPlayer[LeavingPlayer]
		if ExistingConnection then
			ExistingConnection:Disconnect()
		end
		const OwnedButton = OwnedButtonsByPlayer[LeavingPlayer]
		if OwnedButton and OwnedButton.Parent then
			ShowNextPreview(OwnedButton, SledCatalog.DefaultId)
		end
		ConnectionsByPlayer[LeavingPlayer] = nil
		OwnedButtonsByPlayer[LeavingPlayer] = nil
		LastPressByPlayer[LeavingPlayer] = nil
	end)
	for _, PresentPlayer: Player in ipairs(Players:GetPlayers()) do
		WatchPlayer(PresentPlayer)
	end
end

return table.freeze(SledUpgrades)
