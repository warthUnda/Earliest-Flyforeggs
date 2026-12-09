--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const LocalPlayer = Players.LocalPlayer :: Player

-- Libraries --
const SystemsConfigs = require(ReplicatedStorage.Shared.SystemsConfigs)
const BoosterCatalog = require(ReplicatedStorage.Shared.Utilities.Flight.Core.BoosterCatalog)
const GlideMath = require(ReplicatedStorage.Shared.Utilities.Flight.Core.GlideMath)
const RingRollMath = require(ReplicatedStorage.Shared.Utilities.Flight.Core.RingRollMath)
const RunTrace = require(ReplicatedStorage.Shared.Utilities.Flight.Core.RunTrace)
const GlideContactHelper = require(script.Parent.GlideContactHelper)
const GlideRingHelper = require(script.Parent.GlideRingHelper)
const GlideTypesHelper = require(script.Parent.GlideTypesHelper)
const SpeedLines = require(script.Parent.SpeedLines)

-- Configs --
const COURSE_FINISH_X = SystemsConfigs.CourseLayout.Finish.X
const MAX_BOOST_SPEED = BoosterCatalog.MaxBoostSpeed
const TUNING = GlideMath.Tuning
const MAX_FRAME_DT = TUNING.MaxFrame
const CAMERA_BANK_PER_TURN = TUNING.CameraBankPerTurn
const CAMERA_BANK_RATE = TUNING.CameraBankRate
const MAX_BANK = TUNING.MaxBank
const MAX_VISUAL_BANK = TUNING.MaxVisualBank

-- Tables --
const GlidePhysicsHelper = {}

-- Functions --
-- ============================================================================
-- 1. PRE-SIMULATION GLIDE KINEMATICS & CONSTRAINT STEPPING
-- ============================================================================

--[=[
	Advances active flight aerodynamics, ring boost predictions, spring vertical decay, and prone body alignment.
	@param ActiveFlight GlideTypesHelper.Flight? -- Current flight state, if running.
	@param DeltaTime number -- PreSimulation delta time in seconds.
	@param CanSteer boolean -- Whether player camera steering input is currently active.
	@param PointerLocked boolean -- Current mouse lock diagnostic flag.
	@param ActiveSpeedLines SpeedLines.Controller -- Mounted speed-lines overlay controller.
	@param StopCallback (Reason: string) -> () -- Callback tearing down the flight session on invalidation or finish.
]=]
function GlidePhysicsHelper.StepPreSimulation(
	ActiveFlight: GlideTypesHelper.Flight?,
	DeltaTime: number,
	CanSteer: boolean,
	PointerLocked: boolean,
	ActiveSpeedLines: SpeedLines.Controller,
	StopCallback: (Reason: string) -> ()
)
	const Character = LocalPlayer.Character
	const Root = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
	const HumanoidObj = if Character then Character:FindFirstChildOfClass("Humanoid") else nil
	const Session = if Root then Root:FindFirstChild("GlideSession") else nil

	if
		not Character
		or not Root
		or not Root:IsA("BasePart")
		or not Root:IsDescendantOf(Workspace)
		or not HumanoidObj
		or HumanoidObj.Health <= 0
		or Root:FindFirstChild("SledRiderWeld")
		or not Session
		or not Session:IsA("Folder")
	then
		StopCallback("character, health, weld or session eligibility changed")
		return
	end

	if ActiveFlight and ActiveFlight.session ~= Session then
		StopCallback("session replaced")
		return
	end
	if not ActiveFlight then
		return
	end

	const Current = ActiveFlight
	const AttachmentInst = Root:FindFirstChild("GlideAttachment")
	if
		Current.root ~= Root
		or Current.character ~= Character
		or Current.humanoid ~= HumanoidObj
		or Current.velocity.Parent ~= Session
		or Current.orientation.Parent ~= Session
		or not AttachmentInst
		or Current.velocity.Attachment0 ~= AttachmentInst
		or Current.orientation.Attachment0 ~= AttachmentInst
	then
		StopCallback("constraint or character identity changed")
		return
	end

	const PreviousTraceId = Current.traceId
	const TraceAttr = GlideTypesHelper.NumberAttribute(Session, "RunTraceId")
	Current.traceId = Current.traceId or TraceAttr
	if PreviousTraceId == nil and Current.traceId ~= nil and RunTrace.enabled() then
		RunTrace.write(
			LocalPlayer,
			"glide.client.identity_observed",
			{ traceId = Current.traceId, runId = Current.runId, session = Session }
		)
	end

	if Root.Anchored or Current.touchingGround then
		return
	end

	const Dt = math.clamp(DeltaTime, 0, MAX_FRAME_DT)
	const RawBoosterSpeed = Session:GetAttribute("BoosterSpeed")
	const ActiveBoosterSpeed = if type(RawBoosterSpeed) == "number"
			and RawBoosterSpeed == RawBoosterSpeed
			and RawBoosterSpeed >= 0
			and RawBoosterSpeed <= MAX_BOOST_SPEED
		then RawBoosterSpeed
		else 0

	const RawActivation = Session:GetAttribute("BoosterActivation")
	const BoosterActivation = if type(RawActivation) == "number" then RawActivation else 0
	if BoosterActivation ~= Current.boosterActivation then
		Current.boosterActivation = BoosterActivation
		Current.boosterAge = 0
	end

	Current.age += Dt
	GlideContactHelper.ReconcileSpringState(Current, Session)
	const PendingSpring = Current.pendingSpring

	if Root.Position.X <= COURSE_FINISH_X + 48 then
		Root.AssemblyLinearVelocity = Vector3.zero
		Root.AssemblyAngularVelocity = Vector3.zero
		StopCallback("course end")
		return
	end

	const DebrisValue = Current.debris.Value
	if Current.viewDebris ~= DebrisValue then
		Current.viewRay.FilterDescendantsInstances = if DebrisValue then { Character, DebrisValue } else { Character }
		Current.viewDebris = DebrisValue
	end

	const CameraTurn = if CanSteer then Current.pendingCameraTurn else 0
	Current.pendingCameraTurn = 0
	const Control = Vector2.zero

	GlideMath.attitude(
		Current.attitude,
		Control,
		Current.cameraPitchOffset,
		CameraTurn,
		Current.speed + Current.boosterSpeed,
		Dt,
		Current.stats
	)

	const Attitude = Current.attitude
	const CosPitch = math.cos(Attitude.pitch)
	Current.direction = Vector3.new(
		-math.sin(Attitude.heading) * CosPitch,
		math.sin(Attitude.pitch),
		-math.cos(Attitude.heading) * CosPitch
	)

	const TargetCameraBank = math.clamp(Attitude.yawRate * CAMERA_BANK_PER_TURN, -MAX_BANK, MAX_BANK)
	Current.cameraBank += (TargetCameraBank - Current.cameraBank) * (1 - math.exp(
		-CAMERA_BANK_RATE * Current.stats.Stability * Dt
	))
	const VisualBank = if math.abs(Attitude.bank) > math.abs(Current.cameraBank)
		then Attitude.bank
		else Current.cameraBank

	GlideRingHelper.UpdatePredictions(Current, Root, ActiveSpeedLines)
	Current.speed, Current.boosterSpeed, Current.boosterAge = GlideMath.flightStep(
		Current.speed,
		Current.boosterSpeed,
		Current.boosterAge,
		ActiveBoosterSpeed,
		Current.direction.Y,
		Attitude.yawRate,
		Dt,
		Current.stats
	)

	const ActualSpeed = Current.speed + Current.boosterSpeed
	const Horizontal = Current.direction * ActualSpeed
	const NaturalVertical = Horizontal.Y - GlideMath.sink(ActualSpeed, Current.cruise, Current.stats)
	local Vertical = NaturalVertical
	const Gravity = Workspace.Gravity * Current.stats.Gravity

	if Current.springVelocity then
		Vertical, Current.springVelocity = GlideMath.springVertical(Vertical, Current.springVelocity, Gravity, Dt)
	end
	if PendingSpring then
		Vertical, PendingSpring.velocity = GlideMath.springVertical(Vertical, PendingSpring.velocity, Gravity, Dt)
	end

	Current.velocity.VectorVelocity = Vector3.new(Horizontal.X, Vertical, Horizontal.Z)
	const UpAxis = if math.abs(Current.direction.Y) > 0.99 then Vector3.zAxis else Vector3.yAxis
	const RollNow = Workspace:GetServerTimeNow()
	const RollAngle: number, IsRolling: boolean = RingRollMath.sample(
		Current.ringRollQueue.endTime,
		RollNow,
		Current.ringRollQueue.continuous
	)

	const ClampedBank = math.clamp(VisualBank * MAX_VISUAL_BANK / MAX_BANK, -MAX_VISUAL_BANK, MAX_VISUAL_BANK)
	Current.orientation.CFrame = CFrame.lookAt(Vector3.zero, Current.direction, UpAxis)
		* CFrame.Angles(0, 0, ClampedBank + RollAngle)
		* CFrame.Angles(-math.pi / 2, 0, 0)

	if Current.springImpact or IsRolling or Current.ringRolling then
		Root.AssemblyAngularVelocity = Vector3.zero
		Root.CFrame = CFrame.new(Root.Position) * Current.orientation.CFrame.Rotation
	end

	Current.springImpact = false
	Current.ringRolling = IsRolling
	Current.velocity.Enabled = true
	Current.orientation.Enabled = true

	if RunTrace.sample(LocalPlayer, "client.glide") and RunTrace.enabled() then
		const CurrentCamera = Workspace.CurrentCamera
		RunTrace.write(LocalPlayer, "glide.client.sample", {
			traceId = Current.traceId or false,
			runId = Current.runId,
			age = Current.age,
			dt = Dt,
			frameDelta = DeltaTime,
			speed = ActualSpeed,
			cruise = Current.cruise,
			direction = Current.direction,
			attitude = Current.attitude,
			stick = Control,
			cameraTurn = CameraTurn,
			cameraPitchOffset = Current.cameraPitchOffset,
			canSteer = CanSteer,
			pointerLocked = PointerLocked,
			velocityEnabled = Current.velocity.Enabled,
			orientationEnabled = Current.orientation.Enabled,
			commandedVelocity = Current.velocity.VectorVelocity,
			naturalVertical = NaturalVertical,
			springVelocity = if PendingSpring
				then math.max(Current.springVelocity or 0, PendingSpring.velocity)
				else Current.springVelocity,
			boosterSpeed = Current.boosterSpeed,
			ringTotal = Current.confirmedRingBoostTotal,
			cameraFrame = if CurrentCamera then CurrentCamera.CFrame else nil,
			state = RunTrace.snapshot(LocalPlayer, Root),
		})
	end
end

return GlidePhysicsHelper
