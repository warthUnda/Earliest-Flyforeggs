--!strict
--!native
--!optimize 2

-- Configs --
const DEFAULT_DURATION = 1.08 / (1.25 * 1.25 * 1.25)
const CONTINUOUS_DURATION = 1.08 / (1.33 * 1.4 * 1.25 * 1.25)
-- Reach 240 degrees at 30% of the turn, with continuous deceleration to a stop.
const EASE_OUT_POWER = math.log(1 / 3) / math.log(0.7)
const TWO_PI = 2 * math.pi

export type Queue = {
	serial: number?,
	endTime: number,
	continuous: boolean,
}

-- Tables --
const RingRollMath = {
	Duration = DEFAULT_DURATION,
}

-- Local Functions --
const function ResolveDuration(Continuous: boolean?): number
	return if Continuous then CONTINUOUS_DURATION else DEFAULT_DURATION
end

const function RemainingTurns(Seconds: number, Continuous: boolean?): number
	const NormalizedTime = math.max(0, Seconds) / ResolveDuration(Continuous)
	if Continuous then
		-- First two turns at constant speed, then constant deceleration through the final turn.
		return if NormalizedTime > 1.5 then 1 + (NormalizedTime - 1.5) / 0.75 else (NormalizedTime / 1.5) ^ 2
	end
	return math.floor(NormalizedTime) + (NormalizedTime % 1) ^ EASE_OUT_POWER
end

const function RemainingTime(Turns: number, Continuous: boolean): number
	const NormalizedTime = if Continuous
		then (if Turns > 1 then 1.5 + (Turns - 1) * 0.75 else 1.5 * math.sqrt(Turns))
		else math.floor(Turns) + (Turns % 1) ^ (1 / EASE_OUT_POWER)
	return NormalizedTime * ResolveDuration(Continuous)
end

-- Functions --

-- ============================================================================
-- 1. BARREL-ROLL QUEUE & PHASE SAMPLING
-- ============================================================================

--[=[
	Returns nominal single-turn barrel-roll duration in seconds.
	@param continuous boolean? -- True when chaining multi-turn continuous rolls.
	@return number -- Nominal turn duration in seconds.
]=]
function RingRollMath.duration(continuous: boolean?): number
	return ResolveDuration(continuous)
end

--[=[
	Allocates an idle barrel-roll animation queue state.
	@return Queue -- Initialized roll queue.
]=]
function RingRollMath.newQueue(): Queue
	return {
		serial = nil,
		endTime = 0,
		continuous = false,
	}
end

--[=[
	Samples the current roll angle in radians `[0, 2*pi)` at timestamp `now`.
	@param endTime number -- Scheduled roll completion timestamp.
	@param now number -- Current timestamp.
	@param continuous boolean? -- Whether continuous multi-turn easing is active.
	@return (number, boolean) -- Roll angle in radians and whether the roll is active.
]=]
function RingRollMath.sample(endTime: number, now: number, continuous: boolean?): (number, boolean)
	if now >= endTime then
		return 0, false
	end
	return TWO_PI * (1 - RemainingTurns(endTime - now, continuous) % 1), true
end

--[=[
	Appends additional roll turns onto an active or idle queue while preserving current rotational phase.
	@param queue Queue -- Mutable roll queue.
	@param turns number -- Number of turns to add.
	@param now number -- Current timestamp.
	@param continuous boolean? -- Upgrade to continuous chain mode when true.
]=]
function RingRollMath.add(queue: Queue, turns: number, now: number, continuous: boolean?)
	const IsActive = queue.endTime > now
	const Remaining = RemainingTurns(queue.endTime - now, queue.continuous)
	const ChangedMode = IsActive and continuous == true and not queue.continuous
	if not IsActive and turns > 0 then
		queue.continuous = continuous == true
	elseif ChangedMode then
		queue.continuous = true
	end

	if turns > 0 or ChangedMode then
		queue.endTime = now + RemainingTime(Remaining + turns, queue.continuous)
	end
end

--[=[
	Reconciles replicated server roll serials and completion timestamps against locally predicted turns.
	@param queue Queue -- Mutable roll queue.
	@param serial number -- Replicated cumulative roll serial.
	@param serverEnd number -- Replicated server roll end timestamp.
	@param now number -- Current synchronized timestamp.
	@param continuous boolean? -- Replicated continuous mode flag.
	@param predictedTurns number? -- Locally predicted turns already queued.
]=]
function RingRollMath.observe(
	queue: Queue,
	serial: number,
	serverEnd: number,
	now: number,
	continuous: boolean?,
	predictedTurns: number?
)
	const PreviousSerial = queue.serial
	const DeltaTurns = if PreviousSerial ~= nil
		then math.max(0, serial - PreviousSerial)
		else math.min(serial, math.ceil(RemainingTurns(serverEnd - now, continuous) - 1e-6))
	queue.serial = math.max(PreviousSerial or 0, serial)
	if PreviousSerial == nil or serial >= PreviousSerial then
		RingRollMath.add(queue, math.max(0, DeltaTurns - (predictedTurns or 0)), now, continuous)
	end
end

return table.freeze(RingRollMath)
