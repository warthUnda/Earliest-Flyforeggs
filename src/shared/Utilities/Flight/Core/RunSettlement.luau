--!strict
--!native
--!optimize 2

-- Configs --
const SPEED_MIN = 25
const SPEED_MAX = 2000
const ALTITUDE_MAX = 2000
const CASH_PAYOUT_FRACTION = 0.0725
const CASH_DURATION_WEIGHT = 4
const CASH_DISTANCE_WEIGHT = 4000
const STAT_KEYS = table.freeze({ "Speed", "Altitude", "Duration", "Distance" })

export type Stats = {
	Speed: number,
	Altitude: number,
	Duration: number,
	Distance: number,
}

export type Flags = {
	Speed: boolean,
	Altitude: boolean,
	Duration: boolean,
	Distance: boolean,
}

export type Result = {
	runId: number,
	stats: Stats,
	bests: Stats,
	newBests: Flags,
	incomeRate: number,
	multipliers: Stats,
	amounts: Stats,
	total: number,
	luckGain: number,
	luckDurationMultiplier: number,
	luckBefore: number,
	luckTotal: number,
}

-- Tables --
const Tuning = table.freeze({
	SpeedMin = SPEED_MIN,
	SpeedMax = SPEED_MAX,
	AltitudeMax = ALTITUDE_MAX,
	CashPayoutFraction = CASH_PAYOUT_FRACTION,
	CashDurationWeight = CASH_DURATION_WEIGHT,
	CashDistanceWeight = CASH_DISTANCE_WEIGHT,
})

const ZeroStats: Stats = table.freeze({
	Speed = 0,
	Altitude = 0,
	Duration = 0,
	Distance = 0,
})

const RunSettlement = {
	Tuning = Tuning,
	Zero = ZeroStats,
}

-- Functions --

-- ============================================================================
-- 1. FLIGHT RUN VALIDATION & PAYOUT SETTLEMENT
-- ============================================================================

--[=[
	Validates that a candidate table holds finite non-negative numbers for all four flight run metrics.
	@param value any -- Candidate stats payload.
	@return boolean -- True when all four stat fields are valid finite numbers >= 0.
]=]
function RunSettlement.validStats(value: any): boolean
	if type(value) ~= "table" then
		return false
	end
	const Record = value :: { [string]: any }
	for _, Key: string in ipairs(STAT_KEYS) do
		const Metric = Record[Key]
		if type(Metric) ~= "number" or not (Metric >= 0 and Metric < math.huge) then
			return false
		end
	end
	return true
end

--[=[
	Calculates settled coin payouts, luck gains, multipliers, and updated personal bests for a completed flight run.
	@param runId number -- Positive integer run identifier.
	@param stats Stats -- Observed run performance stats.
	@param bests Stats -- Previous personal best stats.
	@param income number -- Current passive coin income rate per second.
	@param targetDistance number -- Course length reference distance.
	@param currentLuck number? -- Player luck before settlement (defaults to 1).
	@param luckGainMultiplier number? -- Optional luck pass multiplier (1 or 2).
	@return Result? -- Settled payout summary, or nil if inputs fail validation.
]=]
function RunSettlement.calculate(
	runId: number,
	stats: Stats,
	bests: Stats,
	income: number,
	targetDistance: number,
	currentLuck: number?,
	luckGainMultiplier: number?
): Result?
	const LuckBefore = if currentLuck == nil then 1 else currentLuck
	const LuckRate = luckGainMultiplier or 1
	if
		not RunSettlement.validStats(stats)
		or not RunSettlement.validStats(bests)
		or not (income >= 0 and income < math.huge)
		or not (targetDistance > 0 and targetDistance < math.huge)
		or not (runId > 0 and runId < math.huge and runId % 1 == 0)
		or not (LuckBefore >= 1 and LuckBefore < math.huge)
		or (LuckRate ~= 1 and LuckRate ~= 2)
	then
		return nil
	end

	const Multipliers: Stats = {
		Speed = 1 + 2.5 * math.clamp((stats.Speed - SPEED_MIN) / (SPEED_MAX - SPEED_MIN), 0, 1),
		Altitude = 1 + 2.5 * math.clamp(stats.Altitude / ALTITUDE_MAX, 0, 1),
		Duration = 1,
		Distance = 1 + 5 * math.clamp(stats.Distance / targetDistance, 0, 1),
	}
	const IncomeRate = if income == 0 then 1 else income
	const BaseAmount = IncomeRate * stats.Duration * 3
	const Amounts: Stats = {
		Speed = BaseAmount * Multipliers.Speed,
		Altitude = BaseAmount * Multipliers.Altitude,
		Duration = BaseAmount,
		Distance = BaseAmount * Multipliers.Distance,
	}

	local TotalCash = BaseAmount * Multipliers.Speed * Multipliers.Altitude * Multipliers.Distance
	const LuckDurationMultiplier = 1 + stats.Duration / 5
	const LuckGain = 0.25
		* LuckDurationMultiplier
		* Multipliers.Speed
		* Multipliers.Altitude
		* Multipliers.Distance
		* LuckRate
	const LuckTotal = LuckBefore + LuckGain

	if
		not RunSettlement.validStats(Amounts)
		or not (TotalCash >= 0 and TotalCash < math.huge)
		or not (LuckGain >= 0.25 and LuckGain < math.huge)
		or not (LuckTotal > LuckBefore and LuckTotal < math.huge)
	then
		return nil
	end

	-- Bound compounding cash by linear flight time and course distance progress.
	const NormalizedProgress = math.clamp(stats.Distance / targetDistance, 0, 1)
	const CashLimit = IncomeRate * 3 * (stats.Duration * CASH_DURATION_WEIGHT + NormalizedProgress * CASH_DISTANCE_WEIGHT)
	TotalCash = math.min(TotalCash, CashLimit)

	const AmountsMap = Amounts :: { [string]: number }
	for Key: string, RawValue: number in pairs(AmountsMap) do
		AmountsMap[Key] = math.round(math.round(math.min(RawValue, TotalCash)) * CASH_PAYOUT_FRACTION)
	end
	TotalCash = math.round(math.round(TotalCash) * CASH_PAYOUT_FRACTION)

	const NextBests = table.clone(ZeroStats) :: Stats
	const NewBests = {} :: Flags
	const RawStats = stats :: { [string]: number }
	const RawPrevBests = bests :: { [string]: number }
	const RawNextBests = NextBests :: { [string]: number }
	const RawFlags = NewBests :: { [string]: boolean }

	for _, Key: string in ipairs(STAT_KEYS) do
		const CurrentVal = RawStats[Key]
		const PreviousBest = RawPrevBests[Key]
		RawNextBests[Key] = math.max(CurrentVal, PreviousBest)
		RawFlags[Key] = CurrentVal > PreviousBest
	end

	return {
		runId = runId,
		stats = table.clone(stats),
		bests = NextBests,
		newBests = NewBests,
		incomeRate = IncomeRate,
		multipliers = Multipliers,
		amounts = Amounts,
		total = TotalCash,
		luckGain = LuckGain,
		luckDurationMultiplier = LuckDurationMultiplier,
		luckBefore = LuckBefore,
		luckTotal = LuckTotal,
	}
end

return table.freeze(RunSettlement)
