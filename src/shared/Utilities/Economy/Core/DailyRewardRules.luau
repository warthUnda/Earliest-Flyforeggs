--!strict
--!native
--!optimize 2

-- Configs --
const SECONDS_PER_DAY = 86400
const MAX_SAFE_INTEGER = 9007199254740991

export type Progress = {
	claimed: number,
	lastClaimDay: number,
}

export type Boosts = {
	luckUntil: number,
	earningsUntil: number,
}

export type Reward = {
	kind: string,
	amount: number?,
	text: string,
	icon: string,
}

-- Tables --
const Rewards: { Reward } = table.freeze({
	table.freeze({ kind = "luck", amount = 5, text = "+5 Luck", icon = "Clover" }),
	table.freeze({ kind = "coins", amount = 250000, text = "$250,000", icon = "Cash" }),
	table.freeze({ kind = "luckBoost", amount = 1800, text = "2× Luck\n30 minutes", icon = "Clover" }),
	table.freeze({ kind = "premiumEgg", amount = 1, text = "1 Rainbow Egg", icon = "EggIcon" }),
	table.freeze({ kind = "luck", amount = 25, text = "+25 Luck", icon = "Clover" }),
	table.freeze({ kind = "premiumEgg", amount = 1, text = "1 Rainbow Egg", icon = "EggIcon" }),
	table.freeze({ kind = "earningsBoost", amount = 1800, text = "2× Earnings\n30 minutes", icon = "Cash" }),
})

const DailyRewardRules = {
	Rewards = Rewards,
}

-- Local Functions --
const function IsFiniteAtLeast(Value: any, Minimum: number): boolean
	return type(Value) == "number" and Value >= Minimum and Value < math.huge
end

-- Functions --

-- ============================================================================
-- 1. DAILY REWARD SCHEDULE & BOOST ACCRUAL
-- ============================================================================

--[=[
	Validates persisted daily-reward claim counters and active boost expiry timestamps.
	@param progress any -- Candidate daily reward progress record.
	@param boosts any -- Candidate timed boost expiry record.
	@return boolean -- True when both tables satisfy numeric bounds.
]=]
function DailyRewardRules.valid(progress: any, boosts: any): boolean
	if type(progress) ~= "table" or type(boosts) ~= "table" then
		return false
	end
	return IsFiniteAtLeast(progress.claimed, 0)
		and IsFiniteAtLeast(progress.lastClaimDay, -1)
		and IsFiniteAtLeast(boosts.luckUntil, 0)
		and IsFiniteAtLeast(boosts.earningsUntil, 0)
		and progress.claimed < MAX_SAFE_INTEGER
		and progress.claimed % 1 == 0
		and progress.lastClaimDay % 1 == 0
end

--[=[
	Resolves the 1-based cyclic reward day index `(1..7)` for the next daily claim.
	@param progress Progress -- Player daily reward progress.
	@return number -- Next reward index in `Rewards`.
]=]
function DailyRewardRules.day(progress: Progress): number
	return progress.claimed % #Rewards + 1
end

--[=[
	Checks whether a new UTC calendar day has arrived since the player's last daily claim.
	@param progress Progress -- Player daily reward progress.
	@param now number -- Current UTC timestamp in seconds.
	@return boolean -- True if eligible to claim now.
]=]
function DailyRewardRules.claimable(progress: Progress, now: number): boolean
	return math.floor(now / SECONDS_PER_DAY) > progress.lastClaimDay
end

--[=[
	Computes effective earning seconds over `[now - seconds, now]` including active 2x earnings boost overlap.
	@param seconds number -- Elapsed wall-clock seconds.
	@param now number -- Current timestamp in seconds.
	@param expiresAt number -- Timestamp when 2x earnings expires.
	@return number -- Boost-adjusted effective earning seconds.
]=]
function DailyRewardRules.earningSeconds(seconds: number, now: number, expiresAt: number): number
	return seconds + math.clamp(expiresAt - now + seconds, 0, seconds)
end

return table.freeze(DailyRewardRules)
