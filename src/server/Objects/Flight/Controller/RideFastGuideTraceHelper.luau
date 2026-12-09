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

-- Tables --
const RideFastGuideTraceHelper = {}

-- Functions --
-- ============================================================================
-- 1. FAST-SLED GUIDE DIAGNOSTIC TRACE RECORDING
-- ============================================================================

--[=[
	Emits diagnostic `ride.guide.query_failed` trace snapshots when RunTrace is active.
	@param TargetPlayer Player -- Sliding player.
	@param ContactParams RaycastParams -- Ground raycast parameters.
	@param GuideTop number -- Top probe world-Y altitude.
	@param GuideRadius number -- Runner spherecast radius.
	@param ClearanceSize Vector3 -- Hull clearance box dimensions.
	@param RunDir Vector3 -- Horizontal unit slide heading.
	@param LatchFinish number? -- Lip finish projection.
	@param Position Vector3 -- Queried world position.
	@param CenterOrigin Vector3 -- Center spherecast origin.
	@param FrontOrigin Vector3 -- Front spherecast origin.
	@param RearOrigin Vector3 -- Rear spherecast origin.
	@param DownVec Vector3 -- Downward cast vector.
	@param FrontHit any -- Optional front spherecast hit.
	@param CenterHit any -- Optional center spherecast hit.
	@param RearHit any -- Optional rear spherecast hit.
	@param Reason string -- Failure code.
	@param Across Vector3? -- Optional chord vector.
	@param BoxFrame CFrame? -- Optional failed Blockcast origin frame.
	@param BoxDirection Vector3? -- Optional failed Blockcast direction.
]=]
function RideFastGuideTraceHelper.writeQueryFailed(
	TargetPlayer: Player,
	ContactParams: RaycastParams,
	GuideTop: number,
	GuideRadius: number,
	ClearanceSize: Vector3,
	RunDir: Vector3,
	LatchFinish: number?,
	Position: Vector3,
	CenterOrigin: Vector3,
	FrontOrigin: Vector3,
	RearOrigin: Vector3,
	DownVec: Vector3,
	FrontHit: any,
	CenterHit: any,
	RearHit: any,
	Reason: string,
	Across: Vector3?,
	BoxFrame: CFrame?,
	BoxDirection: Vector3?
)
	if not RunTrace.enabled() then
		return
	end
	const LocalOrigin = Position + Vector3.yAxis * 100
	const LocalDirection = -Vector3.yAxis * 300
	const GlobalRayHit = Workspace:Raycast(Vector3.new(Position.X, GuideTop, Position.Z), DownVec, ContactParams)
	const LocalRayHit = Workspace:Raycast(LocalOrigin, LocalDirection, ContactParams)

	const Results = {} :: { [string]: any }
	for _, Probe in ipairs({
		{ name = "front", hit = FrontHit, reported = if FrontHit then FrontHit.ReportedPosition else nil },
		{ name = "center", hit = CenterHit, reported = if CenterHit then CenterHit.ReportedPosition else nil },
		{ name = "rear", hit = RearHit, reported = if RearHit then RearHit.ReportedPosition else nil },
		{ name = "globalRay", hit = GlobalRayHit, reported = nil },
		{ name = "localRay", hit = LocalRayHit, reported = nil },
	}) do
		const HitObj = Probe.hit
		Results[Probe.name] = if HitObj
			then {
				instance = HitObj.Instance,
				position = HitObj.Position,
				reportedPosition = Probe.reported,
				normal = HitObj.Normal,
				distance = HitObj.Distance,
			}
			else "missing"
	end

	RunTrace.write(TargetPlayer, "ride.guide.query_failed", {
		reason = Reason,
		position = Position,
		origins = { center = CenterOrigin, front = FrontOrigin, rear = RearOrigin },
		direction = DownVec,
		localRayOrigin = LocalOrigin,
		localRayDirection = LocalDirection,
		radius = GuideRadius,
		results = Results,
		across = Across,
		forwardSpan = if Across then Across:Dot(RunDir) else nil,
		latchFinish = LatchFinish,
		boxFrame = BoxFrame,
		boxDirection = BoxDirection,
		boxSize = if BoxFrame then ClearanceSize else nil,
	})
end

return table.freeze(RideFastGuideTraceHelper)
