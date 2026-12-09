--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const UtilitiesFolder = SharedFolder:WaitForChild("Utilities") :: Folder

-- Libraries --
const RunTrace = require(UtilitiesFolder.Flight.Core.RunTrace)
const RideGeometryHelper = require(script.Parent:WaitForChild("RideGeometryHelper"))
const RideContactHelper = require(script.Parent:WaitForChild("RideContactHelper"))
const RideFastGuideTraceHelper = require(script.Parent:WaitForChild("RideFastGuideTraceHelper"))

-- Configs --
export type GuideHit = {
	Instance: Instance,
	Position: Vector3,
	Normal: Vector3,
	Distance: number,
	ReportedPosition: Vector3?,
}

export type GuideSample = {
	position: Vector3,
	clearanceOffset: number,
	surfaceY: number,
	normal: Vector3,
	tangent: Vector3,
	hits: { GuideHit },
	origins: { center: Vector3, front: Vector3, rear: Vector3 }?,
	clearanceCasts: { { frame: CFrame, direction: Vector3, distance: number } }?,
}

export type GuidePreview = {
	advance: number,
	forecast: GuideSample,
	tangent: Vector3,
	normal: Vector3,
	swept: { GuideSample },
	planeOffset: number,
	normalError: number,
}

export type QueryContext = {
	player: Player,
	sled: BasePart,
	run: Vector3,
	attachmentOffset: Vector3,
	alignFallbackFrame: CFrame,
	defaultNormal: Vector3,
	guideTop: number,
	guideBottom: number,
	guideRadius: number,
	clearanceSize: Vector3,
	latchFinish: number?,
	paramsBundle: RideContactHelper.RailParamsBundle,
}

-- Tables --
const RideFastGuideQueryHelper = {}

-- Functions --
-- ============================================================================
-- 1. SPHERECAST RUNNER SUPPORT & HULL BLOCKCAST CLEARANCE QUERIES
-- ============================================================================

const function SampleSphereSupport(
	Origin: Vector3,
	Direction: Vector3,
	GuideRadius: number,
	ContactParams: RaycastParams,
	Cache: { [Vector3]: GuideHit }?
): GuideHit?
	if Cache and Cache[Origin] then
		return Cache[Origin]
	end
	const HitResult = Workspace:Spherecast(Origin, GuideRadius, Direction, ContactParams)
	if not HitResult then
		return nil
	end
	const Support: GuideHit = {
		Instance = HitResult.Instance,
		Position = Origin + Direction.Unit * HitResult.Distance - HitResult.Normal.Unit * GuideRadius,
		Normal = HitResult.Normal,
		Distance = HitResult.Distance,
		ReportedPosition = HitResult.Position,
	}
	if Cache then
		Cache[Origin] = Support
	end
	return Support
end

--[=[
	Samples runner Spherecasts and optional full-hull Blockcast clearance at `Position` for fast-sled guiding.
	@param Context QueryContext -- Fast-guide query geometry and filter context.
	@param Position Vector3 -- World-space query point along the ramp.
	@param ClearanceNormal Vector3? -- Optional plane normal for full-hull Blockcast clearance measurement.
	@param SphereCache { [Vector3]: GuideHit }? -- Optional per-step Spherecast memoization table.
	@return GuideSample? -- Sampled surface normal, tangent, elevation, and hull clearance, or nil on query miss.
]=]
function RideFastGuideQueryHelper.sampleGuide(
	Context: QueryContext,
	Position: Vector3,
	ClearanceNormal: Vector3?,
	SphereCache: { [Vector3]: GuideHit }?
): GuideSample?
	const SledPart, RunDir = Context.sled, Context.run
	const HalfLen = SledPart.Size.Z * 0.5
	const AbovePos = Vector3.new(Position.X, Context.guideTop, Position.Z)
	const LatchFinish, PosDot = Context.latchFinish, Position:Dot(RunDir)
	const CenterOrigin = if LatchFinish and PosDot > LatchFinish then AbovePos - RunDir * (PosDot - LatchFinish) else AbovePos
	const DownVec = Vector3.new(0, Context.guideBottom - Context.guideTop, 0)
	const FrontOrigin, RearOrigin = AbovePos + RunDir * HalfLen, AbovePos - RunDir * HalfLen

	const ContactParams = Context.paramsBundle.contactParams
	const FrontHit = SampleSphereSupport(FrontOrigin, DownVec, Context.guideRadius, ContactParams, SphereCache)
	const CenterHit = SampleSphereSupport(CenterOrigin, DownVec, Context.guideRadius, ContactParams, SphereCache)
	const RearHit = SampleSphereSupport(RearOrigin, DownVec, Context.guideRadius, ContactParams, SphereCache)

	const function ReportFail(Reason: string, Across: Vector3?, BoxFrame: CFrame?, BoxDir: Vector3?)
		RideFastGuideTraceHelper.writeQueryFailed(
			Context.player,
			ContactParams,
			Context.guideTop,
			Context.guideRadius,
			Context.clearanceSize,
			RunDir,
			LatchFinish,
			Position,
			CenterOrigin,
			FrontOrigin,
			RearOrigin,
			DownVec,
			FrontHit,
			CenterHit,
			RearHit,
			Reason,
			Across,
			BoxFrame,
			BoxDir
		)
	end

	if not CenterHit or not RearHit then
		ReportFail("center_or_rear_missing", nil, nil, nil)
		return nil
	end
	if not FrontHit and (not LatchFinish or PosDot + HalfLen < LatchFinish) then
		ReportFail("front_missing_before_tip", nil, nil, nil)
		return nil
	end

	const ChordLeadPos = if FrontHit then FrontHit.Position else CenterHit.Position
	const AcrossVec = ChordLeadPos - RearHit.Position
	if AcrossVec.Magnitude < 1e-3 or AcrossVec:Dot(RunDir) <= 0 then
		ReportFail("degenerate_chord", AcrossVec, nil, nil)
		return nil
	end

	const SupportNormal = RunDir:Cross(Vector3.yAxis):Cross(AcrossVec.Unit)
	const SurfaceTangent = (RunDir - SupportNormal * RunDir:Dot(SupportNormal)).Unit
	const ActiveNormal = ClearanceNormal or SupportNormal
	const GoalAttitude = RideContactHelper.goalCFrame(
		Context.alignFallbackFrame,
		Context.defaultNormal,
		RunDir,
		SledPart.Position,
		ActiveNormal,
		Position
	)

	const RecordedHits = { CenterHit, RearHit } :: { GuideHit }
	if FrontHit then
		table.insert(RecordedHits, FrontHit)
	end

	local ClearanceY = if ClearanceNormal then -math.huge else Position.Y
	local ClearanceOffset = -math.huge
	const ClearanceCasts = if RunTrace.enabled() then ({} :: { { frame: CFrame, direction: Vector3, distance: number } }) else nil
	const Attitudes = if ClearanceNormal then { GoalAttitude, SledPart.CFrame } else ({} :: { CFrame })
	const ClearanceSize = Context.clearanceSize

	for _, Attitude: CFrame in ipairs(Attitudes) do
		const HalfY = RideGeometryHelper.halfExtentAlong(ClearanceSize, Attitude, Vector3.yAxis)
		const OriginY = Context.guideTop + HalfY + 0.05
		const CastFrame = CFrame.new(Position.X, OriginY, Position.Z) * Attitude.Rotation
		local CastDir = Vector3.yAxis * (Context.guideBottom - OriginY)
		local BlockHit = Workspace:Blockcast(CastFrame, ClearanceSize, CastDir, Context.paramsBundle.clearanceParams)

		if not BlockHit then
			const FrontY = if FrontHit then FrontHit.Position.Y else math.huge
			const MinSupportY = math.min(CenterHit.Position.Y, RearHit.Position.Y, FrontY)
			const BottomY = MinSupportY - HalfY - 0.05
			CastDir = Vector3.yAxis * (BottomY - OriginY)
			const BoxBounds = Vector3.new(
				2 * RideGeometryHelper.halfExtentAlong(ClearanceSize, Attitude, Vector3.xAxis),
				2 * HalfY + OriginY - BottomY,
				2 * RideGeometryHelper.halfExtentAlong(ClearanceSize, Attitude, Vector3.zAxis)
			) + Vector3.one * 0.01
			const MidFrame = CFrame.new(Position.X, (OriginY + BottomY) * 0.5, Position.Z)
			const Candidates = Workspace:GetPartBoundsInBox(MidFrame, BoxBounds, Context.paramsBundle.clearanceOverlap)
			table.insert(Candidates, Workspace.Terrain :: any)

			const ProbeParams = Context.paramsBundle.clearanceProbe
			for _, Candidate in ipairs(Candidates) do
				ProbeParams.FilterDescendantsInstances = { Candidate }
				const CandidateHit = Workspace:Blockcast(CastFrame, ClearanceSize, CastDir, ProbeParams)
				if CandidateHit and (not BlockHit or CandidateHit.Distance < BlockHit.Distance) then
					BlockHit = CandidateHit
				end
			end
		end

		if not BlockHit then
			ReportFail("box_clearance_missing", AcrossVec, CastFrame, CastDir)
			return nil
		end

		const RootY = OriginY - BlockHit.Distance + 0.05
		const WorldComPoint = Vector3.new(Position.X, RootY, Position.Z) + Attitude:VectorToWorldSpace(Context.attachmentOffset)
		ClearanceY = math.max(ClearanceY, RootY)
		ClearanceOffset = math.max(ClearanceOffset, WorldComPoint:Dot(ActiveNormal))
		table.insert(RecordedHits, {
			Instance = BlockHit.Instance,
			Position = BlockHit.Position,
			Normal = BlockHit.Normal,
			Distance = BlockHit.Distance,
		})
		if ClearanceCasts then
			table.insert(ClearanceCasts, { frame = CastFrame, direction = CastDir, distance = BlockHit.Distance })
		end
	end

	return {
		position = Vector3.new(Position.X, ClearanceY, Position.Z),
		clearanceOffset = ClearanceOffset,
		surfaceY = CenterHit.Position.Y,
		normal = SupportNormal,
		tangent = SurfaceTangent,
		hits = RecordedHits,
		origins = if RunTrace.enabled() then { center = CenterOrigin, front = FrontOrigin, rear = RearOrigin } else nil,
		clearanceCasts = ClearanceCasts,
	}
end

return table.freeze(RideFastGuideQueryHelper)
