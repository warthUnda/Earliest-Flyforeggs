--!strict
--!native
--!optimize 2

-- Services --
const HttpService = game:GetService("HttpService") :: HttpService
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const SystemsConfigs = require(SharedFolder:WaitForChild("SystemsConfigs"))
const SharedUtilities = SharedFolder:WaitForChild("Utilities") :: Folder
const FlightCore = SharedUtilities:WaitForChild("Flight"):WaitForChild("Core") :: Folder
const EconomyCore = SharedUtilities:WaitForChild("Economy"):WaitForChild("Core") :: Folder
const EggsPetsCore = SharedUtilities:WaitForChild("EggsPets") :: Folder

-- Libraries --
const EggPetPools = require(EggsPetsCore.info.EggPetPools)
const RunSettlement = require(FlightCore:WaitForChild("RunSettlement"))
const GearRules = require(EconomyCore:WaitForChild("GearRules"))
const UpgradeEconomy = require(EconomyCore:WaitForChild("UpgradeEconomy"))
const OnboardingRules = require(EconomyCore:WaitForChild("OnboardingRules"))
const DailyRules = require(EconomyCore:WaitForChild("DailyRewardRules"))
const ProgressAnalyticsRules = require(EconomyCore:WaitForChild("ProgressAnalyticsRules"))
const SettingsRules = require(EconomyCore:WaitForChild("PlayerSettingsRules"))
const RewardWallet = require(script.Parent:WaitForChild("RewardWallet"))
const ProgressAnalytics = require(script.Parent:WaitForChild("ProgressAnalytics"))

-- Configs --
const CourseLayout = SystemsConfigs.CourseLayout
const MAX_BOSSES = 4 :: number
const PROFILE_ATTRIBUTE = "BossesDefeated" :: string

export type Profile = any
export type StoreStatus = "pending" | "ready" | "noAccess"
export type SaveRequest = {
	dirty: boolean,
	saving: boolean,
	nextAt: number,
}
export type IncomeSettler = (boolean?, boolean?, number?) -> number?

export type PlayerData = {
	Settings: { [string]: any },
	BossesDefeated: number,
	BossHealth: { [string]: number },
	EggPets: EggPetPools.Data,
	Coins: number,
	OfflineIncomeAt: number,
	OfflineEarnings: number,
	Luck: number,
	HasUsedBooster: boolean,
	HasReturnedApexEgg: boolean,
	FavoriteRewardClaimed: boolean,
	PurchaseIds: { [string]: boolean },
	Entitlements: { Growth: boolean, Money: boolean, LuckGain: boolean },
	PremiumEggs: number,
	EarnedPremiumEggs: number,
	InstantGrowthCredits: number,
	GrowAllCredits: number,
	GiftCredits: { [string]: { offer: string, targetId: number, dispatched: boolean } },
	GiftIntents: { [string]: { offer: string, targetId: number, token: string } },
	GiftAmbiguous: { [string]: boolean },
	GiftStateVersion: number,
	RunBests: RunSettlement.Stats,
	Gear: GearRules.Data,
	UpgradeProgress: { sled: string, height: number, length: number, dash: number },
	DailyRewards: DailyRules.Progress,
	TimedBoosts: DailyRules.Boosts,
	Onboarding: OnboardingRules.Data,
	ProgressAnalytics: ProgressAnalyticsRules.State,
}

const PROFILE_TEMPLATE = {
	BossesDefeated = 0,
	BossHealth = {},
	EggPets = EggPetPools.template,
	Coins = 0,
	OfflineIncomeAt = 0,
	OfflineEarnings = 0,
	Luck = 1,
	HasUsedBooster = false,
	HasReturnedApexEgg = false,
	FavoriteRewardClaimed = false,
	PurchaseIds = {},
	Entitlements = { Growth = false, Money = false, LuckGain = false },
	PremiumEggs = 0,
	EarnedPremiumEggs = 0,
	InstantGrowthCredits = 0,
	GrowAllCredits = 0,
	GiftCredits = {},
	GiftIntents = {},
	GiftAmbiguous = {},
	GiftStateVersion = 0,
	RunBests = RunSettlement.Zero,
	Gear = GearRules.template(),
	UpgradeProgress = UpgradeEconomy.template(),
	DailyRewards = { claimed = 0, lastClaimDay = -1 },
	TimedBoosts = { luckUntil = 0, earningsUntil = 0 },
	Onboarding = OnboardingRules.template(),
	ProgressAnalytics = ProgressAnalyticsRules.template(),
	Settings = SettingsRules.reconcile(nil),
}

-- Tables --
const BossProgressSchemaHelper = {
	MAX_BOSSES = MAX_BOSSES,
	PROFILE_ATTRIBUTE = PROFILE_ATTRIBUTE,
	PROFILE_TEMPLATE = PROFILE_TEMPLATE,
}

-- Functions --

-- ============================================================================
-- 1. DATA VALIDATORS & ATTRIBUTE PROJECTIONS
-- ============================================================================

--[=[
	Evaluates whether a player receives an owned GamePass bonus (suppressing saved
	passes for the dedicated Studio fresh-player test UserId).

	@param TargetPlayer Player -- Player to check.
	@param Owned boolean -- Saved entitlement flag.
	@return boolean -- True when the pass bonus applies.
]=]
function BossProgressSchemaHelper.PassBonus(TargetPlayer: Player, Owned: boolean): boolean
	return Owned and not (RunService:IsStudio() and TargetPlayer.UserId == 9417785376)
end

--[=[
	Checks whether a number is strictly positive and finite.

	@param Value any -- Candidate value.
	@return boolean -- True when finite and > 0.
]=]
function BossProgressSchemaHelper.PositiveFinite(Value: any): boolean
	return type(Value) == "number" and Value > 0 and Value < math.huge
end

--[=[
	Validates a player's BossesDefeated integer count [0..MAX_BOSSES].

	@param Value any -- Candidate boss count.
	@return boolean -- True when valid.
]=]
function BossProgressSchemaHelper.ValidCount(Value: any): boolean
	return type(Value) == "number" and Value >= 0 and Value <= MAX_BOSSES and math.floor(Value) == Value
end

--[=[
	Validates a player's saved BossHealth table.

	@param Health any -- Candidate health map.
	@return boolean -- True when valid.
]=]
function BossProgressSchemaHelper.ValidHealth(Health: any): boolean
	if type(Health) ~= "table" then
		return false
	end
	for Key: any, Value: any in Health do
		if
			type(Key) ~= "string"
			or not string.match(Key, "^[1-4]$")
			or not BossProgressSchemaHelper.PositiveFinite(Value)
		then
			return false
		end
	end
	return true
end

--[=[
	Validates core coin, offline earnings, and receipt ledger fields on a profile.

	@param Data any -- Candidate profile data.
	@return boolean -- True when valid.
]=]
function BossProgressSchemaHelper.ValidEconomy(Data: any): boolean
	if type(Data.Coins) ~= "number" or Data.Coins < 0 or Data.Coins >= math.huge or Data.Coins ~= Data.Coins then
		return false
	end
	if type(Data.OfflineIncomeAt) ~= "number" or not (Data.OfflineIncomeAt >= 0 and Data.OfflineIncomeAt < math.huge) then
		return false
	end
	if type(Data.OfflineEarnings) ~= "number" or not (Data.OfflineEarnings >= 0 and Data.OfflineEarnings < math.huge) then
		return false
	end
	if type(Data.PurchaseIds) ~= "table" then
		return false
	end
	for Id: any, Granted: any in Data.PurchaseIds do
		if type(Id) ~= "string" or Id == "" or Granted ~= true then
			return false
		end
	end
	return true
end

--[=[
	Projects owned and equipped glider/booster gear onto Player attributes.

	@param TargetPlayer Player -- Owning player.
	@param Gear GearRules.Data -- Gear profile state.
]=]
function BossProgressSchemaHelper.ProjectGear(TargetPlayer: Player, Gear: GearRules.Data)
	TargetPlayer:SetAttribute("OwnedGliders", HttpService:JSONEncode(Gear.gliders.owned))
	TargetPlayer:SetAttribute("OwnedBoosters", HttpService:JSONEncode(Gear.boosters.owned))
	TargetPlayer:SetAttribute("EquippedGliderId", Gear.gliders.selected)
	TargetPlayer:SetAttribute("EquippedBoosterId", if Gear.boosters.selected ~= "" then Gear.boosters.selected else nil)
end

--[=[
	Projects onboarding stage and active tutorial egg/pet IDs onto Player attributes.

	@param TargetPlayer Player -- Owning player.
	@param Data any -- Loaded profile data.
]=]
function BossProgressSchemaHelper.ProjectOnboarding(TargetPlayer: Player, Data: any)
	TargetPlayer:SetAttribute("OnboardingEggId", if Data.Onboarding.eggId ~= "" then Data.Onboarding.eggId else nil)
	TargetPlayer:SetAttribute("OnboardingPetId", if Data.Onboarding.petId ~= "" then Data.Onboarding.petId else nil)
	TargetPlayer:SetAttribute("OnboardingStage", Data.Onboarding.step)
	TargetPlayer:SetAttribute("OnboardingComplete", Data.Onboarding.step == "Complete")
end

--[=[
	Projects daily reward claims and timed boost expiration timestamps onto Player attributes.

	@param TargetPlayer Player -- Owning player.
	@param Data any -- Loaded profile data.
]=]
function BossProgressSchemaHelper.ProjectDaily(TargetPlayer: Player, Data: any)
	TargetPlayer:SetAttribute("DailyClaims", Data.DailyRewards.claimed)
	TargetPlayer:SetAttribute("DailyLastClaimDay", Data.DailyRewards.lastClaimDay)
	TargetPlayer:SetAttribute("LuckBoostUntil", Data.TimedBoosts.luckUntil)
	TargetPlayer:SetAttribute("EarningsBoostUntil", Data.TimedBoosts.earningsUntil)
end

--[=[
	Projects per-boss remaining health attributes onto the Player when bosses are enabled.

	@param TargetPlayer Player -- Owning player.
	@param Data any -- Loaded profile data.
]=]
function BossProgressSchemaHelper.ProjectHealth(TargetPlayer: Player, Data: any)
	if not CourseLayout.BossesEnabled then
		return
	end
	const Course = Workspace:FindFirstChild("BossCourse")
	for BossId = 1, MAX_BOSSES do
		const FoundBoss = if Course then Course:FindFirstChild(`Boss{BossId}`) else nil
		const RawMax = if FoundBoss then FoundBoss:GetAttribute("MaxHealth") else nil
		const MaxHealth = if BossProgressSchemaHelper.PositiveFinite(RawMax) then RawMax :: number else 10000
		const Health = if BossId <= Data.BossesDefeated
			then 0
			elseif BossId == Data.BossesDefeated + 1 then Data.BossHealth[tostring(BossId)] or MaxHealth
			else MaxHealth
		TargetPlayer:SetAttribute(`Boss{BossId}Health`, Health)
	end
end

--[=[
	Clears all player session maps, wallet/analytics observers, and replicated profile attributes.

	@param TargetPlayer Player -- Leaving or invalidated player.
	@param Profiles { [Player]: Profile } -- Active profile map.
	@param SaveRequests { [Player]: SaveRequest } -- Active save request map.
	@param IncomeSettlers { [Player]: IncomeSettler } -- Active income settler map.
	@param LastSettledRun { [Player]: number } -- Run settlement map.
	@param LastDailyRequest { [Player]: number } -- Daily reward cooldown map.
	@param SettingsBudgets { [Player]: { at: number, tokens: number } } -- Settings rate-limit map.
	@param SetCount (Player, number?) -> () -- Boss count atom updater.
]=]
function BossProgressSchemaHelper.ClearPlayerState(
	TargetPlayer: Player,
	Profiles: { [Player]: Profile },
	SaveRequests: { [Player]: SaveRequest },
	IncomeSettlers: { [Player]: IncomeSettler },
	LastSettledRun: { [Player]: number },
	LastDailyRequest: { [Player]: number },
	SettingsBudgets: { [Player]: { at: number, tokens: number } },
	SetCount: (Player, number?) -> ()
)
	ProgressAnalytics.stop(TargetPlayer)
	RewardWallet.stop(TargetPlayer)
	Profiles[TargetPlayer] = nil
	SaveRequests[TargetPlayer] = nil
	IncomeSettlers[TargetPlayer] = nil
	LastSettledRun[TargetPlayer] = nil
	LastDailyRequest[TargetPlayer] = nil
	SettingsBudgets[TargetPlayer] = nil

	for _, AttrName: string in {
		"DailyClaims",
		"DailyLastClaimDay",
		"LuckBoostUntil",
		"EarningsBoostUntil",
		"Coins",
		"OfflineEarnings",
		"Luck",
		"HasUsedBooster",
		"HasReturnedApexEgg",
		"FavoriteRewardClaimed",
		"ApexEggId",
		"ApexEggZone",
		"ApexEggRarity",
		"ApexEggMutation",
		"OnboardingStage",
		"OnboardingComplete",
		"OnboardingEggId",
		"OnboardingPetId",
		"OwnsGrowth",
		"OwnsMoney",
		"OwnsLuckGain",
		"PremiumEggs",
		"EarnedPremiumEggs",
		"InstantGrowthCredits",
		"GrowAllCredits",
		"GiftCreditsJSON",
		"OwnedGliders",
		"OwnedBoosters",
		"EquippedGliderId",
		"EquippedBoosterId",
	} do
		TargetPlayer:SetAttribute(AttrName, nil)
	end
	TargetPlayer:SetAttribute("PlayerDataReady", false)
	for BossId = 1, MAX_BOSSES do
		TargetPlayer:SetAttribute(`Boss{BossId}Health`, nil)
	end
	SetCount(TargetPlayer, nil)
end

return BossProgressSchemaHelper
