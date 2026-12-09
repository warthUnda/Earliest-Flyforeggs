--!strict
--!native
--!optimize 2

-- Services --
const HttpService = game:GetService("HttpService") :: HttpService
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
const RunSettlement = require(FlightCore:WaitForChild("RunSettlement"))
const RingChainRules = require(FlightCore:WaitForChild("RingChainRules"))
const DailyRules = require(EconomyCore:WaitForChild("DailyRewardRules"))
const RewardWallet = require(script.Parent:WaitForChild("RewardWallet"))
const SchemaHelper = require(script.Parent:WaitForChild("BossProgressSchemaHelper"))

-- Configs --
type PlayerData = SchemaHelper.PlayerData
type IncomeSettler = SchemaHelper.IncomeSettler

export type EconomyContext = {
	incomeSettlers: { [Player]: IncomeSettler },
	lastSettledRun: { [Player]: number },
	lastDailyRequest: { [Player]: number },
	dataOf: (Player) -> PlayerData?,
	save: (Player) -> boolean,
}

-- Tables --
const BossProgressEconomyHelper = {}

-- Functions --

-- ============================================================================
-- 1. REWARD CLAIMS & FLIGHT RUN SETTLEMENT
-- ============================================================================

--[=[
	Claims accumulated offline earnings into the player's live coin balance.

	@param Context EconomyContext -- Shared BossProgress economy state.
	@param TargetPlayer Player -- Player claiming offline earnings.
	@return number -- Claimed coin amount (0 when unavailable).
]=]
function BossProgressEconomyHelper.ClaimOfflineEarnings(Context: EconomyContext, TargetPlayer: Player): number
	const Data = Context.dataOf(TargetPlayer)
	if not Data or Data.OfflineEarnings <= 0 then
		return 0
	end
	const Amount = Data.OfflineEarnings
	const Settler = Context.incomeSettlers[TargetPlayer]
	if not Settler or Settler(nil, true, Amount) == nil then
		return 0
	end
	Data.OfflineEarnings = 0
	RewardWallet.award(TargetPlayer, Amount, 0)
	Data.Coins += Amount
	TargetPlayer:SetAttribute("OfflineEarnings", 0)
	TargetPlayer:SetAttribute("Coins", Data.Coins)
	Context.save(TargetPlayer)
	return Amount
end

--[=[
	Claims the one-time $10,000,000 community favorite reward.

	@param Context EconomyContext -- Shared BossProgress economy state.
	@param TargetPlayer Player -- Player claiming the favorite reward.
	@return boolean -- True when granted.
]=]
function BossProgressEconomyHelper.ClaimFavoriteReward(Context: EconomyContext, TargetPlayer: Player): boolean
	const Data = Context.dataOf(TargetPlayer)
	const Amount = 10000000 :: number
	const Settler = Context.incomeSettlers[TargetPlayer]
	if not Data or Data.FavoriteRewardClaimed or not Settler or Settler(nil, true, Amount) == nil then
		return false
	end
	Data.FavoriteRewardClaimed = true
	Data.Coins += Amount
	TargetPlayer:SetAttribute("FavoriteRewardClaimed", true)
	TargetPlayer:SetAttribute("Coins", Data.Coins)
	Context.save(TargetPlayer)
	return true
end

--[=[
	Awards permanent Luck for completing an aerial ring chain.

	@param Context EconomyContext -- Shared BossProgress economy state.
	@param TargetPlayer Player -- Player completing the ring chain.
	@return boolean -- True when granted.
]=]
function BossProgressEconomyHelper.GrantRingLuck(Context: EconomyContext, TargetPlayer: Player): boolean
	const Data = Context.dataOf(TargetPlayer)
	const Amount = RingChainRules.Luck
	if not Data or not (Data.Luck + Amount > Data.Luck and Data.Luck + Amount < math.huge) then
		return false
	end
	RewardWallet.award(TargetPlayer, 0, Amount)
	Data.Luck += Amount
	TargetPlayer:SetAttribute("Luck", Data.Luck)
	Context.save(TargetPlayer)
	return true
end

--[=[
	Claims the current UTC day's daily login reward while idle at station.

	@param Context EconomyContext -- Shared BossProgress economy state.
	@param TargetPlayer Player -- Player claiming the daily reward.
	@param Day number -- Expected 1-based reward cycle day.
	@return boolean -- True when claimed.
	@return string -- Status message for UI feedback.
]=]
function BossProgressEconomyHelper.ClaimDailyReward(
	Context: EconomyContext,
	TargetPlayer: Player,
	Day: number
): (boolean, string)
	const Data = Context.dataOf(TargetPlayer)
	const Now = Workspace:GetServerTimeNow()
	if not Data then
		return false, "Your rewards are still loading."
	end
	if Data.Onboarding.step ~= "Complete" then
		return false, "Finish your first flights to unlock daily rewards."
	end
	if TargetPlayer:GetAttribute("UiAtStation") ~= true then
		return false, "Return to your station to claim daily rewards."
	end
	if Now - (Context.lastDailyRequest[TargetPlayer] or 0) < 0.5 then
		return false, "Please wait a moment before trying again."
	end
	Context.lastDailyRequest[TargetPlayer] = Now

	if Day ~= DailyRules.day(Data.DailyRewards) or not DailyRules.claimable(Data.DailyRewards, Now) then
		return false, "Your next daily reward unlocks at midnight UTC."
	end
	if Data.DailyRewards.claimed >= 9007199254740990 then
		return false, "Your daily rewards could not be updated."
	end

	const Reward = DailyRules.Rewards[Day]
	const LuckGain = if Reward.kind == "luck" then (Reward.amount :: number) * 10 else 0
	const CoinGain = if Reward.kind == "coins" then Reward.amount :: number else 0
	const PremiumGain = if Reward.kind == "premiumEgg" then Reward.amount :: number else 0
	if Data.PremiumEggs + Data.EarnedPremiumEggs + PremiumGain > 9007199254740991 then
		return false, "Your reward could not be added."
	end
	const Settler = Context.incomeSettlers[TargetPlayer]
	if not (Data.Luck + LuckGain < math.huge) or (LuckGain > 0 and Data.Luck + LuckGain <= Data.Luck) or not Settler or Settler(nil, true, CoinGain) == nil then
		return false, "Your reward could not be added."
	end

	Data.EarnedPremiumEggs += PremiumGain
	RewardWallet.award(TargetPlayer, CoinGain, LuckGain)
	Data.Luck += LuckGain
	Data.Coins += CoinGain
	if Reward.kind == "luckBoost" then
		Data.TimedBoosts.luckUntil = math.max(Now, Data.TimedBoosts.luckUntil) + (Reward.amount :: number)
	elseif Reward.kind == "earningsBoost" then
		Data.TimedBoosts.earningsUntil = math.max(Now, Data.TimedBoosts.earningsUntil) + (Reward.amount :: number)
	end

	Data.DailyRewards.claimed += 1
	Data.DailyRewards.lastClaimDay = math.floor(Now / 86400)
	TargetPlayer:SetAttribute("PremiumEggs", Data.PremiumEggs)
	TargetPlayer:SetAttribute("EarnedPremiumEggs", Data.EarnedPremiumEggs)
	TargetPlayer:SetAttribute("Coins", Data.Coins)
	TargetPlayer:SetAttribute("Luck", Data.Luck)
	SchemaHelper.ProjectDaily(TargetPlayer, Data)
	Context.save(TargetPlayer)
	return true, "Claimed " .. string.gsub(Reward.text, "\n", " ") .. "!"
end

--[=[
	Settles a completed flight run's cash, luck, personal bests, and UiRunResult payload.

	@param Context EconomyContext -- Shared BossProgress economy state.
	@param TargetPlayer Player -- Player completing the flight run.
	@param RunId number -- Monotonic run ID.
	@param Stats RunSettlement.Stats -- Validated flight metrics.
	@param TargetDistance number -- Total course finish distance.
	@return RunSettlement.Result? -- Settlement summary, or nil if rejected.
]=]
function BossProgressEconomyHelper.SettleRun(
	Context: EconomyContext,
	TargetPlayer: Player,
	RunId: number,
	Stats: RunSettlement.Stats,
	TargetDistance: number
): RunSettlement.Result?
	const Data = Context.dataOf(TargetPlayer)
	if not Data or RunId <= (Context.lastSettledRun[TargetPlayer] or 0) then
		return nil
	end

	local Income = EggPetIncomeHelper.activeIncome(Data.EggPets) * (75 / 104)
	if Data.TimedBoosts.earningsUntil > Workspace:GetServerTimeNow() then
		Income = math.max(1, Income) * 2
	end
	if SchemaHelper.PassBonus(TargetPlayer, Data.Entitlements.Money) then
		Income = math.max(1, Income) * 2
	end

	const LuckMultiplier = if SchemaHelper.PassBonus(TargetPlayer, Data.Entitlements.LuckGain) and TargetPlayer:GetAttribute("PaidRandomAllowed") == true then 2 else 1
	const Result = RunSettlement.calculate(RunId, Stats, Data.RunBests, Income, TargetDistance, Data.Luck, LuckMultiplier)
	if not Result or not (Data.Coins + Result.total < math.huge) then
		return nil
	end

	const Encoded: boolean, JsonResult: any = pcall(HttpService.JSONEncode, HttpService, Result)
	if not Encoded then
		return nil
	end
	const Settler = Context.incomeSettlers[TargetPlayer]
	if not Settler or Settler(nil, true, Result.total) == nil then
		return nil
	end

	Context.lastSettledRun[TargetPlayer] = RunId
	if Data.Onboarding.step == "FlyFirst" or Data.Onboarding.step == "FlySecond" or Data.Onboarding.step == "FlyThird" then
		Data.Onboarding.successfulRun = true
	end
	Data.RunBests = Result.bests
	RewardWallet.award(TargetPlayer, Result.total, Result.luckGain, RunId)
	Data.Coins += Result.total
	Data.Luck = Result.luckTotal
	TargetPlayer:SetAttribute("Coins", Data.Coins)
	TargetPlayer:SetAttribute("Luck", Data.Luck)
	TargetPlayer:SetAttribute("UiRunResult", JsonResult)
	Context.save(TargetPlayer)
	return Result
end

return BossProgressEconomyHelper
