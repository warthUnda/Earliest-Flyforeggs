--!strict
--!native
--!optimize 2

-- Services --
const AnalyticsService = game:GetService("AnalyticsService") :: AnalyticsService
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const EconomyCore = SharedFolder:WaitForChild("Utilities"):WaitForChild("Economy"):WaitForChild("Core") :: Folder

-- Libraries --
const Rules = require(EconomyCore:WaitForChild("ProgressAnalyticsRules"))

-- Configs --
type Record = {
	state: Rules.State,
	clock: number,
	queued: boolean,
	progressStep: number,
}

-- Tables --
const Records = {} :: { [Player]: Record }
const ProgressAnalytics = {}

-- Local Functions --
const function Accrue(ActiveRecord: Record)
	const Now = os.clock()
	ActiveRecord.state.inGameSeconds += math.max(0, Now - ActiveRecord.clock)
	ActiveRecord.clock = Now
end

const function Deliver(TargetPlayer: Player, ActiveRecord: Record)
	for _, EventDef in Rules.Events do
		const Seconds = ActiveRecord.state.events[EventDef.key]
		if Seconds == nil or ActiveRecord.state.sent[EventDef.key] then
			continue
		end
		if TargetPlayer.Parent ~= Players then
			return
		end
		const Ok: boolean, Err: any = pcall(function()
			if EventDef.funnel then
				AnalyticsService:LogFunnelStepEvent(TargetPlayer, EventDef.funnel, nil, EventDef.step, EventDef.label)
			else
				AnalyticsService:LogOnboardingFunnelStepEvent(TargetPlayer, EventDef.step, EventDef.label)
			end
			if EventDef.key == "Joined" then
				for _, MilestoneDef in Rules.Events do
					if MilestoneDef.funnel then
						AnalyticsService:LogFunnelStepEvent(
							TargetPlayer,
							MilestoneDef.funnel,
							nil,
							1,
							"New account joined"
						)
					end
				end
			else
				AnalyticsService:LogCustomEvent(TargetPlayer, "ProgressInGameMinutes_v1", Seconds / 60, {
					[Enum.AnalyticsCustomFieldKeys.CustomField01.Name] = EventDef.key,
				})
			end
		end)
		if not Ok then
			warn(`[ProgressAnalytics] {EventDef.key} could not be submitted: {tostring(Err)}`)
			return
		end
		ActiveRecord.state.sent[EventDef.key] = true
	end

	const ReachedStep = Rules.progressStep(ActiveRecord.state.events)
	for Step = ActiveRecord.progressStep + 1, ReachedStep do
		if TargetPlayer.Parent ~= Players then
			return
		end
		const EventDef = Rules.ByKey[Rules.Progression[Step]]
		const Ok: boolean, Err: any = pcall(function()
			AnalyticsService:LogFunnelStepEvent(TargetPlayer, "FF_PlayerProgress_v1", nil, Step, EventDef.label)
		end)
		if not Ok then
			warn(`[ProgressAnalytics] Combined progression could not be submitted: {tostring(Err)}`)
			return
		end
		ActiveRecord.progressStep = Step
	end
end

-- Functions --

-- ============================================================================
-- 1. FUNNEL MILESTONE TRACKING & SESSION LIFECYCLE
-- ============================================================================

--[=[
	Accrues elapsed in-game play time and defers pending funnel step submission outside Studio.

	@param TargetPlayer Player -- Tracked player.
]=]
function ProgressAnalytics.flush(TargetPlayer: Player)
	const ActiveRecord = Records[TargetPlayer]
	if not ActiveRecord then
		return
	end
	Accrue(ActiveRecord)
	if ActiveRecord.queued or RunService:IsStudio() then
		return
	end
	ActiveRecord.queued = true
	task.defer(function()
		Deliver(TargetPlayer, ActiveRecord)
		ActiveRecord.queued = false
	end)
end

--[=[
	Records a one-time progression milestone timestamp and queues analytics delivery.

	@param TargetPlayer Player -- Tracked player.
	@param Key string -- Analytics event key from ProgressAnalyticsRules.
]=]
function ProgressAnalytics.milestone(TargetPlayer: Player, Key: string)
	const ActiveRecord = Records[TargetPlayer]
	if not ActiveRecord or not Rules.ByKey[Key] or ActiveRecord.state.events[Key] ~= nil then
		return
	end
	Accrue(ActiveRecord)
	ActiveRecord.state.events[Key] = ActiveRecord.state.inGameSeconds
	ProgressAnalytics.flush(TargetPlayer)
end

--[=[
	Begins tracking analytics for an eligible newly created player profile.

	@param TargetPlayer Player -- Player whose profile just loaded.
	@param Data any -- Loaded player profile data table.
	@param NewAccount boolean -- True when SessionLoadCount == 1.
]=]
function ProgressAnalytics.watch(TargetPlayer: Player, Data: any, NewAccount: boolean)
	const State = Data.ProgressAnalytics
	if not Rules.valid(State) then
		warn("[ProgressAnalytics] Invalid analytics state; gameplay remains available, tracking disabled")
		return
	end
	if not State.initialized then
		State.initialized = true
		State.eligible = NewAccount
	end
	if not State.eligible then
		return
	end
	Records[TargetPlayer] = {
		state = State,
		clock = os.clock(),
		queued = false,
		progressStep = 0,
	}
	ProgressAnalytics.milestone(TargetPlayer, "Joined")
	ProgressAnalytics.flush(TargetPlayer)
end

--[=[
	Records an onboarding funnel milestone corresponding to a newly reached stage.

	@param TargetPlayer Player -- Tracked player.
	@param Stage string -- Reached onboarding stage name.
]=]
function ProgressAnalytics.onboarding(TargetPlayer: Player, Stage: string)
	const Key = Rules.StageEvents[Stage]
	if Key then
		ProgressAnalytics.milestone(TargetPlayer, Key)
	end
end

--[=[
	Records the first non-tutorial coin purchase milestone when applicable.

	@param TargetPlayer Player -- Tracked player.
	@param Amount number -- Coin purchase price.
	@param IsTutorial boolean -- True during onboarding stages.
]=]
function ProgressAnalytics.purchase(TargetPlayer: Player, Amount: number, IsTutorial: boolean)
	if not IsTutorial and Amount > 1 then
		ProgressAnalytics.milestone(TargetPlayer, "NormalPurchase")
	end
end

--[=[
	Records the first Zone 2, Zone 3, or Zone 4 egg acquisition milestone.

	@param TargetPlayer Player -- Tracked player.
	@param Zone number -- Egg zone index.
]=]
function ProgressAnalytics.egg(TargetPlayer: Player, Zone: number)
	if Zone == 2 or Zone == 3 or Zone == 4 then
		ProgressAnalytics.milestone(TargetPlayer, `Zone{Zone}Egg`)
	end
end

--[=[
	Logs session duration and latest milestone upon player disconnect and stops tracking.

	@param TargetPlayer Player -- Disconnecting player.
]=]
function ProgressAnalytics.stop(TargetPlayer: Player)
	const ActiveRecord = Records[TargetPlayer]
	if not ActiveRecord then
		return
	end
	Accrue(ActiveRecord)
	if not RunService:IsStudio() then
		local LatestKey = "Joined" :: string
		local LatestAt = -1 :: number
		for EventKey: string, Seconds: number in ActiveRecord.state.events do
			if Seconds > LatestAt then
				LatestKey = EventKey
				LatestAt = Seconds
			end
		end
		const Stage = TargetPlayer:GetAttribute("OnboardingStage")
		const Ok: boolean, Err: any = pcall(function()
			AnalyticsService:LogCustomEvent(
				TargetPlayer,
				"ProgressSessionEnd_v1",
				ActiveRecord.state.inGameSeconds / 60,
				{
					[Enum.AnalyticsCustomFieldKeys.CustomField01.Name] = LatestKey,
					[Enum.AnalyticsCustomFieldKeys.CustomField02.Name] = if type(Stage) == "string"
						then Stage
						else "Unknown",
				}
			)
		end)
		if not Ok then
			warn(`[ProgressAnalytics] Session end could not be submitted: {tostring(Err)}`)
		end
	end
	Records[TargetPlayer] = nil
end

return ProgressAnalytics
