--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder

-- Libraries --
const SystemsConfigs = require(SharedFolder:WaitForChild("SystemsConfigs"))

-- Configs --
const TUNING = SystemsConfigs.GlideTuning
const STALL_SPEED = TUNING.StallSpeed
const BOOSTER_RAMP_SECONDS = TUNING.BoosterRampSeconds
const PITCH_ACCELERATION = TUNING.PitchAcceleration
const DRAG = TUNING.Drag
const DIVE_DRAG_RELIEF = TUNING.DiveDragRelief
const MAX_SINK = TUNING.MaxSink
const MIN_SINK = TUNING.MinSink
const BASE_FOV = TUNING.BaseFov
const FOV_GAIN = TUNING.FovGain
const FOV_SPEED_SCALE = TUNING.FovSpeedScale
const MAX_STEP = TUNING.MaxStep
const MAX_FRAME = TUNING.MaxFrame
const MAX_PITCH = TUNING.MaxPitch
const MAX_BANK = TUNING.MaxBank
const ROLL_GAIN = TUNING.RollGain
const HEADING_GAIN = TUNING.HeadingGain
const MIN_TURN_AUTHORITY = TUNING.MinTurnAuthority
const SPRING_BONUS_START_SPEED = TUNING.SpringBonusStartSpeed
const SPRING_BONUS_FULL_SPEED = TUNING.SpringBonusFullSpeed
const SPRING_MAX_HEIGHT_BONUS = TUNING.SpringMaxHeightBonus

export type Stats = {
	Gravity: number,
	SinkMultiplier: number,
	SpeedBleed: number,
	PitchRate: number,
	RollAcceleration: number,
	MaxRollRate: number,
	YawAcceleration: number,
	MaxTurnRate: number,
	SustainableTurnRate: number,
	CornerSpeed: number,
	TurnDrag: number,
	Stability: number,
}

export type Attitude = {
	pitch: number,
	heading: number,
	targetHeading: number,
	bank: number,
	rollRate: number,
	yawRate: number,
}

-- Tables --
const GlideMath = {
	Tuning = TUNING,
}

-- Local Functions --
const function ApproachValue(Value: number, Target: number, MaxDelta: number): number
	return Value + math.clamp(Target - Value, -MaxDelta, MaxDelta)
end

const function WrapAngleDifference(TargetAngle: number, CurrentAngle: number): number
	const Delta = TargetAngle - CurrentAngle
	return math.atan2(math.sin(Delta), math.cos(Delta))
end

-- Functions --

-- ============================================================================
-- 1. ATTITUDE & TURN AUTHORITY
-- ============================================================================

--[=[
	Computes the current yaw turn rate cap at a given airspeed.
	@param speed number -- Current forward airspeed.
	@param stats Stats -- Resolved glider handling stats.
	@return number -- Maximum yaw rate in radians per second.
]=]
function GlideMath.turnLimit(speed: number, stats: Stats): number
	const SpeedRatio = math.max(speed, STALL_SPEED) / stats.CornerSpeed
	const Authority = math.clamp(math.min(SpeedRatio, 1 / SpeedRatio), MIN_TURN_AUTHORITY, 1)
	return stats.MaxTurnRate * Authority
end

--[=[
	Advances glider pitch, bank, roll rate, yaw rate, and heading over fixed substeps.
	@param state Attitude -- Mutable attitude state updated in-place.
	@param stick Vector2 -- Normalized steering input stick (-1..1).
	@param cameraPitch number -- Camera baseline pitch angle in radians.
	@param cameraTurn number -- Incremental camera heading turn in radians.
	@param speed number -- Current forward airspeed.
	@param dt number -- Frame delta time in seconds.
	@param stats Stats -- Resolved glider handling stats.
]=]
function GlideMath.attitude(
	state: Attitude,
	stick: Vector2,
	cameraPitch: number,
	cameraTurn: number,
	speed: number,
	dt: number,
	stats: Stats
)
	const Elapsed = if dt == dt then math.clamp(dt, 0, MAX_FRAME) else 0
	const Steps = math.max(1, math.ceil(Elapsed / MAX_STEP))
	const Step = Elapsed / Steps
	const TargetPitch = math.clamp(cameraPitch - math.clamp(stick.Y, -1, 1) * MAX_PITCH, -MAX_PITCH, MAX_PITCH)
	const TargetBank = -math.clamp(stick.X, -1, 1) * MAX_BANK
	const MaxYaw = GlideMath.turnLimit(speed, stats)
	const PitchRate = stats.PitchRate * (if math.abs(stick.Y) < 0.01 then math.min(stats.Stability, 1) else 1)
	const RollRecovery = if math.abs(stick.X) < 0.01 then stats.Stability else 1
	const HeadingFactor = HEADING_GAIN * RollRecovery

	state.targetHeading += cameraTurn
	for _ = 1, Steps do
		state.pitch = ApproachValue(state.pitch, TargetPitch, PitchRate * Step)
		const BankError = TargetBank - state.bank
		const WantedRollRate = math.clamp(BankError * ROLL_GAIN * RollRecovery, -stats.MaxRollRate, stats.MaxRollRate)
		state.rollRate = ApproachValue(state.rollRate, WantedRollRate, stats.RollAcceleration * RollRecovery * Step)
		const RollStep = state.rollRate * Step
		if BankError ~= 0 and math.sign(RollStep) == math.sign(BankError) and math.abs(RollStep) >= math.abs(BankError) then
			state.bank = TargetBank
			state.rollRate = 0
		else
			state.bank = math.clamp(state.bank + RollStep, -MAX_BANK, MAX_BANK)
		end

		state.targetHeading += (state.bank / MAX_BANK) * MaxYaw * Step
		const HeadingError = WrapAngleDifference(state.targetHeading, state.heading)
		const WantedYawRate = math.clamp(HeadingError * HeadingFactor, -MaxYaw, MaxYaw)
		state.yawRate = math.clamp(ApproachValue(state.yawRate, WantedYawRate, stats.YawAcceleration * Step), -MaxYaw, MaxYaw)
		state.heading += state.yawRate * Step
	end

	state.targetHeading = state.heading + WrapAngleDifference(state.targetHeading, state.heading)
end

-- ============================================================================
-- 2. AIRSPEED, BOOSTERS & SINK INTEGRATION
-- ============================================================================

--[=[
	Computes minimum stall speed and baseline cruise reference speed from launch release speed.
	@param launchSpeed number -- Initial release speed from the ramp.
	@return (number, number) -- Minimum speed and cruise reference speed.
]=]
function GlideMath.limits(launchSpeed: number): (number, number)
	assert(launchSpeed >= 0 and launchSpeed < math.huge, "Expected finite release speed")
	return math.max(STALL_SPEED, launchSpeed), math.max(STALL_SPEED + 1, launchSpeed)
end

--[=[
	Integrates unboosted forward airspeed across pitch gravity acceleration, parasitic drag, and turn drag.
	@param speed number -- Starting airspeed.
	@param pitch number -- Current pitch angle in radians.
	@param yawRate number -- Current yaw rate in radians per second.
	@param dt number -- Elapsed time in seconds.
	@param stats Stats -- Resolved glider handling stats.
	@return number -- Updated airspeed.
]=]
function GlideMath.step(speed: number, pitch: number, yawRate: number, dt: number, stats: Stats): number
	const Elapsed = if dt == dt then math.clamp(dt, 0, MAX_FRAME) else 0
	const Steps = math.max(1, math.ceil(Elapsed / MAX_STEP))
	const Step = Elapsed / Steps
	const DiveFraction = math.clamp(-pitch / math.sin(MAX_PITCH), 0, 1)
	const DragFactor = DRAG * stats.SpeedBleed * (1 - DIVE_DRAG_RELIEF * DiveFraction)
	const TurnLoad = math.abs(yawRate) / stats.SustainableTurnRate
	const PitchPush = -math.clamp(pitch, -1, 1) * PITCH_ACCELERATION * stats.Gravity

	local CurrentSpeed = speed
	for _ = 1, Steps do
		const DragLoss = DragFactor * CurrentSpeed * CurrentSpeed
		const TurnLoss = stats.TurnDrag * CurrentSpeed * TurnLoad * TurnLoad
		CurrentSpeed = math.max(CurrentSpeed + (PitchPush - DragLoss - TurnLoss) * Step, 0)
	end
	return CurrentSpeed
end

--[=[
	Integrates airspeed together with active booster spooling and residual booster momentum decay.
	@param speed number -- Unboosted base airspeed.
	@param boosterSpeed number -- Residual booster speed delta.
	@param boosterAge number -- Active booster ignition age in seconds.
	@param activeBoosterSpeed number -- Target boost speed while thrusting (0 when inactive).
	@param pitch number -- Current pitch angle in radians.
	@param yawRate number -- Current yaw rate in radians per second.
	@param dt number -- Elapsed time in seconds.
	@param stats Stats -- Resolved glider handling stats.
	@return (number, number, number) -- Next base speed, booster speed delta, and booster age.
]=]
function GlideMath.flightStep(
	speed: number,
	boosterSpeed: number,
	boosterAge: number,
	activeBoosterSpeed: number,
	pitch: number,
	yawRate: number,
	dt: number,
	stats: Stats
): (number, number, number)
	if activeBoosterSpeed == 0 and boosterSpeed == 0 then
		return GlideMath.step(speed, pitch, yawRate, dt, stats), 0, 0
	end

	const Elapsed = if dt == dt then math.clamp(dt, 0, MAX_FRAME) else 0
	const Steps = math.max(1, math.ceil(Elapsed / MAX_STEP))
	const Step = Elapsed / Steps
	local NextSpeed = speed
	local NextBoosterSpeed = boosterSpeed
	local NextBoosterAge = boosterAge

	for _ = 1, Steps do
		const PreviousSpeed = NextSpeed
		NextSpeed = GlideMath.step(PreviousSpeed, pitch, yawRate, Step, stats)
		const CombinedStep = GlideMath.step(PreviousSpeed + NextBoosterSpeed, pitch, yawRate, Step, stats)
		NextBoosterSpeed = math.max(0, CombinedStep - NextSpeed)
		if activeBoosterSpeed <= 0 then
			NextBoosterAge = 0
			continue
		end

		NextBoosterAge = math.min(NextBoosterAge + Step, BOOSTER_RAMP_SECONDS)
		const Progress = NextBoosterAge / BOOSTER_RAMP_SECONDS
		const SmoothRamp = Progress * Progress * (3 - 2 * Progress)
		-- A new ignition spools from zero without deleting momentum already earned.
		NextBoosterSpeed = math.max(NextBoosterSpeed, activeBoosterSpeed * SmoothRamp)
	end

	return NextSpeed, NextBoosterSpeed, NextBoosterAge
end

--[=[
	Computes vertical sink speed at the current airspeed relative to cruise lift.
	@param speed number -- Current total forward speed.
	@param cruise number -- Reference cruise speed from `limits`.
	@param stats Stats -- Resolved glider handling stats.
	@return number -- Downward sink speed in studs per second.
]=]
function GlideMath.sink(speed: number, cruise: number, stats: Stats): number
	const Lift = math.clamp((speed - STALL_SPEED) / (cruise - STALL_SPEED), 0, 1)
	return (MAX_SINK - (MAX_SINK - MIN_SINK) * Lift) * stats.Gravity * stats.SinkMultiplier
end

-- ============================================================================
-- 3. SPRINGS, CAMERA FOV & ENVELOPE BOUNDS
-- ============================================================================

--[=[
	Computes initial upward vertical velocity required to reach a spring apex height.
	@param height number -- Target bounce height in studs.
	@param gravity number -- Active world gravity.
	@return number -- Upward launch speed in studs per second.
]=]
function GlideMath.springLaunchSpeed(height: number, gravity: number): number
	return math.sqrt(2 * gravity * height)
end

--[=[
	Computes forward-speed bonus multiplier applied to spring bounce height.
	@param forwardSpeed number -- Forward airspeed at spring contact.
	@return number -- Height multiplier (>= 1).
]=]
function GlideMath.springHeightMultiplier(forwardSpeed: number): number
	const Span = SPRING_BONUS_FULL_SPEED - SPRING_BONUS_START_SPEED
	const Progress = math.clamp((forwardSpeed - SPRING_BONUS_START_SPEED) / Span, 0, 1)
	return 1 + SPRING_MAX_HEIGHT_BONUS * Progress
end

--[=[
	Resolves vertical velocity while blending spring upward launch velocity with natural glide vertical speed.
	@param naturalVertical number -- Natural glide vertical velocity.
	@param springVelocity number -- Current spring vertical velocity.
	@param gravity number -- Active world gravity.
	@param dt number -- Step delta time in seconds.
	@return (number, number) -- Effective vertical velocity and decayed spring velocity.
]=]
function GlideMath.springVertical(
	naturalVertical: number,
	springVelocity: number,
	gravity: number,
	dt: number
): (number, number)
	return math.max(naturalVertical, springVelocity), springVelocity - gravity * dt
end

--[=[
	Computes normalized speed sensation ratio in [0, 1) above stall speed.
	@param speed number -- Current airspeed.
	@return number -- Normalized speed ratio.
]=]
function GlideMath.ratio(speed: number): number
	return 1 - math.exp(-math.max(speed - STALL_SPEED, 0) / FOV_SPEED_SCALE)
end

--[=[
	Computes target camera field of view in degrees for a given airspeed.
	@param speed number -- Current airspeed.
	@return number -- Target camera FOV in degrees.
]=]
function GlideMath.fov(speed: number): number
	return BASE_FOV + GlideMath.ratio(speed) * FOV_GAIN
end

--[=[
	Computes an upper energy-conservation bound on unboosted speed between two altitudes.
	@param launchSpeed number -- Initial launch speed.
	@param startHeight number -- Initial altitude Y.
	@param currentHeight number -- Current altitude Y.
	@param stats Stats -- Resolved glider handling stats.
	@return number -- Upper speed bound in studs per second.
]=]
function GlideMath.speedBound(launchSpeed: number, startHeight: number, currentHeight: number, stats: Stats): number
	const Energy = launchSpeed * launchSpeed + 2 * PITCH_ACCELERATION * stats.Gravity * (startHeight - currentHeight)
	const Speed = math.sqrt(math.max(STALL_SPEED * STALL_SPEED, Energy))
	const _: number, Cruise: number = GlideMath.limits(launchSpeed)
	return math.max(
		Speed + GlideMath.sink(Speed, Cruise, stats),
		STALL_SPEED + MAX_SINK * stats.Gravity * stats.SinkMultiplier
	)
end

return table.freeze(GlideMath)
