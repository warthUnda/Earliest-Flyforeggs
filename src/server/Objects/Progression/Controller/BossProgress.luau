--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService
const ServerScriptService = game:GetService("ServerScriptService") :: ServerScriptService
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const PackagesFolder = ReplicatedStorage:WaitForChild("Packages") :: Folder
const ServerPackages = ServerScriptService:WaitForChild("ServerPackages") :: Folder
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const SystemsConfigs = require(SharedFolder:WaitForChild("SystemsConfigs"))
const SharedUtilities = SharedFolder:WaitForChild("Utilities") :: Folder
const FlightCore = SharedUtilities:WaitForChild("Flight"):WaitForChild("Core") :: Folder
const EconomyCore = SharedUtilities:WaitForChild("Economy"):WaitForChild("Core") :: Folder
const EggsPetsCore = SharedUtilities:WaitForChild("EggsPets") :: Folder

-- Libraries --
const Charm = require(PackagesFolder:WaitForChild("Charm"))
const ProfileStore = require(ServerPackages:WaitForChild("profilestorev2"))
const EggPetRollHelper = require(EggsPetsCore.Rewards.EggPetRollHelper)
const RunSettlement = require(FlightCore:WaitForChild("RunSettlement"))
const GearRules = require(EconomyCore:WaitForChild("GearRules"))
const SchemaHelper = require(script.Parent:WaitForChild("BossProgressSchemaHelper"))
const SessionHelper = require(script.Parent:WaitForChild("BossProgressSessionHelper"))
const EconomyHelper = require(script.Parent:WaitForChild("BossProgressEconomyHelper"))
const GearHelper = require(script.Parent:WaitForChild("BossProgressGearHelper"))
const PersistenceHelper = require(script.Parent:WaitForChild("BossProgressPersistenceHelper"))
const SettingsHelper = require(script.Parent:WaitForChild("BossProgressSettingsHelper"))

-- Configs --
const CourseLayout = SystemsConfigs.CourseLayout
const DATASTORE_READY_TIMEOUT = 10 :: number
const STORE_NAME = if RunService:IsStudio() then "FlyForeverPlayerData_v1_Studio" else "FlyForeverPlayerData_v1"

export type PlayerData = SchemaHelper.PlayerData
type Profile = SchemaHelper.Profile
type StoreStatus = SchemaHelper.StoreStatus
type SaveRequest = SchemaHelper.SaveRequest
type IncomeSettler = SchemaHelper.IncomeSettler

-- Variables --
local Store = nil :: any
local StoreStatusValue = "pending" :: StoreStatus
local Started = false :: boolean

-- Tables --
const Profiles = {} :: { [Player]: Profile }
const SaveRequests = {} :: { [Player]: SaveRequest }
const IncomeSettlers = {} :: { [Player]: IncomeSettler }
const LastSettledRun = {} :: { [Player]: number }
const LastDailyRequest = {} :: { [Player]: number }
const LastSettingsSave = setmetatable({}, { __mode = "k" }) :: any
const SettingsBudgets = {} :: { [Player]: { at: number, tokens: number } }
const Loading = {} :: { [Player]: boolean }
const Leaving = {} :: { [Player]: boolean }
const Counts = Charm.atom({} :: { [Player]: number? })
const BossProgress = {}

-- Local Functions --
const function SetCount(TargetPlayer: Player, Value: number?)
	Counts(function(Current: { [Player]: number? }): { [Player]: number? }
		const NextCounts = table.clone(Current)
		NextCounts[TargetPlayer] = Value
		return NextCounts
	end)
	if CourseLayout.BossesEnabled then
		TargetPlayer:SetAttribute(SchemaHelper.PROFILE_ATTRIBUTE, Value)
	end
end

const function ClearState(TargetPlayer: Player)
	SchemaHelper.ClearPlayerState(TargetPlayer, Profiles, SaveRequests, IncomeSettlers, LastSettledRun, LastDailyRequest, SettingsBudgets, SetCount)
end

const function EnsureStore(): (boolean, any)
	if StoreStatusValue == "pending" then
		const Deadline = os.clock() + DATASTORE_READY_TIMEOUT
		while ProfileStore.DataStoreState == "NotReady" and os.clock() < Deadline do
			task.wait(0.1)
		end
		if StoreStatusValue == "pending" then
			const State = ProfileStore.DataStoreState
			if State == "Access" or (RunService:IsStudio() and State == "NoAccess") then
				Store, StoreStatusValue = ProfileStore.New(STORE_NAME, SchemaHelper.PROFILE_TEMPLATE), "ready"
			else
				if State == "NoAccess" then
					StoreStatusValue = "noAccess"
				end
				warn(`[BossProgress] DataStoreState={tostring(State)}; player data is unavailable`)
				return false, nil
			end
		end
	end
	return StoreStatusValue == "ready", Store
end

const function ReleasePlayer(TargetPlayer: Player)
	if Loading[TargetPlayer] then
		Leaving[TargetPlayer] = true
	end
	const ActiveProfile = Profiles[TargetPlayer]
	if not ActiveProfile then
		SetCount(TargetPlayer, nil)
		return
	end
	const Settler = IncomeSettlers[TargetPlayer]
	if Settler then
		Settler(true)
	end
	ClearState(TargetPlayer)
	ActiveProfile:EndSession()
end

const function GetData(TargetPlayer: Player): PlayerData?
	return BossProgress.dataOf(TargetPlayer)
end

const function ForwardSave(TargetPlayer: Player): boolean
	return BossProgress.save(TargetPlayer)
end

const SessionContext: SessionHelper.SessionContext = {
	profiles = Profiles,
	saveRequests = SaveRequests,
	incomeSettlers = IncomeSettlers,
	loading = Loading,
	leaving = Leaving,
	ensureStore = EnsureStore,
	clearState = ClearState,
	setCount = SetCount,
}

const EconomyContext: EconomyHelper.EconomyContext = {
	incomeSettlers = IncomeSettlers,
	lastSettledRun = LastSettledRun,
	lastDailyRequest = LastDailyRequest,
	dataOf = GetData,
	save = ForwardSave,
}

const PersistenceContext: PersistenceHelper.PersistenceContext = {
	profiles = Profiles,
	dataOf = GetData,
}

-- Functions --

-- ============================================================================
-- 1. PROFILE READERS, SAVES & BOSS HEALTH API
-- ============================================================================

--[=[
	Returns the active defeated boss count for a connected player, or nil if unavailable.

	@param TargetPlayer Player -- Player to query.
	@return number? -- Defeated boss count [0..4].
]=]
function BossProgress.countOf(TargetPlayer: Player): number?
	const Current, ActiveProfile = Counts()[TargetPlayer], Profiles[TargetPlayer]
	return if ActiveProfile == nil or Leaving[TargetPlayer] or TargetPlayer.Parent ~= Players or not ActiveProfile:IsActive() then nil else Current
end

--[=[
	Returns a player's active mutable profile data table, or nil while loading/disconnected.

	@param TargetPlayer Player -- Player to query.
	@return PlayerData? -- Live profile data table.
]=]
function BossProgress.dataOf(TargetPlayer: Player): PlayerData?
	return if BossProgress.countOf(TargetPlayer) == nil then nil else Profiles[TargetPlayer].Data
end

--[=[
	Checks whether an owned GamePass entitlement applies to a player.

	@param TargetPlayer Player -- Player to evaluate.
	@param Owned boolean -- Saved entitlement flag.
	@return boolean -- True when pass bonus is active.
]=]
function BossProgress.passBonus(TargetPlayer: Player, Owned: boolean): boolean
	return SchemaHelper.PassBonus(TargetPlayer, Owned)
end

--[=[
	Marks a player's profile dirty for throttled background saving.

	@param TargetPlayer Player -- Player whose profile mutated.
	@return boolean -- True when marked dirty.
]=]
function BossProgress.save(TargetPlayer: Player): boolean
	if BossProgress.dataOf(TargetPlayer) == nil then
		return false
	end
	const Request = SaveRequests[TargetPlayer]
	if Request then
		Request.dirty = true
	else
		SaveRequests[TargetPlayer] = { dirty = true, saving = false, nextAt = 0 }
	end
	return true
end

--[=[
	Returns a player's remaining health for a specific boss when BossesEnabled is active.

	@param TargetPlayer Player -- Player to query.
	@param BossId number -- Boss index (1..4).
	@param MaxHealth number -- Authored boss maximum health.
	@return number? -- Current boss health, or nil if bosses are disabled/unloaded.
]=]
function BossProgress.healthOf(TargetPlayer: Player, BossId: number, MaxHealth: number): number?
	const Count = if CourseLayout.BossesEnabled then BossProgress.countOf(TargetPlayer) else nil
	if Count == nil then
		return nil
	end
	return if BossId <= Count then 0 elseif BossId == Count + 1 then Profiles[TargetPlayer].Data.BossHealth[tostring(BossId)] or MaxHealth else MaxHealth
end

--[=[
	Applies validated impact damage to the player's next undefeated boss.

	@param TargetPlayer Player -- Attacking player.
	@param BossId number -- Target boss index (1..4).
	@param Amount number -- Positive impact speed damage.
	@param MaxHealth number -- Authored boss maximum health.
	@return number? -- Remaining boss health, or nil if rejected.
	@return boolean -- True when this hit defeated the boss.
]=]
function BossProgress.damage(TargetPlayer: Player, BossId: number, Amount: number, MaxHealth: number): (number?, boolean)
	const Count = if CourseLayout.BossesEnabled then BossProgress.countOf(TargetPlayer) else nil
	if Count == nil or type(BossId) ~= "number" or BossId % 1 ~= 0 or BossId < 1 or BossId > SchemaHelper.MAX_BOSSES or BossId ~= Count + 1 or not SchemaHelper.PositiveFinite(Amount) or not SchemaHelper.PositiveFinite(MaxHealth) then
		return nil, false
	end
	const Data, Key = Profiles[TargetPlayer].Data, tostring(BossId)
	const Health = math.max(0, (Data.BossHealth[Key] or MaxHealth) - Amount)
	const Defeated = Health == 0
	Data.BossHealth[Key] = if Defeated then nil else Health
	if Defeated then
		Data.BossesDefeated = Count + 1
	end
	SchemaHelper.ProjectHealth(TargetPlayer, Data)
	SetCount(TargetPlayer, Data.BossesDefeated)
	BossProgress.save(TargetPlayer)
	return Health, Defeated
end

-- ============================================================================
-- 2. ECONOMY, DURABLE PERSISTENCE & LIFECYCLE FACADE
-- ============================================================================

--[=[
	Settles accrued passive pet income into a player's live coin balance.

	@param TargetPlayer Player -- Player to settle.
	@return number? -- Updated coin balance, or nil if unavailable.
]=]
function BossProgress.settlePetIncome(TargetPlayer: Player): number?
	return if BossProgress.dataOf(TargetPlayer) == nil then nil else IncomeSettlers[TargetPlayer]()
end

--[=[
	Returns a player's effective hatch Luck including any active timed 2x Luck boost.

	@param TargetPlayer Player -- Player hatching or planting an egg.
	@return number -- Effective hatch Luck scalar.
]=]
function BossProgress.hatchLuck(TargetPlayer: Player): number
	const Data = BossProgress.dataOf(TargetPlayer)
	return if Data then EggPetRollHelper.hatchLuck(Data.Luck, Data.TimedBoosts.luckUntil, Workspace:GetServerTimeNow()) else 1
end

--[=[
	Waits for durable persistence of a claimed Apex egg ID.

	@param TargetPlayer Player -- Owning player.
	@param EggId string -- Pending or planted Apex egg ID.
	@return boolean -- True when durably saved.
]=]
function BossProgress.awaitApexSaved(TargetPlayer: Player, EggId: string): boolean
	return PersistenceHelper.AwaitApexSaved(PersistenceContext, TargetPlayer, EggId)
end

--[=[
	Advances onboarding state in response to gameplay milestones.

	@param TargetPlayer Player -- Player triggering the event.
	@param EventName string -- Event identifier.
	@param TargetId string? -- Optional egg/pet ID.
	@return boolean -- True when stage advanced.
]=]
function BossProgress.onboardingEvent(TargetPlayer: Player, EventName: string, TargetId: string?): boolean
	return GearHelper.OnboardingEvent(EconomyContext, TargetPlayer, EventName, TargetId)
end

--[=[
	Purchases and applies a station upgrade track step.

	@param TargetPlayer Player -- Purchasing player.
	@param Kind string -- Upgrade track name.
	@param NextValue number | string -- Target level or sled ID.
	@param Apply () -> boolean -- Station mutation callback.
	@return boolean -- True when purchased.
]=]
function BossProgress.purchaseUpgrade(TargetPlayer: Player, Kind: string, NextValue: number | string, Apply: () -> boolean): boolean
	return GearHelper.PurchaseUpgrade(EconomyContext, TargetPlayer, Kind, NextValue, Apply)
end

--[=[
	Claims accumulated offline earnings into Coins.

	@param TargetPlayer Player -- Claiming player.
	@return number -- Claimed coin amount.
]=]
function BossProgress.claimOfflineEarnings(TargetPlayer: Player): number
	return EconomyHelper.ClaimOfflineEarnings(EconomyContext, TargetPlayer)
end

--[=[
	Claims the one-time community favorite coin reward.

	@param TargetPlayer Player -- Claiming player.
	@return boolean -- True when claimed.
]=]
function BossProgress.claimFavoriteReward(TargetPlayer: Player): boolean
	return EconomyHelper.ClaimFavoriteReward(EconomyContext, TargetPlayer)
end

--[=[
	Grants permanent Luck from completing a ring chain.

	@param TargetPlayer Player -- Player completing the ring chain.
	@return boolean -- True when granted.
]=]
function BossProgress.grantRingLuck(TargetPlayer: Player): boolean
	return EconomyHelper.GrantRingLuck(EconomyContext, TargetPlayer)
end

--[=[
	Claims the current UTC day's daily login reward.

	@param TargetPlayer Player -- Claiming player.
	@param Day number -- 1-based cycle day.
	@return boolean -- True when claimed.
	@return string -- Status message.
]=]
function BossProgress.claimDailyReward(TargetPlayer: Player, Day: number): (boolean, string)
	return EconomyHelper.ClaimDailyReward(EconomyContext, TargetPlayer, Day)
end

--[=[
	Settles a completed flight run's cash, luck, and personal bests.

	@param TargetPlayer Player -- Gliding player.
	@param RunId number -- Run identifier.
	@param Stats RunSettlement.Stats -- Flight metrics.
	@param TargetDistance number -- Finish line distance.
	@return RunSettlement.Result? -- Settlement result.
]=]
function BossProgress.settleRun(TargetPlayer: Player, RunId: number, Stats: RunSettlement.Stats, TargetDistance: number): RunSettlement.Result?
	return EconomyHelper.SettleRun(EconomyContext, TargetPlayer, RunId, Stats, TargetDistance)
end

--[=[
	Idempotently grants and durably saves a Marketplace purchase or pass entitlement.

	@param TargetPlayer Player -- Purchasing player.
	@param PurchaseId string -- Receipt or entitlement key.
	@param Grant (PlayerData) -> () -- Synchronous grant callback.
	@return Enum.ProductPurchaseDecision -- Durable purchase decision.
]=]
function BossProgress.processPurchase(TargetPlayer: Player, PurchaseId: string, Grant: (PlayerData) -> ()): Enum.ProductPurchaseDecision
	return PersistenceHelper.ProcessPurchase(PersistenceContext, TargetPlayer, PurchaseId, Grant)
end

--[=[
	Applies and durably saves a gift credit/intent state mutation.

	@param TargetPlayer Player -- Mutating player.
	@param Change (PlayerData) -> () -- Gift mutation callback.
	@return boolean -- True once durably saved.
]=]
function BossProgress.updateGiftState(TargetPlayer: Player, Change: (PlayerData) -> ()): boolean
	return PersistenceHelper.UpdateGiftState(PersistenceContext, TargetPlayer, Change)
end

--[=[
	Checks whether a gift credit's recipient UserId is confirmed in LastSavedData.

	@param TargetPlayer Player -- Sender player.
	@param CreditId string -- Gift credit ID.
	@param TargetId number -- Expected recipient UserId.
	@return boolean -- True when durably saved.
]=]
function BossProgress.giftRecipientSaved(TargetPlayer: Player, CreditId: string, TargetId: number): boolean
	return PersistenceHelper.GiftRecipientSaved(PersistenceContext, TargetPlayer, CreditId, TargetId)
end

--[=[
	Equips an owned glider or booster in the player's Gear profile state.

	@param TargetPlayer Player -- Owning player.
	@param Kind GearRules.Kind -- "gliders" or "boosters".
	@param ItemId string -- Item identifier.
	@return boolean -- True when equipped.
]=]
function BossProgress.equipGear(TargetPlayer: Player, Kind: GearRules.Kind, ItemId: string): boolean
	return GearHelper.EquipGear(EconomyContext, TargetPlayer, Kind, ItemId)
end

--[=[
	Purchases a glider or booster with coins.

	@param TargetPlayer Player -- Purchasing player.
	@param Kind GearRules.Kind -- "gliders" or "boosters".
	@param ItemId string -- Item identifier.
	@return boolean -- True when owned or purchased.
]=]
function BossProgress.buyGear(TargetPlayer: Player, Kind: GearRules.Kind, ItemId: string): boolean
	return GearHelper.BuyGear(EconomyContext, TargetPlayer, Kind, ItemId)
end

--[=[
	Starts ProfileStore session loading, settings updates, daily reward callbacks,
	and the 3-second passive income / save flush heartbeat.
]=]
function BossProgress.start()
	if Started then
		return
	end
	Started = true
	SettingsHelper.StartRuntime({
		storeName = STORE_NAME,
		profiles = Profiles,
		saveRequests = SaveRequests,
		settingsBudgets = SettingsBudgets,
		lastSettingsSave = LastSettingsSave,
		sessionContext = SessionContext,
		dataOf = GetData,
		save = ForwardSave,
		settlePetIncome = BossProgress.settlePetIncome,
		claimDailyReward = BossProgress.claimDailyReward,
		releasePlayer = ReleasePlayer,
	})
end

return BossProgress
