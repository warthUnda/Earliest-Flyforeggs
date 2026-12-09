--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const UtilitiesFolder = SharedFolder:WaitForChild("Utilities") :: Folder

-- Libraries --
const RunTrace = require(UtilitiesFolder.Flight.Core.RunTrace)
const RideStoreHelper = require(script.Parent:WaitForChild("RideStoreHelper"))
const RideGeometryHelper = require(script.Parent:WaitForChild("RideGeometryHelper"))
const RideContactHelper = require(script.Parent:WaitForChild("RideContactHelper"))
const RideFastGuideQueryHelper = require(script.Parent:WaitForChild("RideFastGuideQueryHelper"))

-- Configs --
export type GuideState = {
	guide: LinearVelocity?,
	guideAttachment: Attachment?,
	guideTarget: Attachment?,
	isolation: Folder?,
	sample: RideFastGuideQueryHelper.GuideSample?,
	naturalEnergy: number,
	startConn: RBXScriptConnection?,
	exited: boolean,
	failed: boolean,
	guideTop: number,
	guideBottom: number,
	guideRadius: number,
	clearanceSize: Vector3,
	normal: Vector3,
	release: () -> (),
	fail: (string) -> (),
	sampleAt: (Vector3, Vector3?, { [Vector3]: RideFastGuideQueryHelper.GuideHit }?) -> RideFastGuideQueryHelper.GuideSample?,
}

-- Tables --
const RideFastGuideInitHelper = {}

-- Functions --
-- ============================================================================
-- 1. FAST-SLED LINEAR-VELOCITY GUIDE & RAMP ISOLATION INITIALIZATION
-- ============================================================================

--[=[
	Initializes the `SlideGuide` plane `LinearVelocity` and ramp collision isolation for `SpeedScale > 1` sleds.
	@param TargetPlayer Player -- Sliding player.
	@param TraceRunId number? -- Run ID captured at launch.
	@param RampModel Model -- Active mega-ramp model.
	@param SledPart BasePart -- Active physics sled part.
	@param RunDirection Vector3 -- Horizontal unit slide heading.
	@param SpeedScale number -- Equipped sled speed scale multiplier.
	@param InitialNormal Vector3 -- Initial sampled contact normal.
	@param ProbeTopY number? -- World-Y top of `StartPlatform`.
	@param LatchFinish number? -- Lip finish projection along `RunDirection`.
	@param SlideGravity number -- Effective gravity for guide max-force sizing.
	@param ReferenceGravity number -- Reference gravity including downforce gain.
	@param RailRig RideContactHelper.RailRig -- Active alignment constraint rig.
	@param ParamsBundle RideContactHelper.RailParamsBundle -- Configured query filters.
	@param OnReturnToStation (Player, number, number?) -> boolean -- Station recovery callback on guide failure.
	@param IsReleased () -> boolean -- Predicate returning true once rider has detached.
	@return GuideState -- Mutable fast-guide controller state.
]=]
function RideFastGuideInitHelper.createFastGuide(
	TargetPlayer: Player,
	TraceRunId: number?,
	RampModel: Model,
	SledPart: BasePart,
	RunDirection: Vector3,
	SpeedScale: number,
	InitialNormal: Vector3,
	ProbeTopY: number?,
	LatchFinish: number?,
	SlideGravity: number,
	ReferenceGravity: number,
	RailRig: RideContactHelper.RailRig,
	ParamsBundle: RideContactHelper.RailParamsBundle,
	OnReturnToStation: (Player, number, number?) -> boolean,
	IsReleased: () -> boolean
): GuideState
	const State: GuideState = {
		guide = nil,
		guideAttachment = nil,
		guideTarget = nil,
		isolation = nil,
		sample = nil,
		naturalEnergy = 0,
		startConn = nil,
		exited = false,
		failed = false,
		guideTop = (ProbeTopY or SledPart.Position.Y) + RideContactHelper.RUNNER_CLEARANCE,
		guideBottom = SledPart.Position.Y - RideContactHelper.CONTACT_REACH,
		guideRadius = SledPart.Size.Y * 0.5,
		clearanceSize = SledPart.Size + Vector3.one * 0.1,
		normal = InitialNormal,
		release = function() end,
		fail = function(_Reason: string) end,
		sampleAt = function(_Pos: Vector3)
			return nil
		end,
	}

	State.release = function()
		if State.startConn then
			State.startConn:Disconnect()
			State.startConn = nil
		end
		if State.guide then
			State.guide:Destroy()
			State.guide = nil
		end
		if State.guideAttachment then
			State.guideAttachment:Destroy()
			State.guideAttachment = nil
		end
		if State.guideTarget then
			State.guideTarget:Destroy()
			State.guideTarget = nil
		end
		if State.isolation then
			State.isolation:Destroy()
			State.isolation = nil
		end
	end

	State.fail = function(Reason: string)
		if State.failed then
			return
		end
		State.failed = true
		if State.guide then
			State.guide.Enabled = false
		end
		if RunTrace.enabled() then
			RunTrace.write(TargetPlayer, "ride.guide.failed", { reason = Reason, position = SledPart.Position })
		end
		task.defer(function()
			if TraceRunId ~= nil and RideStoreHelper.RunIds[TargetPlayer] == TraceRunId then
				OnReturnToStation(TargetPlayer, TraceRunId, nil)
			end
		end)
	end

	State.sampleAt = function(
		QueryPos: Vector3,
		ClearanceNormal: Vector3?,
		Cache: { [Vector3]: RideFastGuideQueryHelper.GuideHit }?
	): RideFastGuideQueryHelper.GuideSample?
		return RideFastGuideQueryHelper.sampleGuide({
			player = TargetPlayer,
			sled = SledPart,
			run = RunDirection,
			attachmentOffset = RailRig.attachment.Position,
			alignFallbackFrame = RailRig.align.CFrame,
			defaultNormal = State.normal,
			guideTop = State.guideTop,
			guideBottom = State.guideBottom,
			guideRadius = State.guideRadius,
			clearanceSize = State.clearanceSize,
			latchFinish = LatchFinish,
			paramsBundle = ParamsBundle,
		}, QueryPos, ClearanceNormal, Cache)
	end

	if SpeedScale <= 1 then
		return State
	end

	const GeneratedFolder = RampModel:FindFirstChild("Generated")
	const StartPlatform = RampModel:FindFirstChild(RideGeometryHelper.START_PLATFORM_NAME)
	const IsolationFolder = Instance.new("Folder")
	IsolationFolder.Name, IsolationFolder.Parent = "SlideRampIsolation", SledPart
	State.isolation = IsolationFolder

	const RampParts: { Instance } = if GeneratedFolder then GeneratedFolder:GetDescendants() else {}
	if StartPlatform then
		table.insert(RampParts, StartPlatform)
	end
	for _, PartCandidate: Instance in ipairs(RampParts) do
		if PartCandidate:IsA("BasePart") and PartCandidate.CanCollide then
			const Pair = Instance.new("NoCollisionConstraint")
			Pair.Enabled, Pair.Part0, Pair.Part1, Pair.Parent = false, SledPart, PartCandidate, IsolationFolder
			const HalfExtentY = RideGeometryHelper.halfExtentAlong(PartCandidate.Size, PartCandidate.CFrame, Vector3.yAxis)
			State.guideTop = math.max(State.guideTop, PartCandidate.Position.Y + HalfExtentY + RideContactHelper.RUNNER_CLEARANCE)
			State.guideBottom = math.min(State.guideBottom, PartCandidate.Position.Y - HalfExtentY - RideContactHelper.CONTACT_REACH)
		end
	end

	const GuideAnchor = Instance.new("Attachment")
	GuideAnchor.Name, GuideAnchor.Position, GuideAnchor.Parent = "SlideGuideAttachment", RailRig.attachment.Position, SledPart
	State.guideAttachment = GuideAnchor

	local TargetAttachment: Attachment? = nil
	if StartPlatform and StartPlatform:IsA("BasePart") and StartPlatform.Anchored then
		const CreatedTarget = Instance.new("Attachment")
		CreatedTarget.Name, CreatedTarget.Parent = "SlideGuideTarget", StartPlatform
		TargetAttachment, State.guideTarget = CreatedTarget, CreatedTarget
	end

	const GuideVelocity = Instance.new("LinearVelocity")
	GuideVelocity.Name, GuideVelocity.Enabled = "SlideGuide", false
	GuideVelocity.Attachment0, GuideVelocity.Attachment1 = GuideAnchor, TargetAttachment
	GuideVelocity.RelativeTo = Enum.ActuatorRelativeTo.World
	GuideVelocity.VelocityConstraintMode = Enum.VelocityConstraintMode.Plane
	GuideVelocity.ForceLimitsEnabled, GuideVelocity.ForceLimitMode = true, Enum.ForceLimitMode.PerAxis
	const MaxForce = SledPart:GetMass() * SlideGravity * 100
	GuideVelocity.MaxForce, GuideVelocity.MaxPlanarAxesForce = MaxForce, Vector2.new(MaxForce, MaxForce)
	GuideVelocity.Parent = GuideAnchor
	State.guide = GuideVelocity

	State.sample = State.sampleAt(SledPart.Position, State.normal, nil)
	if not TargetAttachment then
		State.fail("anchored guide reference unavailable")
		return State
	end
	if not State.sample then
		State.fail("initial surface query failed")
		return State
	end

	State.startConn = RunService.PostSimulation:Once(function()
		State.startConn = nil
		if IsReleased() or State.failed or RideStoreHelper.RunIds[TargetPlayer] ~= TraceRunId then
			return
		end
		const LaunchSample = State.sampleAt(SledPart.Position, State.normal, nil)
		if not LaunchSample then
			State.fail("launch surface query failed")
			return
		end
		State.sample = LaunchSample
		const LaunchSpeed = SledPart.AssemblyLinearVelocity.Magnitude
		State.naturalEnergy = 0.5 * LaunchSpeed * LaunchSpeed + ReferenceGravity * LaunchSample.surfaceY
		State.normal = LaunchSample.normal

		RailRig.align.CFrame = RideContactHelper.goalCFrame(RailRig.align.CFrame, State.normal, RunDirection, SledPart.Position, nil, nil)
		RailRig.align.Enabled = true

		const PositionedGoal = RideContactHelper.goalCFrame(
			RailRig.align.CFrame,
			State.normal,
			RunDirection,
			SledPart.Position,
			LaunchSample.normal,
			LaunchSample.position
		)
		const TargetWorldPos = LaunchSample.position + PositionedGoal:VectorToWorldSpace(GuideAnchor.Position)
		TargetAttachment.WorldCFrame = CFrame.fromMatrix(
			TargetWorldPos,
			LaunchSample.tangent,
			LaunchSample.normal,
			LaunchSample.tangent:Cross(LaunchSample.normal)
		)
		GuideVelocity.PrimaryTangentAxis, GuideVelocity.SecondaryTangentAxis = LaunchSample.tangent, LaunchSample.normal
		GuideVelocity.PlaneVelocity, GuideVelocity.Enabled = Vector2.new(LaunchSpeed, 0), true

		for _, Child: Instance in ipairs(IsolationFolder:GetChildren()) do
			if Child:IsA("NoCollisionConstraint") then
				Child.Enabled = true
			end
		end
	end)

	return State
end

return table.freeze(RideFastGuideInitHelper)
