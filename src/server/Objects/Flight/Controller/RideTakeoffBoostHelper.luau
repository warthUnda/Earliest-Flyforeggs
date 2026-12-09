--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const UtilitiesFolder = SharedFolder:WaitForChild("Utilities") :: Folder
const CoreFolder = script.Parent.Parent:WaitForChild("Core") :: Folder

-- Libraries --
const RunTrace = require(UtilitiesFolder.Flight.Core.RunTrace)
const BoosterMath = require(CoreFolder:WaitForChild("BoosterMath"))
const RideStoreHelper = require(script.Parent:WaitForChild("RideStoreHelper"))
const RideGeometryHelper = require(script.Parent:WaitForChild("RideGeometryHelper"))
const RideCalibrationHelper = require(script.Parent:WaitForChild("RideCalibrationHelper"))
const RideFastGuideStepHelper = require(script.Parent:WaitForChild("RideFastGuideStepHelper"))
const RideExitRingsHelper = require(script.Parent:WaitForChild("RideExitRingsHelper"))

-- Configs --
const BOOSTER_MAX_GAP = 4
const BLEED_THRESHOLD = 12
const GATE_DV_MIN = RideCalibrationHelper.GATE_DV_MIN
const GATE_DV_CAP = RideCalibrationHelper.GATE_DV_CAP
const GATE_END_MARGIN = RideCalibrationHelper.GATE_END_MARGIN

export type BoostTrackState = RideExitRingsHelper.BoostTrackState

-- Tables --
const RideTakeoffBoostHelper = {
	createState = RideExitRingsHelper.createState,
	advanceExitRings = RideExitRingsHelper.advanceExitRings,
	stepExitRingAwards = RideExitRingsHelper.stepExitRingAwards,
}

-- Functions --
-- ============================================================================
-- 1. SLIDE ASSISTS, TAKEOFF GATE TOP-UPS & SWEPT DASH PANEL BOOSTS
-- ============================================================================

--[=[
	Applies optional Studio bleed-refund, descent-speed, and climb-floor slide assists for `SpeedScale <= 1`.
	@param SledPart BasePart -- Sliding physics sled part.
	@param RunDirection Vector3 -- Horizontal unit slide heading.
	@param CurrentNormal Vector3 -- Current surface normal.
	@param Velocity Vector3 -- Current sled linear velocity.
	@param ForwardSpeed number -- `Velocity:Dot(RunDirection)`.
	@param LastForward number? -- Previous frame's `ForwardSpeed`.
	@param BleedRefund number -- Refund fraction (`0` by default).
	@param DescentTarget number -- Optional downhill speed floor.
	@param ClimbFloor number -- Optional uphill speed floor.
	@param SpeedScale number -- Equipped sled speed scale.
]=]
function RideTakeoffBoostHelper.applySlideAssists(
	SledPart: BasePart,
	RunDirection: Vector3,
	CurrentNormal: Vector3,
	Velocity: Vector3,
	ForwardSpeed: number,
	LastForward: number?,
	BleedRefund: number,
	DescentTarget: number,
	ClimbFloor: number,
	SpeedScale: number
)
	if SpeedScale > 1 then
		return
	end
	if BleedRefund > 0 and LastForward and LastForward - ForwardSpeed > BLEED_THRESHOLD * SpeedScale then
		SledPart:ApplyImpulse(RunDirection * ((LastForward - ForwardSpeed) * BleedRefund) * SledPart.AssemblyMass)
	end
	if DescentTarget > 0 and CurrentNormal:Dot(RunDirection) > 0.25 then
		const Speed = Velocity.Magnitude
		if Speed > 1e-3 and Speed < DescentTarget then
			const SlideTangent = RunDirection - CurrentNormal * RunDirection:Dot(CurrentNormal)
			if SlideTangent.Magnitude > 1e-3 then
				SledPart:ApplyImpulse(SlideTangent.Unit * ((DescentTarget - Speed) * SledPart.AssemblyMass))
			end
		end
	end
	if ClimbFloor > 0 and CurrentNormal:Dot(RunDirection) < -0.25 then
		const Speed = Velocity.Magnitude
		if Speed > 1e-3 and Speed < ClimbFloor then
			SledPart:ApplyImpulse(Velocity.Unit * ((ClimbFloor - Speed) * SledPart.AssemblyMass))
		end
	end
end

--[=[
	Evaluates the five pre-lip takeoff gates and delivers bounded energy top-ups before lip exit.
	@param TargetPlayer Player -- Sliding player.
	@param SledPart BasePart -- Active physics sled part.
	@param RunDirection Vector3 -- Horizontal unit slide heading.
	@param Velocity Vector3 -- Current sled linear velocity.
	@param ForwardSpeed number -- Current along-run forward speed.
	@param SpeedScale number -- Equipped sled speed scale.
	@param SlideGravity number -- Effective gravity for native energy check.
	@param ReferenceGravity number -- Reference gravity for guided energy target.
	@param EntryCapOverride number -- Optional Studio `EntryCap` override.
	@param LateCapOverride number -- Optional Studio `LateCap` override.
	@param IsCalibrating boolean -- True when `Calibrate > 0` disables zone boosts.
	@param TakeoffPlan RideCalibrationHelper.SolvedTakeoffPlan -- Solved zone bounds and kinetic goals.
	@param TrackState BoostTrackState -- Boost and zone-fired tracking state.
	@param GuideState RideFastGuideStepHelper.GuideState -- Fast-sled guide state.
]=]
function RideTakeoffBoostHelper.stepTakeoffZones(
	TargetPlayer: Player,
	SledPart: BasePart,
	RunDirection: Vector3,
	Velocity: Vector3,
	ForwardSpeed: number,
	SpeedScale: number,
	SlideGravity: number,
	ReferenceGravity: number,
	EntryCapOverride: number,
	LateCapOverride: number,
	IsCalibrating: boolean,
	TakeoffPlan: RideCalibrationHelper.SolvedTakeoffPlan,
	TrackState: BoostTrackState,
	GuideState: RideFastGuideStepHelper.GuideState
)
	const LatchFinish = TakeoffPlan.latchFinish
	if
		IsCalibrating
		or RideStoreHelper.RunsAtom()[TargetPlayer] ~= "sliding"
		or (SpeedScale > 1 and (not GuideState.guide or not GuideState.guide.Enabled))
		or (SpeedScale <= 1 and ForwardSpeed <= 20 * math.min(SpeedScale, 1))
		or LatchFinish == nil
	then
		return
	end

	const HalfLen = RideGeometryHelper.halfExtentAlong(SledPart.Size, SledPart.CFrame, RunDirection)
	const CurrentPosDot = SledPart.Position:Dot(RunDirection)
	if CurrentPosDot + HalfLen >= LatchFinish then
		return
	end

	local CurrentVel = Velocity
	local CurrentSpeed = CurrentVel.Magnitude
	if SpeedScale <= 1 and CurrentSpeed <= 1e-3 then
		return
	end

	const BoosterScale = if TrackState.boosterFired then BoosterMath.multiplier(TrackState.boosterCount) else 1
	for ZoneIdx = 1, 5 do
		const Window = TakeoffPlan.zones[ZoneIdx]
		if TrackState.firedZones[ZoneIdx] or Window.lo == nil then
			continue
		end
		const ZoneHi = if ZoneIdx == 5 then LatchFinish - HalfLen - GATE_END_MARGIN else (Window.hi :: number)
		if CurrentPosDot < (Window.lo :: number) or (SpeedScale <= 1 and CurrentPosDot < ZoneHi) then
			continue
		end

		local ExitSample = nil
		if SpeedScale > 1 then
			ExitSample = GuideState.sampleAt(SledPart.Position + RunDirection * (ZoneHi - CurrentPosDot), nil, nil)
			if not ExitSample then
				GuideState.fail("takeoff target surface query failed")
				return
			end
		end

		TrackState.firedZones[ZoneIdx] = true
		const ExistingMask = SledPart:GetAttribute("TakeoffZoneMask")
		const MaskBase = if type(ExistingMask) == "number" then ExistingMask else 0
		SledPart:SetAttribute("TakeoffZoneMask", MaskBase + 2 ^ (ZoneIdx - 1))

		if SpeedScale > 1 and ExitSample then
			const RequestedEnergy = TakeoffPlan.keNeed[ZoneIdx] * BoosterScale * BoosterScale + ReferenceGravity * ExitSample.surfaceY
			GuideState.naturalEnergy = math.max(GuideState.naturalEnergy, RequestedEnergy)
			TrackState.boostCount += 1
			SledPart:SetAttribute("TakeoffBoostCount", TrackState.boostCount)
		elseif SpeedScale <= 1 then
			const CurrentEnergy = 0.5 * CurrentSpeed * CurrentSpeed + SlideGravity * SledPart.Position.Y
			const MissingEnergy = TakeoffPlan.keNeed[ZoneIdx] * BoosterScale * BoosterScale + SlideGravity * SledPart.Position.Y - CurrentEnergy
			if MissingEnergy > 0 then
				const RequestedDv = -CurrentSpeed + math.sqrt(CurrentSpeed * CurrentSpeed + 2 * MissingEnergy)
				if RequestedDv >= GATE_DV_MIN * SpeedScale then
					local Cap = GATE_DV_CAP[ZoneIdx]
					if ZoneIdx == 3 then
						Cap = if EntryCapOverride > 0 then EntryCapOverride elseif TakeoffPlan.geom.entryCap then TakeoffPlan.geom.entryCap else Cap
					elseif ZoneIdx >= 4 and LateCapOverride > 0 then
						Cap = LateCapOverride
					end
					const AppliedDv = math.min(RequestedDv, Cap * BoosterScale * SpeedScale)
					SledPart:ApplyImpulse(CurrentVel.Unit * AppliedDv * SledPart.AssemblyMass)
					if SpeedScale ~= 1 then
						CurrentVel += CurrentVel.Unit * AppliedDv
					end
					TrackState.boostCount += 1
					SledPart:SetAttribute("TakeoffBoostCount", TrackState.boostCount)
				end
			end
		end

		if SpeedScale == 1 then
			break
		end
		CurrentSpeed = CurrentVel.Magnitude
	end
end

--[=[
	Evaluates swept XZ crossing of `Dash Panel1` and applies the owned dash multiplier once per run.
	@param TargetPlayer Player -- Sliding player.
	@param RampModel Model -- Active mega-ramp model.
	@param SledPart BasePart -- Active physics sled part.
	@param RunDirection Vector3 -- Horizontal unit slide heading.
	@param SpeedScale number -- Equipped sled speed scale.
	@param ReferenceGravity number -- Reference gravity for guided energy scaling.
	@param TrackState BoostTrackState -- Boost tracking state.
	@param GuideState RideFastGuideStepHelper.GuideState -- Fast-sled guide state.
]=]
function RideTakeoffBoostHelper.stepDashPanelBoost(
	TargetPlayer: Player,
	RampModel: Model,
	SledPart: BasePart,
	RunDirection: Vector3,
	SpeedScale: number,
	ReferenceGravity: number,
	TrackState: BoostTrackState,
	GuideState: RideFastGuideStepHelper.GuideState
)
	if TrackState.boosterFired or TrackState.boosterCount <= 0 or RideStoreHelper.RunsAtom()[TargetPlayer] ~= "sliding" then
		return
	end

	const PanelModel = RampModel:FindFirstChild("Dash Panel1")
	const PadPart = if PanelModel then PanelModel:FindFirstChild("Dash") else nil
	if PadPart and PadPart:IsA("BasePart") then
		const PadFrame, PadSize = PadPart.CFrame, PadPart.Size
		const FlatRight = PadFrame.RightVector - Vector3.yAxis * PadFrame.RightVector.Y
		const FlatLook = PadFrame.LookVector - Vector3.yAxis * PadFrame.LookVector.Y
		if FlatRight.Magnitude >= 1e-4 and FlatLook.Magnitude >= 1e-4 then
			const UnitRight, UnitLook = FlatRight.Unit, FlatLook.Unit
			const SideAxis = RunDirection:Cross(Vector3.yAxis)
			const MotionSweep: BoosterMath.Sweep = {
				prevX = TrackState.boosterPrev.X,
				prevZ = TrackState.boosterPrev.Z,
				currX = SledPart.Position.X,
				currZ = SledPart.Position.Z,
				runX = RunDirection.X,
				runZ = RunDirection.Z,
				sledHalfWidth = RideGeometryHelper.halfExtentAlong(SledPart.Size, SledPart.CFrame, SideAxis),
			}
			const PadGeom: BoosterMath.Pad = {
				cx = PadFrame.Position.X,
				cz = PadFrame.Position.Z,
				ax = UnitRight.X,
				az = UnitRight.Z,
				halfA = PadSize.X * 0.5,
				bx = UnitLook.X,
				bz = UnitLook.Z,
				halfB = PadSize.Z * 0.5,
				topY = PadFrame.Position.Y + RideGeometryHelper.halfExtentAlong(PadSize, PadFrame, Vector3.yAxis),
			}
			const SledBottomY = SledPart.Position.Y - RideGeometryHelper.halfExtentAlong(SledPart.Size, SledPart.CFrame, Vector3.yAxis)

			if BoosterMath.shouldFire(MotionSweep, PadGeom, SledBottomY, BOOSTER_MAX_GAP) then
				const Mult = BoosterMath.multiplier(TrackState.boosterCount)
				TrackState.boosterFired = true
				SledPart:SetAttribute("BoosterMult", Mult)
				if RunTrace.enabled() then
					RunTrace.write(TargetPlayer, "ride.dash_boost", { count = TrackState.boosterCount, multiplier = Mult })
				end

				if SpeedScale > 1 then
					const CurrentSample = GuideState.sample
					if CurrentSample then
						const RefKinetic = math.max(0, GuideState.naturalEnergy - ReferenceGravity * CurrentSample.surfaceY)
						GuideState.naturalEnergy = RefKinetic * Mult * Mult + ReferenceGravity * CurrentSample.surfaceY
					end
				else
					const CurrentVel = SledPart.AssemblyLinearVelocity
					SledPart:ApplyImpulse(CurrentVel * (Mult - 1) * SledPart.AssemblyMass)
				end
			end
		end
	end
	TrackState.boosterPrev = SledPart.Position
end

return table.freeze(RideTakeoffBoostHelper)
