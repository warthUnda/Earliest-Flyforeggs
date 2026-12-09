--!strict
--!native
--!optimize 2

-- Configs --
const BASE_FORWARD = 191.393615723
const BASE_UP = 229.335052490

type ReleaseSample = {
	height: number,
	forward: number,
	up: number,
}

type VectorSample = {
	forward: number,
	up: number,
}

-- Tables --
const HeightSamples = {
	{ height = 50.544, forward = 0.000000000, up = 0.000000000 },
	{ height = 62.772, forward = 5.237045288, up = 20.249389648 },
	{ height = 72.376, forward = -2.551193237, up = 71.201873779 },
	{ height = 83.727, forward = -13.863021851, up = 101.556915283 },
	{ height = 105.077, forward = 91.727859497, up = 96.235168457 },
	{ height = 131.649, forward = 107.542465210, up = 150.712280273 },
	{ height = 169.244, forward = 136.958755493, up = 219.493652344 },
	{ height = 185.504, forward = 139.855667114, up = 246.615844727 },
	{ height = 217.011, forward = 148.017349243, up = 283.352722168 },
	{ height = 233.142, forward = 149.481765747, up = 304.354064941 },
	{ height = 270.838, forward = 173.136367798, up = 366.956542969 },
	{ height = 290.374, forward = 180.832229614, up = 386.910217285 },
	{ height = 326.443, forward = 204.525955200, up = 429.201782227 },
	{ height = 346.420, forward = 212.089614868, up = 456.538452148 },
	{ height = 353.442, forward = 204.063430786, up = 460.307861328 },
	{ height = 372.715, forward = 205.609817505, up = 487.143188477 },
	{ height = 391.989, forward = 212.191543579, up = 505.350708008 },
} :: { ReleaseSample }

const STAGE3_UP_CORRECTION = 1.2 * ((HeightSamples[4].up + HeightSamples[6].up) * 0.5 - HeightSamples[5].up)

const LengthSamples = {
	{ forward = 0.000000000, up = 0.000000000 },
	{ forward = 1.618728638, up = 31.304229736 },
	{ forward = 35.398590088, up = 35.849212646 },
	{ forward = 20.803558350, up = 53.152374268 },
	{ forward = 51.054199219, up = 58.510803223 },
	{ forward = 84.427429199, up = 61.810974121 },
	{ forward = 110.405639648, up = 70.141784668 },
	{ forward = 140.995361328, up = 74.697753906 },
	{ forward = 172.280700684, up = 83.414123535 },
	{ forward = 201.418945312, up = 94.354064941 },
	{ forward = 233.725097656, up = 100.328308105 },
	{ forward = 262.154357910, up = 112.063293457 },
} :: { VectorSample }

const TurboSamples = {
	{ forward = 0.000000000, up = 0.000000000 },
	{ forward = 68.502517700, up = 67.778656006 },
	{ forward = 146.103256226, up = 175.259185791 },
	{ forward = 247.663497925, up = 303.740203857 },
	{ forward = 238.226730347, up = 311.428192139 },
	{ forward = 243.406661987, up = 311.599700928 },
} :: { VectorSample }

-- Functions --
-- ============================================================================
-- 1. CALIBRATED RAMP RELEASE MOMENTUM FRACTIONS
-- ============================================================================

--[=[
	Computes the calibrated forward and upward momentum bonus fractions at ramp lip release.
	@param RampHeight number -- Measured extents height of the ramp in studs.
	@param LengthRung number -- Zero-based lip length rung (`0..11`).
	@param TurboCount number -- Earned dash upgrade count (`0..6`).
	@return (number, number) -- Forward bonus fraction and upward bonus fraction.
]=]
const function ComputeReleaseFractions(RampHeight: number, LengthRung: number, TurboCount: number): (number, number)
	local MatchedStage = HeightSamples[1]
	for _, Candidate: ReleaseSample in ipairs(HeightSamples) do
		if math.abs(Candidate.height - RampHeight) < math.abs(MatchedStage.height - RampHeight) then
			MatchedStage = Candidate
		end
	end

	const LipSample = LengthSamples[LengthRung + 1]
	const ReferenceDash = TurboSamples[math.min(TurboCount + 1, #TurboSamples)]
	const EarnedDash = TurboSamples[math.min(TurboCount, 3) + 1]
	const CombinedForward = MatchedStage.forward + LipSample.forward
	const CombinedUp = MatchedStage.up + LipSample.up
	const Stage3Lift = if MatchedStage.height == 105.077
		then STAGE3_UP_CORRECTION / (BASE_UP + CombinedUp + ReferenceDash.up)
		else 0

	const ForwardFraction = math.max(0, 0.20 * CombinedForward + 0.25 * EarnedDash.forward)
		/ (BASE_FORWARD + CombinedForward + ReferenceDash.forward)
	const UpFraction = math.max(0, 0.20 * CombinedUp + 0.25 * EarnedDash.up)
		/ (BASE_UP + CombinedUp + ReferenceDash.up)
		+ Stage3Lift
	return ForwardFraction, UpFraction
end

return ComputeReleaseFractions
