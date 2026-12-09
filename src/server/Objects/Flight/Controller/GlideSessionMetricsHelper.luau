--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const UtilitiesFolder = SharedFolder:WaitForChild("Utilities") :: Folder
const CoreFolder = script.Parent.Parent:WaitForChild("Core") :: Folder

-- Libraries --
const SystemsConfigs = require(SharedFolder:WaitForChild("SystemsConfigs"))
const GlideMath = require(UtilitiesFolder.Flight.Core.GlideMath)
const RunSettlement = require(UtilitiesFolder.Flight.Core.RunSettlement)
const RingRollMath = require(UtilitiesFolder.Flight.Core.RingRollMath)
const RingVesselContact = require(UtilitiesFolder.Flight.Core.RingVesselContact)
const FlightEnvelope = require(CoreFolder:WaitForChild("FlightEnvelope"))

-- Configs --
const COURSE_LAYOUT = SystemsConfigs.CourseLayout
const COURSE_FINISH = COURSE_LAYOUT.Finish
const COURSE_DIRECTION = COURSE_LAYOUT.Direction
const MINIMUM_HOVER_SPEED = GlideMath.Tuning.StallSpeed * math.cos(GlideMath.Tuning.MaxPitch) * 0.1

export type SpringSource = "touch" | "sweep" | "hint"
export type SpringBounce = (Player, BasePart, SpringSource) -> ()

export type Metrics = {
	runId: number,
	character: Model,
	startedAt: number,
	sampledAt: number,
	elapsed: number,
	origin: Vector3,
	position: Vector3,
	groundY: number,
	direction: Vector3,
	targetDistance: number,
	budget: number,
	motionAt: number,
	motionTravel: number,
	invalid: boolean,
	finished: boolean,
	speed: number,
	altitude: number,
	distance: number,
}

export type Session = {
	cleanup: any,
	restoreCollision: () -> (),
	humanoid: Humanoid,
	evaluateStateMachine: boolean,
	root: BasePart,
	folder: Folder,
	ringBoostReceipt: RemoteEvent,
	launchSpeed: number,
	envelope: FlightEnvelope.State,
	stats: GlideMath.Stats,
	ringBoostTotal: number,
	rings: { [string]: boolean },
	rollQueue: RingRollMath.Queue,
	ringBody: RingVesselContact.Body,
	bounceSerial: number,
	springPosition: Vector3,
	boosterVisual: Model?,
	boosterMaxSpeed: number,
	metrics: Metrics?,
}

-- Tables --
const GlideSessionMetricsHelper = {}

-- Functions --
-- ============================================================================
-- 1. RUN TELEMETRY INITIALIZATION, ENVELOPE SAMPLING & SETTLEMENT
-- ============================================================================

--[=[
	Checks whether all three components of a `Vector3` are finite numbers.
	@param Value Vector3 -- Vector to validate.
	@return boolean -- True when X, Y, and Z are finite.
]=]
function GlideSessionMetricsHelper.isFiniteVector(Value: Vector3): boolean
	return Value.X > -math.huge
		and Value.X < math.huge
		and Value.Y > -math.huge
		and Value.Y < math.huge
		and Value.Z > -math.huge
		and Value.Z < math.huge
end

--[=[
	Advances a session's energy envelope to the current clock and returns its instantaneous speed bound.
	@param TargetSession Session -- Active glide session.
	@param Height number -- World-Y altitude to evaluate against the energy ceiling.
	@return number -- Maximum permissible speed in studs/sec.
]=]
function GlideSessionMetricsHelper.speedBound(TargetSession: Session, Height: number): number
	FlightEnvelope.advance(TargetSession.envelope, os.clock())
	return FlightEnvelope.speedBound(TargetSession.envelope, Height)
end

--[=[
	Initializes server-authoritative run telemetry at glide launch by probing ground elevation.
	@param TargetPlayer Player -- Gliding player.
	@param RootPart BasePart -- Character `HumanoidRootPart`.
	@param RunId number -- Monotonic run identifier.
	@param LaunchSpeed number -- Initial airspeed magnitude.
	@param AirborneOrigin Vector3? -- Optional lip release origin before glide takeover.
	@return Metrics? -- Initialized metrics state, or nil if ground/origin is invalid.
]=]
function GlideSessionMetricsHelper.metricStart(
	TargetPlayer: Player,
	RootPart: BasePart,
	RunId: number,
	LaunchSpeed: number,
	AirborneOrigin: Vector3?
): Metrics?
	const BaseplatesFolder = Workspace:FindFirstChild("Baseplates")
	const Character = TargetPlayer.Character
	const RunOrigin = AirborneOrigin or RootPart.Position
	if
		not Character
		or not GlideSessionMetricsHelper.isFiniteVector(RootPart.Position)
		or not GlideSessionMetricsHelper.isFiniteVector(RunOrigin)
	then
		return nil
	end

	const GroundParams = RaycastParams.new()
	GroundParams.FilterType = Enum.RaycastFilterType.Include
	const GroundSources = { Workspace.Terrain } :: { Instance }
	if BaseplatesFolder then
		table.insert(GroundSources, BaseplatesFolder)
	end
	const SingleBaseplate = Workspace:FindFirstChild("Baseplate")
	if SingleBaseplate and SingleBaseplate:IsA("BasePart") then
		table.insert(GroundSources, SingleBaseplate)
	end
	GroundParams.FilterDescendantsInstances = GroundSources
	GroundParams.RespectCanCollide = true

	const GroundHit = Workspace:Raycast(
		Vector3.new(RootPart.Position.X, 4096, RootPart.Position.Z),
		Vector3.new(0, -8192, 0),
		GroundParams
	)
	const TargetDistance = (COURSE_FINISH - RunOrigin):Dot(COURSE_DIRECTION)
	if not GroundHit or not (TargetDistance > 0 and TargetDistance < math.huge) then
		return nil
	end

	const Now = os.clock()
	return {
		runId = RunId,
		character = Character,
		startedAt = Now,
		sampledAt = Now,
		elapsed = 0,
		origin = RunOrigin,
		position = RootPart.Position,
		groundY = GroundHit.Position.Y,
		direction = COURSE_DIRECTION,
		targetDistance = TargetDistance,
		budget = LaunchSpeed * 0.25,
		motionAt = Now,
		motionTravel = 0,
		invalid = false,
		finished = false,
		speed = LaunchSpeed,
		altitude = math.max(0, RootPart.Position.Y - GroundHit.Position.Y),
		distance = math.max(0, (RootPart.Position - RunOrigin):Dot(COURSE_DIRECTION)),
	}
end

--[=[
	Samples player displacement, speed bounds, ceiling limits, and anti-hover motion windows.
	@param TargetPlayer Player -- Gliding player.
	@param TargetSession Session -- Active glide session.
]=]
function GlideSessionMetricsHelper.sampleMetrics(TargetPlayer: Player, TargetSession: Session)
	const RunMetrics = TargetSession.metrics
	if not RunMetrics or RunMetrics.invalid or RunMetrics.finished then
		return
	end

	const RootPart = TargetSession.root
	const Now = os.clock()
	if
		TargetPlayer.Parent ~= Players
		or TargetPlayer.Character ~= RunMetrics.character
		or RootPart.Parent ~= RunMetrics.character
		or TargetSession.humanoid.Health <= 0
		or TargetSession.folder.Parent ~= RootPart
	then
		RunMetrics.invalid = true
		return
	end

	const CurrentPos = RootPart.Position
	const CurrentVel = RootPart.AssemblyLinearVelocity
	if
		not GlideSessionMetricsHelper.isFiniteVector(CurrentPos)
		or not GlideSessionMetricsHelper.isFiniteVector(CurrentVel)
	then
		RunMetrics.invalid = true
		return
	end

	const DeltaTime = math.max(0, Now - RunMetrics.sampledAt)
	RunMetrics.sampledAt = Now
	RunMetrics.elapsed += DeltaTime

	const MaxLegalSpeed = GlideSessionMetricsHelper.speedBound(
		TargetSession,
		math.max(CurrentPos.Y, RunMetrics.groundY)
	)
	const BudgetRate = MaxLegalSpeed + math.max(10, TargetSession.launchSpeed * 0.25)
	RunMetrics.budget = math.min(RunMetrics.budget + BudgetRate * DeltaTime, BudgetRate * (0.25 + DeltaTime))

	const Displacement = CurrentPos - RunMetrics.position
	const TravelDist = Displacement.Magnitude
	if TravelDist > RunMetrics.budget or CurrentPos.Y > TargetSession.envelope.ceiling + 10 then
		RunMetrics.invalid = true
		return
	end

	if TravelDist >= 0.001 then
		RunMetrics.motionTravel += TravelDist
	end

	const MotionWindowSeconds = Now - RunMetrics.motionAt
	if MotionWindowSeconds >= 3 then
		if RunMetrics.motionTravel < MINIMUM_HOVER_SPEED * MotionWindowSeconds then
			RunMetrics.invalid = true
			return
		end
		RunMetrics.motionAt = Now
		RunMetrics.motionTravel = 0
	end

	if TravelDist < 0.001 then
		return
	end

	const ObservedSpeed = TravelDist / math.max(RunMetrics.elapsed, 1 / 240)
	RunMetrics.speed = math.max(RunMetrics.speed, math.min(ObservedSpeed, CurrentVel.Magnitude, MaxLegalSpeed))
	RunMetrics.altitude = math.max(RunMetrics.altitude, CurrentPos.Y - RunMetrics.groundY)
	RunMetrics.distance = math.max(RunMetrics.distance, (CurrentPos - RunMetrics.origin):Dot(RunMetrics.direction))
	RunMetrics.position = CurrentPos
	RunMetrics.budget -= TravelDist
	RunMetrics.elapsed = 0
end

--[=[
	Finalizes run telemetry on landing and returns validated settlement stats and target course distance.
	@param TargetPlayer Player -- Landing player.
	@param TargetSession Session? -- Active glide session.
	@param RunId number -- Expected run ID.
	@return (RunSettlement.Stats?, number?) -- Validated run stats and course target distance, or `(nil, nil)`.
]=]
function GlideSessionMetricsHelper.finishRun(
	TargetPlayer: Player,
	TargetSession: Session?,
	RunId: number
): (RunSettlement.Stats?, number?)
	const RunMetrics = if TargetSession then TargetSession.metrics else nil
	if not TargetSession or not RunMetrics or RunMetrics.runId ~= RunId or RunMetrics.finished then
		return nil, nil
	end
	GlideSessionMetricsHelper.sampleMetrics(TargetPlayer, TargetSession)
	RunMetrics.finished = true
	if RunMetrics.invalid then
		return nil, nil
	end
	return {
		Speed = RunMetrics.speed,
		Altitude = RunMetrics.altitude,
		Duration = math.max(0, os.clock() - RunMetrics.startedAt),
		Distance = RunMetrics.distance,
	},
		RunMetrics.targetDistance
end

return table.freeze(GlideSessionMetricsHelper)
