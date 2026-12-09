--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const UtilitiesFolder = SharedFolder:WaitForChild("Utilities") :: Folder
const CoreFolder = script.Parent.Parent:WaitForChild("Core") :: Folder
const ObjectsFolder = script.Parent.Parent.Parent :: Folder
const ProgressionControllerFolder = ObjectsFolder:WaitForChild("Progression"):WaitForChild("Controller") :: Folder

-- Libraries --
const RunTrace = require(UtilitiesFolder.Flight.Core.RunTrace)
const RampReleaseReward = require(CoreFolder:WaitForChild("RampReleaseReward"))
const GlideSession = require(script.Parent:WaitForChild("GlideSession"))
const RideStoreHelper = require(script.Parent:WaitForChild("RideStoreHelper"))
const RideGeometryHelper = require(script.Parent:WaitForChild("RideGeometryHelper"))
const RideCalibrationHelper = require(script.Parent:WaitForChild("RideCalibrationHelper"))
const RideContactHelper = require(script.Parent:WaitForChild("RideContactHelper"))
const RideFastGuideStepHelper = require(script.Parent:WaitForChild("RideFastGuideStepHelper"))
const RideTakeoffBoostHelper = require(script.Parent:WaitForChild("RideTakeoffBoostHelper"))
const BossProgress = require(ProgressionControllerFolder:WaitForChild("BossProgress"))

-- Configs --
const RELEASE_DELAY = 0.5

-- Tables --
const RideReleaseHelper = {}

-- Functions --
-- ============================================================================
-- 1. LIP TAKEOFF LATCH, MOMENTUM REWARD & TIMED GLIDE HANDOFF
-- ============================================================================

const function HasClearedGeneratedRamp(SledPart: BasePart, GeneratedFolder: Instance?): boolean
	if not GeneratedFolder then
		return true
	end
	for _, TouchingPart: BasePart in ipairs(SledPart:GetTouchingParts()) do
		if TouchingPart:IsDescendantOf(GeneratedFolder) then
			return false
		end
	end
	return true
end

--[=[
	Checks whether a sliding sled has cleared the lip tip, latches `gliding`, awards release bonus, and schedules detachment.
	@param TargetPlayer Player -- Sliding player.
	@param TraceId any -- Active `RunTraceId` attribute snapshot.
	@param TraceRunId number? -- Active run ID snapshot.
	@param RampModel Model -- Active mega-ramp model.
	@param SledPart BasePart -- Sliding physics sled part.
	@param RunDirection Vector3 -- Horizontal unit slide heading.
	@param Height number -- Measured ramp height in studs.
	@param SpeedScale number -- Equipped sled speed scale.
	@param SupportNormal Vector3? -- Current runner contact support normal (must be nil for airborne latch).
	@param Velocity Vector3 -- Current sled linear velocity.
	@param ForwardSpeed number -- Current along-run forward speed.
	@param TakeoffPlan RideCalibrationHelper.SolvedTakeoffPlan -- Lip finish and tip height bounds.
	@param TrackState RideTakeoffBoostHelper.BoostTrackState -- Earned dash/exit-ring tracker.
	@param RailRig RideContactHelper.RailRig -- Active alignment constraint rig.
	@param GuideState RideFastGuideStepHelper.GuideState -- Fast-sled guide state.
	@param SetReleased () -> () -- Callback marking the ride released into free flight.
	@param OnTryReservedBoard (Model) -> () -- Callback resuming queued boarding on the freed ramp.
	@return boolean -- True when takeoff latched on this step.
]=]
function RideReleaseHelper.tryLatchTakeoff(
	TargetPlayer: Player,
	TraceId: any,
	TraceRunId: number?,
	RampModel: Model,
	SledPart: BasePart,
	RunDirection: Vector3,
	Height: number,
	SpeedScale: number,
	SupportNormal: Vector3?,
	Velocity: Vector3,
	ForwardSpeed: number,
	TakeoffPlan: RideCalibrationHelper.SolvedTakeoffPlan,
	TrackState: RideTakeoffBoostHelper.BoostTrackState,
	RailRig: RideContactHelper.RailRig,
	GuideState: RideFastGuideStepHelper.GuideState,
	SetReleased: () -> (),
	OnTryReservedBoard: (Model) -> ()
): boolean
	const LatchFinish = TakeoffPlan.latchFinish
	if RideStoreHelper.RunsAtom()[TargetPlayer] ~= "sliding" or LatchFinish == nil then
		return false
	end

	const HalfLen = RideGeometryHelper.halfExtentAlong(SledPart.Size, SledPart.CFrame, RunDirection)
	const HalfY = RideGeometryHelper.halfExtentAlong(SledPart.Size, SledPart.CFrame, Vector3.yAxis)
	const LipTipY = TakeoffPlan.lipTipY
	const GeneratedFolder = RampModel:FindFirstChild("Generated")

	local PastLip = SledPart.Position:Dot(RunDirection) > LatchFinish + HalfLen + 1
	local ClearedTip = SpeedScale == 1 or LipTipY == nil or SledPart.Position.Y + HalfY >= LipTipY
	if SpeedScale > 1 and LipTipY ~= nil then
		PastLip = SledPart.Position:Dot(RunDirection) + HalfLen > LatchFinish
		ClearedTip = GuideState.exited
			and not GuideState.failed
			and SledPart.Position.Y - HalfY >= LipTipY
			and HasClearedGeneratedRamp(SledPart, GeneratedFolder)
	end

	if not (PastLip and ClearedTip and SupportNormal == nil and Velocity.Y > 0 and ForwardSpeed > 0) then
		return false
	end

	if RunTrace.enabled() then
		RunTrace.write(TargetPlayer, "ride.takeoff.latched", {
			lip = LatchFinish,
			position = SledPart.Position,
			velocity = Velocity,
			support = SupportNormal,
			forward = ForwardSpeed,
		})
	end

	const EarnedTurbo = if TrackState.boosterFired then TrackState.dashCount else 0
	const ForwardFraction: number, UpFraction: number = RampReleaseReward(
		Height,
		RideStoreHelper.lipRungOf(RampModel),
		EarnedTurbo
	)
	const BonusVelocity = RunDirection * ForwardSpeed * ForwardFraction + Vector3.yAxis * Velocity.Y * UpFraction
	if BonusVelocity.Magnitude > 0 then
		SledPart.AssemblyLinearVelocity = Velocity + BonusVelocity
		if RunTrace.enabled() then
			RunTrace.write(TargetPlayer, "ride.airborne.reward", {
				before = Velocity,
				velocity = SledPart.AssemblyLinearVelocity,
				reward = BonusVelocity,
			})
		end
	end

	RideStoreHelper.seedFlight(TargetPlayer, SledPart)
	RideStoreHelper.setPhase(TargetPlayer, "gliding")
	BossProgress.onboardingEvent(TargetPlayer, "Airborne")
	RailRig.destroyDownforce()

	const PendingDetacher = RideStoreHelper.Detachers[TargetPlayer]
	if RunTrace.enabled() then
		RunTrace.write(
			TargetPlayer,
			"ride.release.scheduled",
			{ delay = RELEASE_DELAY, hasDetacher = PendingDetacher ~= nil }
		)
	end
	if not PendingDetacher then
		return true
	end

	task.delay(RELEASE_DELAY, function()
		if RideStoreHelper.Detachers[TargetPlayer] ~= PendingDetacher then
			if RunTrace.enabled() then
				RunTrace.write(TargetPlayer, "ride.release.cancelled", {
					reason = "stale detacher",
					traceId = TraceId,
					runId = TraceRunId,
					actualTraceId = TargetPlayer:GetAttribute("RunTraceId"),
					actualRunId = RideStoreHelper.RunIds[TargetPlayer],
				})
			end
			return
		end

		RideStoreHelper.Detachers[TargetPlayer] = nil
		SetReleased()
		if RunTrace.enabled() then
			RunTrace.write(
				TargetPlayer,
				"ride.release.begin",
				{ traceId = TraceId, runId = TraceRunId, state = RunTrace.snapshot(TargetPlayer) }
			)
		end

		RailRig.align:Destroy()
		if TrackState.exitSeedPending then
			TrackState.exitSeedPending = false
			RideStoreHelper.seedFlight(TargetPlayer, SledPart)
		end

		const ReleaseChar = TargetPlayer.Character
		const ReleaseRoot = if ReleaseChar then ReleaseChar:FindFirstChild("HumanoidRootPart") else nil
		local ReleaseSpeed: number? = nil
		if ReleaseRoot and ReleaseRoot:IsA("BasePart") then
			const RawVel = if SledPart:IsDescendantOf(Workspace)
				then SledPart:GetVelocityAtPosition(ReleaseRoot.Position)
				else ReleaseRoot.AssemblyLinearVelocity
			ReleaseSpeed = RawVel.Magnitude
		end

		PendingDetacher()
		RailRig.releasePlane()
		GuideState.release()

		const ActiveChar = TargetPlayer.Character
		const ActiveRoot = if ActiveChar then ActiveChar:FindFirstChild("HumanoidRootPart") else nil
		const ActiveRunId = RideStoreHelper.RunIds[TargetPlayer]
		const EquippedGliderId = RideStoreHelper.RunGliders[TargetPlayer]
		const ActiveSeed = RideStoreHelper.FlightSeeds[TargetPlayer]

		if
			ActiveRoot
			and ActiveRoot:IsA("BasePart")
			and ActiveRunId
			and EquippedGliderId
			and ActiveSeed
			and ActiveSeed.id == ActiveRunId
			and ReleaseSpeed
		then
			local InitialRolls = 0
			for RingIdx: number, WasAwarded: boolean in pairs(TrackState.exitAwarded) do
				if WasAwarded then
					InitialRolls += TrackState.exitRings[RingIdx].rolls
				end
			end
			GlideSession.start(
				TargetPlayer,
				ActiveRoot,
				ActiveRunId,
				SledPart,
				EquippedGliderId,
				ReleaseSpeed,
				InitialRolls,
				ActiveSeed.origin
			)
		elseif RunTrace.enabled() then
			RunTrace.write(
				TargetPlayer,
				"ride.release.glide_rejected",
				{ root = ActiveRoot, runId = ActiveRunId, gliderId = EquippedGliderId }
			)
		end

		SledPart.Parent = RideStoreHelper.RetiredSledsFolder
		RideStoreHelper.OccupancyAtom(function(CurrentOccupancy: { [Instance]: Player })
			const Updated = table.clone(CurrentOccupancy)
			Updated[SledPart] = nil
			return Updated
		end)
		task.defer(OnTryReservedBoard, RampModel)
	end)

	return true
end

return table.freeze(RideReleaseHelper)
