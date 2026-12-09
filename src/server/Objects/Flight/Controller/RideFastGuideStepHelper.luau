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

-- Libraries --
const RunTrace = require(UtilitiesFolder.Flight.Core.RunTrace)
const BoosterMath = require(CoreFolder:WaitForChild("BoosterMath"))
const RideGeometryHelper = require(script.Parent:WaitForChild("RideGeometryHelper"))
const RideContactHelper = require(script.Parent:WaitForChild("RideContactHelper"))
const RideFastGuideQueryHelper = require(script.Parent:WaitForChild("RideFastGuideQueryHelper"))
const RideFastGuideInitHelper = require(script.Parent:WaitForChild("RideFastGuideInitHelper"))

-- Configs --
const FAST_SLED_ASSIST_GRAVITY = 2

export type GuideState = RideFastGuideInitHelper.GuideState

-- Tables --
const RideFastGuideStepHelper = {
	createFastGuide = RideFastGuideInitHelper.createFastGuide,
}

-- Functions --
-- ============================================================================
-- 1. PRE-SIMULATION CURVATURE PREVIEW & SWEPT HULL CLEARANCE SOLVER
-- ============================================================================

--[=[
	Steps the fast-sled plane guide during `PreSimulation`, forecasting curvature, hull clearance, and energy assist.
	@param DeltaTimeSim number -- Simulation step delta time.
	@param TargetPlayer Player -- Sliding player.
	@param State GuideState -- Active fast-guide state.
	@param RampModel Model -- Active mega-ramp model.
	@param SledPart BasePart -- Active physics sled part.
	@param RunDirection Vector3 -- Horizontal unit slide heading.
	@param EdgePos Vector3? -- Downhill start platform edge.
	@param SpeedScale number -- Equipped sled speed scale.
	@param LengthScale number -- Lip length target gain multiplier.
	@param ReferenceGravity number -- Reference gravity including downforce gain.
	@param LatchFinish number? -- Lip finish projection along `RunDirection`.
	@param LipTipY number? -- World-Y tip of the ramp lip.
	@param IsLatched boolean -- Whether takeoff has already latched.
	@param BoosterFired boolean -- Whether `Dash Panel1` boost has fired.
	@param BoosterCount number -- Earned dash panel count (`0..3`).
	@param EntryZoneFired boolean -- Whether takeoff zone 3 has fired.
	@param RailRig RideContactHelper.RailRig -- Active alignment constraint rig.
]=]
function RideFastGuideStepHelper.stepPreSimulation(
	DeltaTimeSim: number,
	TargetPlayer: Player,
	State: GuideState,
	RampModel: Model,
	SledPart: BasePart,
	RunDirection: Vector3,
	EdgePos: Vector3?,
	SpeedScale: number,
	LengthScale: number,
	ReferenceGravity: number,
	LatchFinish: number?,
	LipTipY: number?,
	IsLatched: boolean,
	BoosterFired: boolean,
	BoosterCount: number,
	EntryZoneFired: boolean,
	RailRig: RideContactHelper.RailRig
)
	if State.failed or DeltaTimeSim <= 0 then
		return
	end

	const GuideVel, GuideAnchor, GuideTarget, PreviousSample = State.guide, State.guideAttachment, State.guideTarget, State.sample
	if not IsLatched and not State.exited and GuideVel and GuideVel.Enabled and GuideAnchor and GuideTarget and PreviousSample then
		const BodyBottomY = SledPart.Position.Y - RideGeometryHelper.halfExtentAlong(SledPart.Size, SledPart.CFrame, Vector3.yAxis)
		const NoseAlongRun = SledPart.Position:Dot(RunDirection)
			+ RideGeometryHelper.halfExtentAlong(SledPart.Size, SledPart.CFrame, RunDirection)
		if LatchFinish and NoseAlongRun >= LatchFinish and (not LipTipY or BodyBottomY >= LipTipY) then
			GuideVel.Enabled = false
			State.exited = true
			if RunTrace.enabled() then
				RunTrace.write(TargetPlayer, "ride.guide.exited", {
					position = SledPart.Position,
					bodyBottom = BodyBottomY,
					lipTipY = LipTipY,
					velocity = SledPart.AssemblyLinearVelocity,
					targetPosition = PreviousSample.position,
				})
			end
		else
			const Gravity = Workspace.Gravity
			const SphereCache = {} :: { [Vector3]: RideFastGuideQueryHelper.GuideHit }
			const CurrentSample = State.sampleAt(SledPart.Position, nil, SphereCache)
			if not CurrentSample then
				State.fail("surface query failed")
				return
			end

			local GuideSpeed = GuideVel.PlaneVelocity.X
			const KineticSq = GuideSpeed * GuideSpeed + 2 * Gravity * (PreviousSample.surfaceY - CurrentSample.surfaceY)
			if KineticSq < 0 then
				State.fail("insufficient climb energy")
				return
			end

			const WorkedSpeed = math.sqrt(KineticSq)
			const NaturalSpeed = math.sqrt(2 * math.max(0, State.naturalEnergy - ReferenceGravity * CurrentSample.surfaceY))
			const AssistTargetSpeed = NaturalSpeed * SpeedScale
			const AssistDashScale = if BoosterFired then BoosterMath.multiplier(BoosterCount) else 1
			const RewardFactor = LengthScale * AssistDashScale
			const AssistRewardRate = if BoosterFired or EntryZoneFired then RewardFactor * RewardFactor else 1
			const AssistLimit = Gravity * FAST_SLED_ASSIST_GRAVITY * SpeedScale * AssistRewardRate
			const StartPlatform = RampModel:FindFirstChild(RideGeometryHelper.START_PLATFORM_NAME)
			const IsOnRamp = CurrentSample.hits[2].Instance ~= StartPlatform
			const AssistDelta = if IsOnRamp
				then math.min(math.max(0, AssistTargetSpeed - WorkedSpeed), AssistLimit * DeltaTimeSim)
				else 0

			GuideSpeed = WorkedSpeed + AssistDelta
			State.sample = CurrentSample

			const CurrentAlongRun = SledPart.Position:Dot(RunDirection)
			const RemainingToLip = if LatchFinish then math.max(0, LatchFinish - CurrentAlongRun - 0.1) else math.huge
			local Advance = math.min(
				math.max(0, SledPart.AssemblyLinearVelocity:Dot(RunDirection), GuideSpeed) * DeltaTimeSim,
				RemainingToLip
			)

			local BestPreview: RideFastGuideQueryHelper.GuidePreview? = nil
			for _ = 1, 3 do
				const Forecast = State.sampleAt(SledPart.Position + RunDirection * Advance, nil, SphereCache)
				if not Forecast then
					if BestPreview then
						break
					end
					State.fail("forecast surface query failed")
					return
				end

				const ChordDeltaVec = RunDirection * Advance + Vector3.yAxis * (Forecast.surfaceY - CurrentSample.surfaceY)
				const StepTangent = if CurrentSample.hits[2].Instance == StartPlatform
						or Forecast.hits[2].Instance == StartPlatform
						or (LatchFinish and CurrentAlongRun + Advance + SledPart.Size.Z * 0.5 >= LatchFinish)
					then Forecast.tangent
					elseif Advance > 1e-3 then ChordDeltaVec.Unit
					else CurrentSample.tangent
				const StepNormal = RunDirection:Cross(Vector3.yAxis):Cross(StepTangent).Unit

				const SweptSamples = {} :: { RideFastGuideQueryHelper.GuideSample }
				local PlaneOffset = -math.huge
				local IsSweptValid = true
				for _, Fraction: number in ipairs({ 0, 0.5, 1 }) do
					const EnvelopeSample = State.sampleAt(SledPart.Position + RunDirection * (Advance * Fraction), StepNormal, SphereCache)
					if not EnvelopeSample then
						IsSweptValid = false
						break
					end
					PlaneOffset = math.max(PlaneOffset, EnvelopeSample.clearanceOffset)
					table.insert(SweptSamples, EnvelopeSample)
				end
				if not IsSweptValid then
					if BestPreview then
						break
					end
					State.fail("swept clearance query failed")
					return
				end

				local NormalError = PlaneOffset - SledPart.AssemblyCenterOfMass:Dot(StepNormal)
				if NormalError < 0 then
					const GravitySettle = SledPart.AssemblyLinearVelocity:Dot(StepNormal) * DeltaTimeSim
						- Gravity * StepNormal.Y * DeltaTimeSim * DeltaTimeSim
					NormalError = math.max(NormalError, math.min(0, GravitySettle))
				end

				const StepDisplacement = StepTangent * (GuideSpeed * DeltaTimeSim) + StepNormal * NormalError
				const CommandedAdvance = math.max(0, StepDisplacement:Dot(RunDirection))
				if CommandedAdvance <= Advance + 1e-4 or Advance >= RemainingToLip then
					BestPreview = {
						advance = Advance,
						forecast = Forecast,
						tangent = StepTangent,
						normal = StepNormal,
						swept = SweptSamples,
						planeOffset = PlaneOffset,
						normalError = NormalError,
					}
					if Advance >= RemainingToLip then
						break
					end
					Advance = math.min(Advance, CommandedAdvance)
				elseif BestPreview then
					Advance = (Advance + BestPreview.advance) * 0.5
				else
					Advance = math.min(math.max(Advance, GuideSpeed * DeltaTimeSim + math.abs(NormalError)), RemainingToLip)
				end
			end

			if not BestPreview then
				State.fail("command preview did not converge")
				return
			end

			State.normal = BestPreview.normal
			const TravelDist = (CurrentSample.position - PreviousSample.position).Magnitude
			const Curvature = if TravelDist > 1e-3 then (CurrentSample.tangent - PreviousSample.tangent).Magnitude / TravelDist else 0
			const RequiredForce = SledPart.AssemblyMass
				* (2 * Gravity + GuideSpeed * GuideSpeed * Curvature + GuideSpeed * RailRig.align.Responsiveness)
			GuideVel.MaxForce = RequiredForce
			GuideVel.MaxPlanarAxesForce = Vector2.new(RequiredForce, RequiredForce)

			const LastSwept = BestPreview.swept[#BestPreview.swept]
			const EndGoalFrame = RideContactHelper.goalCFrame(
				RailRig.align.CFrame,
				State.normal,
				RunDirection,
				SledPart.Position,
				State.normal,
				LastSwept.position
			)
			local TargetWorldPos = LastSwept.position + EndGoalFrame:VectorToWorldSpace(GuideAnchor.Position)
			TargetWorldPos += State.normal * (BestPreview.planeOffset - TargetWorldPos:Dot(State.normal))

			GuideTarget.WorldCFrame = CFrame.fromMatrix(
				TargetWorldPos,
				BestPreview.tangent,
				State.normal,
				BestPreview.tangent:Cross(State.normal)
			)
			GuideVel.PrimaryTangentAxis, GuideVel.SecondaryTangentAxis = BestPreview.tangent, State.normal
			GuideVel.PlaneVelocity = Vector2.new(GuideSpeed, BestPreview.normalError / DeltaTimeSim)
		end
	end

	RailRig.align.CFrame = RideContactHelper.goalCFrame(RailRig.align.CFrame, State.normal, RunDirection, SledPart.Position, nil, nil)
	if not RailRig.align.Enabled and (not EdgePos or (SledPart.Position - EdgePos):Dot(RunDirection) > 0) then
		RailRig.align.Enabled = true
	end
end

return table.freeze(RideFastGuideStepHelper)
