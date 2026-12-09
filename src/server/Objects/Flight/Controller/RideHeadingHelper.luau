--!strict
--!native
--!optimize 2

-- Services --
const RunService = game:GetService("RunService") :: RunService
const Workspace = game:GetService("Workspace") :: Workspace

-- Libraries --
const RideStoreHelper = require(script.Parent:WaitForChild("RideStoreHelper"))
const RideGeometryHelper = require(script.Parent:WaitForChild("RideGeometryHelper"))
const RideCalibrationHelper = require(script.Parent:WaitForChild("RideCalibrationHelper"))
const RideContactHelper = require(script.Parent:WaitForChild("RideContactHelper"))
const RideFastGuideStepHelper = require(script.Parent:WaitForChild("RideFastGuideStepHelper"))
const RideTakeoffBoostHelper = require(script.Parent:WaitForChild("RideTakeoffBoostHelper"))
const RideReleaseHelper = require(script.Parent:WaitForChild("RideReleaseHelper"))
const RideLandingHelper = require(script.Parent:WaitForChild("RideLandingHelper"))

-- Configs --
const BLEED_REFUND = 0
const DESCENT_BASE = 0
const DESCENT_GAIN = 0
const CLIMB_BASE = 0
const CLIMB_GAIN = 0

-- Tables --
const RideHeadingHelper = {}

-- Functions --
-- ============================================================================
-- 1. FULL SLIDE RAIL, TAKEOFF LATCH & GLIDE LANDING ORCHESTRATOR
-- ============================================================================

--[=[
	Steers a launched sled along its ramp, manages takeoff gates/dash boosts/release latch, and tracks rider landing.
	@param RideScript Instance -- Authoritative `Ride` ModuleScript for tuning attribute reads.
	@param TargetPlayer Player -- Launching rider.
	@param RampModel Model -- Active mega-ramp model.
	@param SledPart BasePart -- Active physics sled part.
	@param Height number -- Measured ramp height in studs.
	@param SpeedScale number -- Equipped sled speed scale multiplier.
	@param OnReturnToStation (Player, number, number?) -> boolean -- Station return callback.
	@param OnTryReservedBoard (Model) -> () -- Queued boarding resume callback.
	@return () -> () -- Idempotent cleanup closure tearing down all rail constraints and listeners.
]=]
function RideHeadingHelper.holdHeading(
	RideScript: Instance,
	TargetPlayer: Player,
	RampModel: Model,
	SledPart: BasePart,
	Height: number,
	SpeedScale: number,
	OnReturnToStation: (Player, number, number?) -> boolean,
	OnTryReservedBoard: (Model) -> ()
): () -> ()
	const TraceId, TraceRunId = TargetPlayer:GetAttribute("RunTraceId"), RideStoreHelper.RunIds[TargetPlayer]
	const EnergyScale = SpeedScale * SpeedScale
	const RunDirection = RideGeometryHelper.sledForward(SledPart.CFrame)

	const ProbeLead = RideStoreHelper.tuningNumber(RideScript, "ProbeLead", RideContactHelper.PROBE_LEAD)
	const Refund = RideStoreHelper.tuningNumber(RideScript, "BleedRefund", BLEED_REFUND)
	const SqrtHeight = math.sqrt(Height)
	const DescentBase = RideStoreHelper.tuningNumber(RideScript, "DescentBase", DESCENT_BASE)
	const DescentGain = RideStoreHelper.tuningNumber(RideScript, "DescentGain", DESCENT_GAIN)
	const ClimbBase = RideStoreHelper.tuningNumber(RideScript, "ClimbBase", CLIMB_BASE)
	const ClimbGain = RideStoreHelper.tuningNumber(RideScript, "ClimbGain", CLIMB_GAIN)
	const DescentTarget = (DescentBase + DescentGain * SqrtHeight) * SpeedScale
	const ClimbFloor = (ClimbBase + ClimbGain * SqrtHeight) * SpeedScale
	const DownforceGain = RideStoreHelper.tuningNumber(RideScript, "SlideDownforce", RideContactHelper.SLIDE_DOWNFORCE)
	const IsCalibrating = RideStoreHelper.tuningNumber(RideScript, "Calibrate", 0) > 0
	const TrimAdd = RideStoreHelper.tuningNumber(RideScript, "TrimOverride", 0)
	const EntryCapOverride = RideStoreHelper.tuningNumber(RideScript, "EntryCap", 0)
	const LateCapOverride = RideStoreHelper.tuningNumber(RideScript, "LateCap", 0)

	const RailRig = RideContactHelper.createRailRig(RideScript, RampModel, SledPart, RunDirection, SpeedScale, EnergyScale, DownforceGain)
	const ParamsBundle = RideContactHelper.buildParamsBundle(SledPart, RampModel, SpeedScale)
	const _, EdgePos = RideGeometryHelper.startEdge(RampModel, SledPart)
	const TakeoffPlan = RideCalibrationHelper.solveTakeoffPlan(RampModel, SledPart, RunDirection, Height, SpeedScale, EnergyScale, TrimAdd)
	const BoostTrack = RideTakeoffBoostHelper.createState(TargetPlayer, RampModel, SledPart)

	const StartPlatform = RampModel:FindFirstChild(RideGeometryHelper.START_PLATFORM_NAME)
	const ProbeTopY = if StartPlatform and StartPlatform:IsA("BasePart")
		then StartPlatform.Position.Y + RideGeometryHelper.halfExtentAlong(StartPlatform.Size, StartPlatform.CFrame, Vector3.yAxis)
		else nil

	local CurrentNormal = Vector3.yAxis
	const InitialSupport = RideContactHelper.sampleContactNormal(
		SledPart,
		RunDirection,
		SpeedScale,
		ProbeTopY,
		TakeoffPlan.lipTipY,
		ProbeLead,
		ParamsBundle.contactParams
	)
	if InitialSupport then
		CurrentNormal = InitialSupport
	end
	RailRig.align.CFrame = RideContactHelper.goalCFrame(RailRig.align.CFrame, CurrentNormal, RunDirection, SledPart.Position, nil, nil)

	const Gravity = Workspace.Gravity
	const SlideGravity = if SpeedScale > 1 then Gravity else Gravity * EnergyScale
	const ReferenceGravity = Gravity * (1 + DownforceGain)
	local IsLatched, IsReleased = false, false
	local LastForwardSpeed: number? = nil

	const GuideState = RideFastGuideStepHelper.createFastGuide(
		TargetPlayer,
		TraceRunId,
		RampModel,
		SledPart,
		RunDirection,
		SpeedScale,
		CurrentNormal,
		ProbeTopY,
		TakeoffPlan.latchFinish,
		SlideGravity,
		ReferenceGravity,
		RailRig,
		ParamsBundle,
		OnReturnToStation,
		function(): boolean
			return IsReleased
		end
	)
	const LandingTracker = RideLandingHelper.createTracker(TargetPlayer, TraceId, TraceRunId, SledPart, OnReturnToStation)

	local PreSimConnection: RBXScriptConnection? = nil
	if SpeedScale > 1 then
		PreSimConnection = RunService.PreSimulation:Connect(function(DeltaTimeSim: number)
			if IsReleased then
				return
			end
			RideFastGuideStepHelper.stepPreSimulation(
				DeltaTimeSim,
				TargetPlayer,
				GuideState,
				RampModel,
				SledPart,
				RunDirection,
				EdgePos,
				SpeedScale,
				TakeoffPlan.lengthScale,
				ReferenceGravity,
				TakeoffPlan.latchFinish,
				TakeoffPlan.lipTipY,
				IsLatched,
				BoostTrack.boosterFired,
				BoostTrack.boosterCount,
				BoostTrack.firedZones[3],
				RailRig
			)
			CurrentNormal = GuideState.normal
		end)
	end

	const HeartbeatConnection = RunService.Heartbeat:Connect(function(DeltaTime: number)
		if BoostTrack.exitSeedPending and not IsReleased then
			BoostTrack.exitSeedPending = false
			RideStoreHelper.seedFlight(TargetPlayer, SledPart)
		end

		const RingRoot = RideTakeoffBoostHelper.advanceExitRings(TargetPlayer, BoostTrack, IsReleased, IsLatched)
		local SupportNormal: Vector3? = nil
		if not IsReleased then
			SupportNormal = RideContactHelper.sampleContactNormal(
				SledPart,
				RunDirection,
				SpeedScale,
				ProbeTopY,
				TakeoffPlan.lipTipY,
				ProbeLead,
				ParamsBundle.contactParams
			)
		end

		if SpeedScale <= 1 and SupportNormal then
			CurrentNormal = SupportNormal
		end
		if SpeedScale <= 1 and not IsReleased then
			RailRig.align.CFrame = RideContactHelper.goalCFrame(RailRig.align.CFrame, CurrentNormal, RunDirection, SledPart.Position, nil, nil)
		end

		const ActiveDownforce = RailRig.downforce
		if SpeedScale <= 1 and ActiveDownforce then
			const Speed = SledPart.AssemblyLinearVelocity.Magnitude
			local PressScale = math.clamp((Speed / (120 * SpeedScale)) ^ 2, 0, 1)
			if not EdgePos or (SledPart.Position - EdgePos):Dot(RunDirection) >= 0 then
				PressScale = 1
			end
			const DownY = -Workspace.Gravity * SledPart.AssemblyMass * (EnergyScale - 1 + DownforceGain * PressScale * EnergyScale)
			ActiveDownforce.Force = Vector3.new(0, DownY, 0)
		end

		local CurrentVel = SledPart.AssemblyLinearVelocity
		const ActiveGuide, ActiveSample = GuideState.guide, GuideState.sample
		if ActiveGuide and ActiveGuide.Enabled and not GuideState.exited and ActiveSample then
			CurrentVel = ActiveSample.tangent * ActiveGuide.PlaneVelocity.X
		end
		local ForwardSpeed = CurrentVel:Dot(RunDirection)

		RideTakeoffBoostHelper.applySlideAssists(
			SledPart,
			RunDirection,
			CurrentNormal,
			CurrentVel,
			ForwardSpeed,
			LastForwardSpeed,
			Refund,
			DescentTarget,
			ClimbFloor,
			SpeedScale
		)
		RideTakeoffBoostHelper.stepTakeoffZones(
			TargetPlayer,
			SledPart,
			RunDirection,
			CurrentVel,
			ForwardSpeed,
			SpeedScale,
			SlideGravity,
			ReferenceGravity,
			EntryCapOverride,
			LateCapOverride,
			IsCalibrating,
			TakeoffPlan,
			BoostTrack,
			GuideState
		)
		RideTakeoffBoostHelper.stepDashPanelBoost(
			TargetPlayer,
			RampModel,
			SledPart,
			RunDirection,
			SpeedScale,
			ReferenceGravity,
			BoostTrack,
			GuideState
		)

		if SpeedScale > 1 then
			CurrentVel = SledPart.AssemblyLinearVelocity
			ForwardSpeed = CurrentVel:Dot(RunDirection)
		end

		if not IsLatched then
			IsLatched = RideReleaseHelper.tryLatchTakeoff(
				TargetPlayer,
				TraceId,
				TraceRunId,
				RampModel,
				SledPart,
				RunDirection,
				Height,
				SpeedScale,
				SupportNormal,
				CurrentVel,
				ForwardSpeed,
				TakeoffPlan,
				BoostTrack,
				RailRig,
				GuideState,
				function()
					IsReleased = true
				end,
				OnTryReservedBoard
			)
		end

		if IsLatched and not LandingTracker.controlBack then
			RideTakeoffBoostHelper.stepExitRingAwards(TargetPlayer, SledPart, RingRoot, BoostTrack, IsReleased)
		end
		if IsReleased and not LandingTracker.controlBack then
			LandingTracker.step(DeltaTime)
		end

		LastForwardSpeed = ForwardSpeed
		if SpeedScale <= 1 and not IsReleased and not RailRig.align.Enabled and (not EdgePos or (SledPart.Position - EdgePos):Dot(RunDirection) > 0) then
			RailRig.align.Enabled = true
		end
	end)

	return function()
		HeartbeatConnection:Disconnect()
		if PreSimConnection then
			PreSimConnection:Disconnect()
		end
		RailRig.releasePlane()
		GuideState.release()
		LandingTracker.cleanup()
		RailRig.attachment:Destroy()
		RailRig.destroyDownforce()
	end
end

return table.freeze(RideHeadingHelper)
