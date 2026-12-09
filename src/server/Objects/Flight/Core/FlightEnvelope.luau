--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const UtilitiesFolder = SharedFolder:WaitForChild("Utilities") :: Folder

-- Libraries --
const GlideMath = require(UtilitiesFolder.Flight.Core.GlideMath)

-- Configs --
const TUNING = GlideMath.Tuning
const PITCH_ACCELERATION = TUNING.PitchAcceleration
const MIN_SINK = TUNING.MinSink
const MAX_SINK = TUNING.MaxSink
const STALL_SPEED = TUNING.StallSpeed
const BOOSTER_RAMP_SECONDS = TUNING.BoosterRampSeconds
const MAX_FRAME = TUNING.MaxFrame

export type State = {
	ceiling: number,
	speedUpper: number,
	springUpper: number?,
	at: number,
	acceleration: number,
	minSink: number,
	maxSink: number,
	gravity: number,
}

-- Tables --
const FlightEnvelope = {}

-- Functions --
-- ============================================================================
-- 1. SERVER ENERGY-CEILING & AIRSPEED ENVELOPE BOUNDS
-- ============================================================================

--[=[
	Initializes an authoritative mechanical energy and airspeed envelope at glide takeoff.
	@param InitialHeight number -- Launch world-Y altitude.
	@param LaunchSpeed number -- Initial airspeed magnitude.
	@param GliderStats GlideMath.Stats -- Equipped glider aerodynamic multipliers.
	@param WorldGravity number -- Workspace gravity acceleration.
	@param Now number -- Monotonic timestamp (`os.clock()`).
	@return State -- Mutable flight envelope state.
]=]
function FlightEnvelope.new(
	InitialHeight: number,
	LaunchSpeed: number,
	GliderStats: GlideMath.Stats,
	WorldGravity: number,
	Now: number
): State
	const Acceleration = PITCH_ACCELERATION * GliderStats.Gravity
	const MinSinkRate = MIN_SINK * GliderStats.Gravity * GliderStats.SinkMultiplier
	const ClampedSpeed = math.max(STALL_SPEED, LaunchSpeed)
	return {
		ceiling = InitialHeight + ClampedSpeed * ClampedSpeed / (2 * Acceleration) + MinSinkRate * 3,
		speedUpper = ClampedSpeed,
		springUpper = nil,
		at = Now,
		acceleration = Acceleration,
		minSink = MinSinkRate,
		maxSink = MAX_SINK * GliderStats.Gravity * GliderStats.SinkMultiplier,
		gravity = WorldGravity * GliderStats.Gravity,
	}
end

--[=[
	Advances the envelope forward to `Now`, decaying ceiling by minimum sink and integrating active spring impulse.
	@param EnvelopeState State -- Active flight envelope state.
	@param Now number -- Current monotonic timestamp.
]=]
function FlightEnvelope.advance(EnvelopeState: State, Now: number)
	const DeltaTime = math.max(0, Now - EnvelopeState.at)
	EnvelopeState.at += DeltaTime
	EnvelopeState.speedUpper += EnvelopeState.acceleration * DeltaTime
	EnvelopeState.ceiling -= EnvelopeState.minSink * DeltaTime
	if EnvelopeState.springUpper then
		EnvelopeState.ceiling += math.max(
			0,
			EnvelopeState.springUpper + EnvelopeState.speedUpper + EnvelopeState.maxSink
		) * DeltaTime
		EnvelopeState.springUpper -= EnvelopeState.gravity * DeltaTime
	end
end

--[=[
	Credits an authoritative ring or propulsion speed impulse into the energy ceiling.
	@param EnvelopeState State -- Active flight envelope state.
	@param AddedSpeed number -- Speed delta granted in studs/sec.
	@param GraceSeconds number -- Network latency grace window in seconds.
]=]
function FlightEnvelope.speedBoost(EnvelopeState: State, AddedSpeed: number, GraceSeconds: number)
	const UpperWithGrace = EnvelopeState.speedUpper + EnvelopeState.acceleration * GraceSeconds
	EnvelopeState.ceiling += AddedSpeed * (2 * UpperWithGrace + AddedSpeed) / (2 * EnvelopeState.acceleration)
	EnvelopeState.speedUpper += AddedSpeed
end

--[=[
	Credits burned booster fuel duration toward the altitude ceiling.
	@param EnvelopeState State -- Active flight envelope state.
	@param BoostSpeed number -- Equipped booster speed bonus.
	@param BurnSeconds number -- Verified fuel burn duration in seconds.
]=]
function FlightEnvelope.fuel(EnvelopeState: State, BoostSpeed: number, BurnSeconds: number)
	EnvelopeState.ceiling += (BoostSpeed + EnvelopeState.minSink) * BurnSeconds
end

--[=[
	Credits smoothstepped booster spool-up speed into the envelope and returns the new credited high-water mark.
	@param EnvelopeState State -- Active flight envelope state.
	@param BoostSpeed number -- Equipped booster peak speed bonus.
	@param TotalBurned number -- Cumulative fuel burned in current burst.
	@param PreviouslyCredited number -- Speed bonus already credited during this burst.
	@return number -- Updated credited speed high-water mark.
]=]
function FlightEnvelope.boosterSpool(
	EnvelopeState: State,
	BoostSpeed: number,
	TotalBurned: number,
	PreviouslyCredited: number
): number
	const Progress = math.clamp(TotalBurned / BOOSTER_RAMP_SECONDS, 0, 1)
	const TargetBonus = BoostSpeed * Progress * Progress * (3 - 2 * Progress)
	FlightEnvelope.speedBoost(EnvelopeState, math.max(0, TargetBonus - PreviouslyCredited), 1)
	return math.max(PreviouslyCredited, TargetBonus)
end

--[=[
	Credits an authoritative upward spring bounce velocity into the envelope.
	@param EnvelopeState State -- Active flight envelope state.
	@param UpwardSpeed number -- Spring upward launch speed in studs/sec.
]=]
function FlightEnvelope.spring(EnvelopeState: State, UpwardSpeed: number)
	EnvelopeState.springUpper = math.max(
		EnvelopeState.springUpper or 0,
		UpwardSpeed + EnvelopeState.gravity * (MAX_FRAME + 1)
	)
end

--[=[
	Computes the maximum permissible instantaneous speed at a given world altitude.
	@param EnvelopeState State -- Active flight envelope state.
	@param CurrentHeight number -- Reported glider altitude.
	@return number -- Maximum legal speed bound in studs/sec.
]=]
function FlightEnvelope.speedBound(EnvelopeState: State, CurrentHeight: number): number
	const EnergySpeed = math.sqrt(
		math.max(STALL_SPEED * STALL_SPEED, 2 * EnvelopeState.acceleration * (EnvelopeState.ceiling - CurrentHeight))
	)
	return EnergySpeed + EnvelopeState.maxSink + math.max(0, EnvelopeState.springUpper or 0)
end

return table.freeze(FlightEnvelope)
