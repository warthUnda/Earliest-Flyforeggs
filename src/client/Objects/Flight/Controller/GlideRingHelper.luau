--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Libraries --
const RingChainRules = require(ReplicatedStorage.Shared.Utilities.Flight.Core.RingChainRules)
const RingCrossingMath = require(ReplicatedStorage.Shared.Utilities.Flight.Core.RingCrossingMath)
const RingRollMath = require(ReplicatedStorage.Shared.Utilities.Flight.Core.RingRollMath)
const RingVesselContact = require(ReplicatedStorage.Shared.Utilities.Flight.Core.RingVesselContact)
const RewardHandoff = require(ReplicatedStorage.Shared.Utilities.UI.Controller.RewardHandoff)
const GlideRingWatcherHelper = require(script.Parent.GlideRingWatcherHelper)
const GlideTypesHelper = require(script.Parent.GlideTypesHelper)
const SpeedLines = require(script.Parent.SpeedLines)

-- Configs --
const RING_PREDICTION_TIMEOUT = GlideTypesHelper.RING_PREDICTION_TIMEOUT
const RING_SCAN_DISTANCE_SQUARED = GlideTypesHelper.RING_SCAN_DISTANCE_SQUARED
const BOOST_QUANTUM = RingCrossingMath.BOOST_QUANTUM
const BOOST_SPEED = RingCrossingMath.BOOST_SPEED
const CHAIN_BOOST_MULTIPLIER = RingChainRules.BoostMultiplier
const CHAIN_LENGTH = RingChainRules.Length

-- Tables --
const RingVisuals = GlideRingWatcherHelper.RingVisuals
const GlideRingHelper = {
	MountWatcher = GlideRingWatcherHelper.MountWatcher,
}

-- Functions --
-- ============================================================================
-- 1. RING BOOST VALIDATION, RECONCILIATION & PREDICTION
-- ============================================================================

--[=[
	Validates a replicated cumulative ring boost total against BOOST_QUANTUM.
	@param Value any -- Untrusted attribute or RemoteEvent value.
	@return number? -- Validated ring boost speed total or nil.
]=]
function GlideRingHelper.ValidRingBoostTotal(Value: any): number?
	if
		type(Value) == "number"
		and Value >= 0
		and Value < math.huge
		and Value == Value
		and Value % BOOST_QUANTUM == 0
	then
		return Value
	end
	return nil
end

--[=[
	Applies an authoritative cumulative ring boost snapshot onto the active flight state.
	@param Current GlideTypesHelper.Flight -- Active client flight state.
	@param Total number -- Confirmed cumulative ring boost speed.
]=]
function GlideRingHelper.ApplyRingBoostTotal(Current: GlideTypesHelper.Flight, Total: number)
	const Delta = Total - Current.confirmedRingBoostTotal
	if Delta > 0 then
		Current.speed += Delta
		Current.confirmedRingBoostTotal = Total
	end
end

--[=[
	Reconciles a server RingBoostReceipt event against client predictions, luck handoffs, and roll queues.
	@param Current GlideTypesHelper.Flight -- Active client flight state.
	@param RingIdValue any -- Replicated ring identifier.
	@param TotalValue any -- Replicated cumulative ring boost total.
	@param LuckGain any -- Optional luck bonus grant (e.g. 10).
	@param RollSerial any -- Authoritative barrel-roll queue serial.
	@param RollEnd any -- Authoritative barrel-roll end timestamp.
	@param Continuous any -- Whether the roll chain is continuous.
	@param RingRewardCleanup any -- Janitor scope for reward handoff UI effects.
	@param ActiveSpeedLines SpeedLines.Controller -- Mounted speed-lines overlay controller.
]=]
function GlideRingHelper.ConfirmRingBoost(
	Current: GlideTypesHelper.Flight,
	RingIdValue: any,
	TotalValue: any,
	LuckGain: any,
	RollSerial: any,
	RollEnd: any,
	Continuous: any,
	RingRewardCleanup: any,
	ActiveSpeedLines: SpeedLines.Controller
)
	if type(RingIdValue) ~= "string" or RingIdValue == "" then
		return
	end
	const Total = GlideRingHelper.ValidRingBoostTotal(TotalValue)
	if not Total then
		return
	end

	const RingId = RingIdValue
	local Crossing = Current.ringCrossings[RingId]
	if not Crossing then
		Crossing = RingCrossingMath.newState()
		Current.ringCrossings[RingId] = Crossing
	end

	const Delta = Total - Current.confirmedRingBoostTotal
	if LuckGain == 10 and not Crossing.passed then
		RewardHandoff.play("luck", 10, RingRewardCleanup, function()
			RewardHandoff.release("luck", 10)
		end, nil, 2)
	end
	if Delta > 0 and not Crossing.passed then
		ActiveSpeedLines.burst()
	end
	Crossing.passed = true

	const Prediction = Current.pendingRingBoosts[RingId]
	if
		type(RollSerial) == "number"
		and RollSerial >= 0
		and RollSerial % 1 == 0
		and RollSerial < math.huge
		and type(RollEnd) == "number"
		and RollEnd == RollEnd
		and RollEnd < math.huge
	then
		RingRollMath.observe(
			Current.ringRollQueue,
			RollSerial,
			RollEnd,
			Workspace:GetServerTimeNow(),
			Continuous == true,
			if Prediction then Prediction.rolls else 0
		)
	end

	if Prediction then
		if Delta > 0 then
			Current.speed += Delta - Prediction.speed
			Current.confirmedRingBoostTotal = Total
		else
			Current.speed -= Prediction.speed
		end
		Current.pendingRingBoosts[RingId] = nil
	elseif Delta > 0 then
		Current.speed += Delta
		Current.confirmedRingBoostTotal = Total
	end
end

--[=[
	Advances client-side ring crossing contact tests and applies immediate predicted speed boosts and rolls.
	@param Current GlideTypesHelper.Flight -- Active client flight state.
	@param Root BasePart -- Pilot HumanoidRootPart.
	@param ActiveSpeedLines SpeedLines.Controller -- Mounted speed-lines overlay controller.
]=]
function GlideRingHelper.UpdatePredictions(
	Current: GlideTypesHelper.Flight,
	Root: BasePart,
	ActiveSpeedLines: SpeedLines.Controller
)
	const Now = os.clock()
	for _, Prediction: GlideTypesHelper.PendingRingBoost in Current.pendingRingBoosts do
		if Now >= Prediction.expiresAt then
			Current.speed -= Prediction.speed
			Prediction.speed = 0
			Prediction.expiresAt = math.huge
		end
	end

	const SeenRingIds = Current.seenRingIds
	table.clear(SeenRingIds)

	for RingModel: Instance, Entry: GlideTypesHelper.RingVisual in RingVisuals do
		const RingRoot = Entry.root
		const YellowBase = Entry.base
		const RingId = Entry.id
		if not RingRoot or not RingRoot:IsDescendantOf(RingModel) or not RingId then
			continue
		end

		const ExistingCrossing = Current.ringCrossings[RingId]
		if ExistingCrossing and ExistingCrossing.passed then
			SeenRingIds[RingId] = true
			continue
		end
		const RingOffset = RingRoot.Position - Root.Position
		if RingOffset:Dot(RingOffset) > RING_SCAN_DISTANCE_SQUARED then
			continue
		end

		const IsChain = RingRoot:GetAttribute("RingChainId") ~= nil
		if IsChain and RingRoot:GetAttribute("RingChainIndex") ~= 1 then
			continue
		end
		if not YellowBase or not YellowBase:IsDescendantOf(RingModel) then
			continue
		end

		local CrossingState = ExistingCrossing
		if not CrossingState then
			CrossingState = RingCrossingMath.newState()
			Current.ringCrossings[RingId] = CrossingState
		end
		SeenRingIds[RingId] = true

		if RingVesselContact.advance(CrossingState, Current.ringBody, YellowBase.CFrame, YellowBase.Size, IsChain) then
			const GainSpeed = BOOST_SPEED * (if IsChain then CHAIN_BOOST_MULTIPLIER else 1)
			const Rolls = if IsChain then CHAIN_LENGTH else 1
			Current.pendingRingBoosts[RingId] = {
				expiresAt = Now + RING_PREDICTION_TIMEOUT,
				speed = GainSpeed,
				rolls = Rolls,
			}
			Current.speed += GainSpeed
			RingRollMath.add(Current.ringRollQueue, Rolls, Workspace:GetServerTimeNow(), IsChain)
			ActiveSpeedLines.burst()
		end
	end

	for RingId: string, Crossing: RingCrossingMath.State in Current.ringCrossings do
		if not SeenRingIds[RingId] and not Crossing.passed then
			RingCrossingMath.reset(Crossing)
		end
	end
end

return GlideRingHelper
