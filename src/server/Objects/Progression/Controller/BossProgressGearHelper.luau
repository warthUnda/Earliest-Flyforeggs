--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const SharedUtilities = SharedFolder:WaitForChild("Utilities") :: Folder
const EconomyCore = SharedUtilities:WaitForChild("Economy"):WaitForChild("Core") :: Folder
const EggsPetsCore = SharedUtilities:WaitForChild("EggsPets") :: Folder

-- Libraries --
const EggPetIncomeHelper = require(EggsPetsCore.Rewards.EggPetIncomeHelper)
const GearRules = require(EconomyCore:WaitForChild("GearRules"))
const UpgradeEconomy = require(EconomyCore:WaitForChild("UpgradeEconomy"))
const OnboardingRules = require(EconomyCore:WaitForChild("OnboardingRules"))
const ProgressAnalytics = require(script.Parent:WaitForChild("ProgressAnalytics"))
const SchemaHelper = require(script.Parent:WaitForChild("BossProgressSchemaHelper"))
const EconomyHelper = require(script.Parent:WaitForChild("BossProgressEconomyHelper"))

-- Configs --
type EconomyContext = EconomyHelper.EconomyContext

-- Tables --
const BossProgressGearHelper = {}

-- Functions --

-- ============================================================================
-- 1. ONBOARDING EVENTS, STATION UPGRADES & GEAR TRANSACTIONS
-- ============================================================================

--[=[
	Advances a player's onboarding stage in response to flight, egg, pet, or booster events.

	@param Context EconomyContext -- Shared BossProgress economy state.
	@param TargetPlayer Player -- Player triggering the event.
	@param EventName string -- Onboarding event identifier.
	@param TargetId string? -- Optional egg or pet ID.
	@return boolean -- True when the onboarding step advanced.
]=]
function BossProgressGearHelper.OnboardingEvent(
	Context: EconomyContext,
	TargetPlayer: Player,
	EventName: string,
	TargetId: string?
): boolean
	const Data = Context.dataOf(TargetPlayer)
	if Data and EventName == "BoosterActivated" and not Data.HasUsedBooster then
		Data.HasUsedBooster = true
		TargetPlayer:SetAttribute("HasUsedBooster", true)
		Context.save(TargetPlayer)
	end
	if not Data or Data.Onboarding.step == "Complete" then
		return false
	end

	const Onboarding = Data.Onboarding
	const CurrentStage = Onboarding.step
	local NextStage = nil :: string?

	if EventName == "Airborne" then
		const Launches: { [string]: string } = {
			LaunchFirst = "FlyFirst",
			LaunchSecond = "FlySecond",
			LaunchThird = "FlyThird",
			LaunchBoost = "Boost",
		}
		NextStage = Launches[CurrentStage]
		if NextStage then
			Onboarding.successfulRun = false
		end
	elseif EventName == "Returned" then
		NextStage = OnboardingRules.returnedStage(CurrentStage, TargetPlayer:GetAttribute("NestCaptureState") == "Carrying", Onboarding.successfulRun)
	elseif EventName == "FirstEggLost" then
		if CurrentStage == "FlyFirst" or CurrentStage == "PlaceFirstEgg" then
			NextStage, Onboarding.successfulRun = "LaunchFirst", false
		elseif CurrentStage == "PlaceSecondEgg" then
			NextStage = if Onboarding.successfulRun then "UpgradeDash" else "LaunchSecond"
		elseif CurrentStage == "PlaceThirdEgg" then
			NextStage = if Onboarding.successfulRun then "BuyBooster" else "LaunchThird"
		end
	elseif EventName == "EggPlaced" and TargetId and Data.EggPets.eggs[TargetId] then
		if CurrentStage == "PlaceFirstEgg" then
			Onboarding.eggId, NextStage = TargetId, "WaitFirstEgg"
		elseif CurrentStage == "PlaceSecondEgg" then
			NextStage = "UpgradeDash"
		elseif CurrentStage == "PlaceThirdEgg" then
			NextStage = "BuyBooster"
		end
	elseif EventName == "EggReady" and CurrentStage == "WaitFirstEgg" and TargetId == Onboarding.eggId then
		const EggRecord = Data.EggPets.eggs[TargetId :: string]
		if EggRecord and Workspace:GetServerTimeNow() >= EggRecord.readyAt then
			NextStage = "HatchFirstEgg"
		end
	elseif EventName == "PetHatched" and TargetId == Onboarding.eggId and (CurrentStage == "HatchFirstEgg" or CurrentStage == "WaitFirstEgg") then
		const PetRecord = Data.EggPets.pets[TargetId :: string]
		if PetRecord and Workspace:GetServerTimeNow() >= EggPetIncomeHelper.petReadyAt(PetRecord) then
			Onboarding.petId, NextStage = TargetId :: string, "PlaceFirstPet"
		end
	elseif EventName == "PetPlaced" and CurrentStage == "PlaceFirstPet" and TargetId == Onboarding.petId then
		const PetRecord = Data.EggPets.pets[TargetId :: string]
		if PetRecord and PetRecord.active then
			NextStage = "UpgradeSled"
		end
	elseif EventName == "BoosterActivated" and CurrentStage == "Boost" then
		NextStage = "Complete"
	end

	if not NextStage then
		return false
	end
	Onboarding.step = NextStage
	ProgressAnalytics.onboarding(TargetPlayer, NextStage)
	SchemaHelper.ProjectOnboarding(TargetPlayer, Data)
	Context.save(TargetPlayer)
	return true
end

--[=[
	Validates and deducts coins for a station sled, ramp height, ramp length, or dash upgrade.

	@param Context EconomyContext -- Shared BossProgress economy state.
	@param TargetPlayer Player -- Player buying the upgrade.
	@param Kind string -- Upgrade track name.
	@param NextValue number | string -- Target level or sled ID.
	@param Apply () -> boolean -- Non-yielding station mutation callback.
	@return boolean -- True when purchased and applied.
]=]
function BossProgressGearHelper.PurchaseUpgrade(
	Context: EconomyContext,
	TargetPlayer: Player,
	Kind: string,
	NextValue: number | string,
	Apply: () -> boolean
): boolean
	const Data = Context.dataOf(TargetPlayer)
	if not Data or TargetPlayer:GetAttribute("OnboardingRestoring") or not OnboardingRules.upgradeAllowed(Data.Onboarding.step, Kind) then
		return false
	end
	const IsTutorial = Data.Onboarding.step ~= "Complete"
	const Cost = UpgradeEconomy.cost(Kind, NextValue, Data.Onboarding.step)
	const Settler = Context.incomeSettlers[TargetPlayer]
	if not Cost or not Settler or Settler(nil, true) == nil or Data.Coins < Cost or Data.Coins - Cost >= Data.Coins then
		return false
	end
	if not Apply() then
		return false
	end

	const UpgradeRecord = Data.UpgradeProgress :: { [string]: any }
	UpgradeRecord[Kind] = NextValue
	Data.Coins -= Cost
	ProgressAnalytics.purchase(TargetPlayer, Cost, IsTutorial)

	if IsTutorial then
		const NextStages: { [string]: string } = {
			sled = "BuyGlider",
			dash = "UpgradeHeight",
			height = "LaunchThird",
			length = "LaunchBoost",
		}
		const OnboardingRecord = Data.Onboarding :: { [string]: any }
		OnboardingRecord[Kind] = true
		Data.Onboarding.step = NextStages[Kind]
		ProgressAnalytics.onboarding(TargetPlayer, Data.Onboarding.step)
	end

	TargetPlayer:SetAttribute("Coins", Data.Coins)
	SchemaHelper.ProjectOnboarding(TargetPlayer, Data)
	Context.save(TargetPlayer)
	return true
end

--[=[
	Equips an owned glider or booster in the player's Gear profile state.

	@param Context EconomyContext -- Shared BossProgress economy state.
	@param TargetPlayer Player -- Player equipping gear.
	@param Kind GearRules.Kind -- "gliders" or "boosters".
	@param ItemId string -- Item identifier.
	@return boolean -- True when equipped.
]=]
function BossProgressGearHelper.EquipGear(
	Context: EconomyContext,
	TargetPlayer: Player,
	Kind: GearRules.Kind,
	ItemId: string
): boolean
	const Data = Context.dataOf(TargetPlayer)
	if not Data or not GearRules.Entries[Kind][ItemId] or not Data.Gear[Kind].owned[ItemId] then
		return false
	end
	if Data.Onboarding.step ~= "Complete" then
		const StepIndex = OnboardingRules.Order[Data.Onboarding.step]
		const Unlocked = if Kind == "gliders"
			then (ItemId == "kite" and StepIndex <= OnboardingRules.Order.BuyGlider)
				or ((ItemId == "OldGlider" or ItemId == "Balloon") and StepIndex >= OnboardingRules.Order.BuyGlider)
			else (ItemId == "WaterJetpack" or ItemId == "Oxygen Tank (VEX)") and StepIndex >= OnboardingRules.Order.BuyBooster
		if not Unlocked then
			return false
		end
	end
	Data.Gear[Kind].selected = ItemId
	SchemaHelper.ProjectGear(TargetPlayer, Data.Gear)
	return true
end

--[=[
	Purchases a glider or booster with coins and advances onboarding when applicable.

	@param Context EconomyContext -- Shared BossProgress economy state.
	@param TargetPlayer Player -- Player buying gear.
	@param Kind GearRules.Kind -- "gliders" or "boosters".
	@param ItemId string -- Item identifier.
	@return boolean -- True when owned or newly purchased.
]=]
function BossProgressGearHelper.BuyGear(
	Context: EconomyContext,
	TargetPlayer: Player,
	Kind: GearRules.Kind,
	ItemId: string
): boolean
	const Data = Context.dataOf(TargetPlayer)
	if not Data or not GearRules.Entries[Kind][ItemId] or not OnboardingRules.allowedGear(Data.Onboarding.step, Kind, ItemId) then
		return false
	end
	if Data.Gear[Kind].owned[ItemId] then
		return true
	end
	const Settler = Context.incomeSettlers[TargetPlayer]
	if not Settler or Settler(nil, true) == nil then
		return false
	end

	const IsTutorial = Data.Onboarding.step ~= "Complete"
	const Price = UpgradeEconomy.gearCost(Kind, ItemId, Data.Onboarding.step) :: number
	const RemainingCoins: number?, Purchased: boolean = GearRules.purchase(Data.Gear, Kind, ItemId, Data.Coins, Data.Onboarding.step)
	if RemainingCoins == nil then
		return false
	end
	Data.Coins = RemainingCoins
	if Purchased then
		ProgressAnalytics.purchase(TargetPlayer, Price, IsTutorial)
		if Data.Onboarding.step == "BuyGlider" and Kind == "gliders" and ItemId ~= "kite" then
			Data.Onboarding.step = "LaunchSecond"
		elseif Data.Onboarding.step == "BuyBooster" and Kind == "boosters" then
			Data.Onboarding.step = "UpgradeLength"
		end
		SchemaHelper.ProjectOnboarding(TargetPlayer, Data)
		if IsTutorial then
			ProgressAnalytics.onboarding(TargetPlayer, Data.Onboarding.step)
		end
		TargetPlayer:SetAttribute("Coins", RemainingCoins)
		SchemaHelper.ProjectGear(TargetPlayer, Data.Gear)
		Context.save(TargetPlayer)
	end
	return true
end

return BossProgressGearHelper
