--!strict
--!native
--!optimize 2

-- Configs --
const SECONDS_PER_MINUTE = 60
const SECONDS_PER_HOUR = 3600

-- Tables --
const UiMath = {}

-- Functions --

-- ============================================================================
-- 1. PROGRESS FRACTIONS & COUNTDOWN TIMERS
-- ============================================================================

--[=[
	Computes clamped `[0, 1]` course distance completion fraction, rejecting nil/NaN/infinite inputs.
	@param distance number? -- Observed travel distance.
	@param target number? -- Positive finite target course distance.
	@return number? -- Clamped progress fraction, or nil if inputs are invalid.
]=]
function UiMath.distanceFraction(distance: number?, target: number?): number?
	if
		distance == nil
		or target == nil
		or distance ~= distance
		or target ~= target
		or math.abs(distance) == math.huge
		or target == math.huge
		or target <= 0
	then
		return nil
	end
	return math.clamp(distance / target, 0, 1)
end

--[=[
	Computes non-negative whole remaining seconds until `expiresAt`.
	@param expiresAt number? -- Target expiration timestamp.
	@param now number -- Current timestamp.
	@return number -- Ceiled remaining seconds (`0` when expired or non-finite).
]=]
function UiMath.remaining(expiresAt: number?, now: number): number
	if expiresAt == nil or expiresAt ~= expiresAt or math.abs(expiresAt) == math.huge then
		return 0
	end
	return math.max(0, math.ceil(expiresAt - now))
end

--[=[
	Formats an incubating egg's remaining duration as `"Ready to Hatch!"`, `"M:SS"`, or `"H:MM:SS"`.
	@param readyAt number -- Egg maturation timestamp.
	@param now number -- Current timestamp.
	@return string -- Formatted countdown label.
]=]
function UiMath.eggCountdown(readyAt: number, now: number): string
	const RemainingSeconds = UiMath.remaining(readyAt, now)
	if RemainingSeconds == 0 then
		return "Ready to Hatch!"
	end
	if RemainingSeconds >= SECONDS_PER_HOUR then
		const Hours = math.floor(RemainingSeconds / SECONDS_PER_HOUR)
		const Minutes = math.floor(RemainingSeconds / SECONDS_PER_MINUTE) % SECONDS_PER_MINUTE
		const Seconds = RemainingSeconds % SECONDS_PER_MINUTE
		return string.format("%d:%02d:%02d", Hours, Minutes, Seconds)
	end
	return string.format("%d:%02d", math.floor(RemainingSeconds / SECONDS_PER_MINUTE), RemainingSeconds % SECONDS_PER_MINUTE)
end

--[=[
	Computes remaining whole boost minutes and delay seconds until the displayed minute count decrements.
	@param expiresAt number? -- Boost expiration timestamp.
	@param now number -- Current timestamp.
	@return (number, number?) -- Ceiled remaining minutes and seconds until next minute boundary.
]=]
function UiMath.boostMinutes(expiresAt: number?, now: number): (number, number?)
	const Minutes = math.ceil(UiMath.remaining(expiresAt, now) / SECONDS_PER_MINUTE)
	if Minutes == 0 then
		return 0, nil
	end
	return Minutes, (expiresAt :: number) - now - (Minutes - 1) * SECONDS_PER_MINUTE
end

return table.freeze(UiMath)
