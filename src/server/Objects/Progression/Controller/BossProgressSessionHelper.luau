--!strict
--!native
--!optimize 2

-- Services --
const HttpService = game:GetService("HttpService") :: HttpService
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const SharedUtilities = SharedFolder:WaitForChild("Utilities") :: Folder
const FlightCore = SharedUtilities:WaitForChild("Flight"):WaitForChild("Core") :: Folder
const EconomyCore = SharedUtilities:WaitForChild("Economy"):WaitForChild("Core") :: Folder
const EggsPetsCore = SharedUtilities:WaitForChild("EggsPets") :: Folder

-- Libraries --
const EggPetIncomeHelper = require(EggsPetsCore.Rewards.EggPetIncomeHelper)
const EggPetMigrateHelper = require(EggsPetsCore.Changer.EggPetMigrateHelper)
const EggPetPools = require(EggsPetsCore.info.EggPetPools)
const EggPetValidationHelper = require(EggsPetsCore.InputEntry.EggPetValidationHelper)
const RunSettlement = require(FlightCore:WaitForChild("RunSettlement"))
const GearRules = require(EconomyCore:WaitForChild("GearRules"))
const UpgradeEconomy = require(EconomyCore:WaitForChild("UpgradeEconomy"))
const OnboardingRules = require(EconomyCore:WaitForChild("OnboardingRules"))
const DailyRules = require(EconomyCore:WaitForChild("DailyRewardRules"))
const CommerceRules = require(EconomyCore:WaitForChild("CommerceRules"))
const SettingsRules = require(EconomyCore:WaitForChild("PlayerSettingsRules"))
const RewardWallet = require(script.Parent:WaitForChild("RewardWallet"))
const ProgressAnalytics = require(script.Parent:WaitForChild("ProgressAnalytics"))
const SchemaHelper = require(script.Parent:WaitForChild("BossProgressSchemaHelper"))

-- Configs --
type Profile = SchemaHelper.Profile
type SaveRequest = SchemaHelper.SaveRequest
type IncomeSettler = SchemaHelper.IncomeSettler

export type SessionContext = {
	profiles: { [Player]: Profile },
	saveRequests: { [Player]: SaveRequest },
	incomeSettlers: { [Player]: IncomeSettler },
	loading: { [Player]: boolean },
	leaving: { [Player]: boolean },
	ensureStore: () -> (boolean, any),
	clearState: (Player) -> (),
	setCount: (Player, number?) -> (),
}

-- Tables --
const BossProgressSessionHelper = {}

-- Local Functions --
const function ReconcileLoadedOnboarding(Data: any)
	const Onboarding = Data.Onboarding
	if Onboarding.step == "Complete" then
		return
	end
	const PetId = if Onboarding.petId ~= "" then Onboarding.petId else Onboarding.eggId
	const SavedPet, SavedEgg = Data.EggPets.pets[PetId], Data.EggPets.eggs[Onboarding.eggId]
	const Order = OnboardingRules.Order

	if SavedPet and Order[Onboarding.step] <= Order.PlaceFirstPet then
		Onboarding.petId = PetId
		Onboarding.step = if SavedPet.active then "UpgradeSled" else "PlaceFirstPet"
	elseif SavedEgg and Order[Onboarding.step] <= Order.HatchFirstEgg then
		Onboarding.step = if Workspace:GetServerTimeNow() >= SavedEgg.readyAt then "HatchFirstEgg" else "WaitFirstEgg"
	elseif Onboarding.step == "FlyFirst" or Onboarding.step == "PlaceFirstEgg" or Onboarding.step == "WaitFirstEgg" or Onboarding.step == "HatchFirstEgg" or Onboarding.step == "PlaceFirstPet" then
		Onboarding.step, Onboarding.eggId, Onboarding.petId, Onboarding.successfulRun = "LaunchFirst", "", "", false
	elseif Onboarding.step == "FlySecond" or Onboarding.step == "PlaceSecondEgg" then
		Onboarding.step = if Onboarding.successfulRun then "UpgradeDash" else "LaunchSecond"
	elseif Onboarding.step == "FlyThird" or Onboarding.step == "PlaceThirdEgg" then
		Onboarding.step = if Onboarding.successfulRun then "BuyBooster" else "LaunchThird"
	elseif Onboarding.step == "Boost" then
		Onboarding.step = "LaunchBoost"
	end

	if Onboarding.step == "BuyGlider" and (Data.Gear.gliders.owned.OldGlider or Data.Gear.gliders.owned.Balloon) then
		Data.Gear.gliders.selected = if Data.Gear.gliders.owned.OldGlider then "OldGlider" else "Balloon"
		Onboarding.step = "LaunchSecond"
	elseif Onboarding.step == "BuyBooster" and (Data.Gear.boosters.owned.WaterJetpack or Data.Gear.boosters.owned["Oxygen Tank (VEX)"]) then
		Data.Gear.boosters.selected = if Data.Gear.boosters.owned.WaterJetpack then "WaterJetpack" else "Oxygen Tank (VEX)"
		Onboarding.step = "UpgradeLength"
	end
end

const function IsProfileDataValid(Data: any, Count: any): boolean
	return SchemaHelper.ValidCount(Count)
		and SchemaHelper.ValidHealth(Data.BossHealth)
		and SchemaHelper.ValidEconomy(Data)
		and CommerceRules.valid(Data)
		and type(Data.Luck) == "number"
		and (Data.Luck >= 1 and Data.Luck < math.huge)
		and RunSettlement.validStats(Data.RunBests)
		and UpgradeEconomy.valid(Data.UpgradeProgress)
		and GearRules.validate(Data.Gear)
		and OnboardingRules.valid(Data.Onboarding)
		and DailyRules.valid(Data.DailyRewards, Data.TimedBoosts)
		and EggPetMigrateHelper.migrate(Data.EggPets)
		and EggPetValidationHelper.validate(Data.EggPets)
end

-- Functions --

-- ============================================================================
-- 1. PROFILE LOADING, MIGRATION & INCOME SETTLER BINDING
-- ============================================================================

--[=[
	Starts a player's ProfileStore session, validates and migrates saved schema fields,
	computes offline earnings, binds passive income settlers, and publishes PlayerDataReady.

	@param Context SessionContext -- Shared BossProgress session state.
	@param TargetPlayer Player -- Joining player.
]=]
function BossProgressSessionHelper.LoadProfile(Context: SessionContext, TargetPlayer: Player)
	if Context.loading[TargetPlayer] or Context.profiles[TargetPlayer] then
		return
	end
	Context.loading[TargetPlayer] = true
	const function Finish()
		Context.loading[TargetPlayer], Context.leaving[TargetPlayer] = nil, nil
	end
	const function FailLoad(Message: string)
		if TargetPlayer.Parent == Players and not Context.leaving[TargetPlayer] then
			TargetPlayer:Kick(Message)
		end
		Finish()
	end
	if Context.leaving[TargetPlayer] or TargetPlayer.Parent ~= Players then
		Finish()
		return
	end
	const StoreReady: boolean, Store: any = Context.ensureStore()
	if not StoreReady then
		Finish()
		return
	end

	const StartedSession: boolean, LoadedProfile: any = pcall(function()
		return Store:StartSessionAsync(tostring(TargetPlayer.UserId), {
			Cancel = function(): boolean
				return Context.leaving[TargetPlayer] == true or TargetPlayer.Parent ~= Players
			end,
		})
	end)
	if not StartedSession or LoadedProfile == nil then
		if not StartedSession then
			warn(`[BossProgress] profile load error for {TargetPlayer.UserId}: {tostring(LoadedProfile)}`)
		end
		FailLoad("Your data could not be loaded. Please rejoin.")
		return
	end

	const RawData = LoadedProfile.Data
	const HadOnboarding = type(RawData) == "table" and RawData.Onboarding ~= nil
	const HadUpgrades = type(RawData) == "table" and RawData.UpgradeProgress ~= nil
	const HadTrailGuide = type(RawData) == "table" and type(RawData.EggPets) == "table" and RawData.EggPets.trailGuideCompleted ~= nil

	const Prepared: boolean, PrepareError: any = pcall(function()
		LoadedProfile:AddUserId(TargetPlayer.UserId)
		LoadedProfile:Reconcile()
	end)
	if not Prepared then
		warn(`[BossProgress] malformed profile for {TargetPlayer.UserId}: {tostring(PrepareError)}`)
		LoadedProfile:EndSession()
		FailLoad("Your player data is invalid. Please rejoin.")
		return
	end
	if Context.leaving[TargetPlayer] or TargetPlayer.Parent ~= Players then
		LoadedProfile:EndSession()
		Finish()
		return
	end

	const Data = LoadedProfile.Data
	if not HadTrailGuide and type(Data.EggPets) == "table" then
		Data.EggPets.trailGuideCompleted = nil
	end
	Data.Settings = SettingsRules.reconcile(Data.Settings)
	Data.HasUsedBooster, Data.HasReturnedApexEgg = Data.HasUsedBooster == true, Data.HasReturnedApexEgg == true
	if not HadOnboarding then
		Data.Onboarding = OnboardingRules.template(LoadedProfile.SessionLoadCount > 1)
	end
	if not HadUpgrades and OnboardingRules.valid(Data.Onboarding) then
		const Upgrades: { [string]: any } = UpgradeEconomy.template()
		Upgrades.sled = if Data.Onboarding.sled then "OldSled" else "Plank"
		for _, Kind: string in { "height", "length", "dash" } do
			Upgrades[Kind] = if Data.Onboarding[Kind] then 1 else 0
		end
		Data.UpgradeProgress = Upgrades
	end

	const Count = if type(Data) == "table" then Data.BossesDefeated else nil
	if not IsProfileDataValid(Data, Count) then
		warn(`[BossProgress] invalid player data for {TargetPlayer.UserId}; leaving data unchanged`)
		LoadedProfile:EndSession()
		FailLoad("Your player data is invalid. Please rejoin.")
		return
	end
	if not LoadedProfile:IsActive() then
		FailLoad("Your data session ended. Please rejoin.")
		return
	end

	ReconcileLoadedOnboarding(Data)
	Data.EggPets.capacity = math.max(EggPetPools.template.capacity, Data.EggPets.capacity)
	for _, SavedEgg in Data.EggPets.eggs do
		SavedEgg.pet = EggPetIncomeHelper.regionalPet(SavedEgg.zone, SavedEgg.pet)
	end

	const JoinedAt = Workspace:GetServerTimeNow()
	const OfflineSeconds = if Data.OfflineIncomeAt > 0 then math.max(0, JoinedAt - Data.OfflineIncomeAt) else 0
	const MoneyMultiplier = if SchemaHelper.PassBonus(TargetPlayer, Data.Entitlements.Money) then 2 else 1
	const OfflineBalance = Data.OfflineEarnings + DailyRules.earningSeconds(OfflineSeconds, JoinedAt, Data.TimedBoosts.earningsUntil) * (EggPetIncomeHelper.activeIncome(Data.EggPets) / 100) * MoneyMultiplier
	if not (OfflineBalance >= 0 and OfflineBalance < math.huge) then
		LoadedProfile:EndSession()
		FailLoad("Your offline earnings could not be calculated. Please rejoin.")
		return
	end

	Data.OfflineEarnings, Data.OfflineIncomeAt = OfflineBalance, JoinedAt
	Context.profiles[TargetPlayer] = LoadedProfile
	ProgressAnalytics.watch(TargetPlayer, Data, LoadedProfile.SessionLoadCount == 1)
	RewardWallet.watch(TargetPlayer)

	local LastIncomeAt, IncomeStopped = os.clock(), false
	const function SettleIncome(Stop: boolean?, Silent: boolean?, Reserve: number?): number?
		if not IncomeStopped and LoadedProfile:IsActive() then
			const Now, ServerNow = os.clock(), Workspace:GetServerTimeNow()
			const EarnedSeconds = DailyRules.earningSeconds(math.max(0, Now - LastIncomeAt), ServerNow, Data.TimedBoosts.earningsUntil)
			const CurrentMultiplier = if SchemaHelper.PassBonus(TargetPlayer, Data.Entitlements.Money) then 2 else 1
			const NextCoins = Data.Coins + EarnedSeconds * EggPetIncomeHelper.activeIncome(Data.EggPets) * CurrentMultiplier
			if not (NextCoins >= 0 and NextCoins + (Reserve or 0) < math.huge) or (Reserve ~= nil and Reserve > 0 and NextCoins + Reserve <= NextCoins) then
				return nil
			end
			Data.Coins, Data.OfflineIncomeAt, LastIncomeAt, IncomeStopped = NextCoins, ServerNow, Now, Stop == true
			if Context.profiles[TargetPlayer] == LoadedProfile and not Silent then
				TargetPlayer:SetAttribute("Coins", Data.Coins)
			end
		end
		return Data.Coins
	end

	Context.incomeSettlers[TargetPlayer] = SettleIncome
	LoadedProfile.OnSave:Connect(function()
		ProgressAnalytics.flush(TargetPlayer)
		SettleIncome()
	end)
	LoadedProfile.OnLastSave:Connect(function()
		ProgressAnalytics.flush(TargetPlayer)
		SettleIncome(true)
	end)
	LoadedProfile.OnSessionEnd:Connect(function()
		if Context.profiles[TargetPlayer] == LoadedProfile then
			Context.clearState(TargetPlayer)
			if TargetPlayer.Parent == Players then
				TargetPlayer:Kick("Your data session ended. Please rejoin.")
			end
		end
	end)
	LoadedProfile.OnAfterSave:Connect(function()
		const Request = Context.saveRequests[TargetPlayer]
		if Context.profiles[TargetPlayer] == LoadedProfile and Request then
			Request.saving = false
		end
	end)

	SchemaHelper.ProjectHealth(TargetPlayer, Data)
	Context.setCount(TargetPlayer, Count)
	TargetPlayer:SetAttribute("PlayerSettingsJSON", HttpService:JSONEncode(Data.Settings))
	TargetPlayer:SetAttribute("Coins", Data.Coins)
	TargetPlayer:SetAttribute("OfflineEarnings", Data.OfflineEarnings)
	TargetPlayer:SetAttribute("GrowAllCredits", Data.GrowAllCredits)
	Finish()

	TargetPlayer:SetAttribute("Luck", Data.Luck)
	TargetPlayer:SetAttribute("HasUsedBooster", Data.HasUsedBooster)
	TargetPlayer:SetAttribute("HasReturnedApexEgg", Data.HasReturnedApexEgg)
	TargetPlayer:SetAttribute("FavoriteRewardClaimed", Data.FavoriteRewardClaimed == true)
	SchemaHelper.ProjectGear(TargetPlayer, Data.Gear)
	SchemaHelper.ProjectDaily(TargetPlayer, Data)
	SchemaHelper.ProjectOnboarding(TargetPlayer, Data)
	const Apex = Data.EggPets.pendingApex
	TargetPlayer:SetAttribute("ApexEggId", if Apex then Apex.id else nil)
	TargetPlayer:SetAttribute("ApexEggZone", if Apex then Apex.egg.zone else nil)
	TargetPlayer:SetAttribute("ApexEggRarity", if Apex then Apex.egg.rarity else nil)
	TargetPlayer:SetAttribute("ApexEggMutation", if Apex then Apex.egg.mutation else nil)
	TargetPlayer:SetAttribute("PlayerDataReady", true)
end

return BossProgressSessionHelper
