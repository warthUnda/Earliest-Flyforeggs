--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const LocalPlayer = Players.LocalPlayer :: Player

-- Libraries --
const NestGuidanceGeometryHelper = require(script.Parent.NestGuidanceGeometryHelper)

-- Configs --
const RAYS_PER_SLICE = 48
const OUTLINE_PARTS_PER_SLICE = 32
const OUTLINE_SLICE_SECONDS = 0.002
const CONTOUR_SAMPLE_COUNT = 96
const DEFAULT_PREVIEW_RADIUS = 450
const GLOW_BLUE = Color3.fromRGB(90, 210, 255)
const SURFACE_LIFT = Vector3.new(0, 0.75, 0)

type GlowLayer = {
	width: number,
	alpha: number,
}

const GLOW_LAYERS: { GlowLayer } = {
	{ width = 0.65, alpha = 0.78 },
	{ width = 0.22, alpha = 0.08 },
}

-- Tables --
const NestGuidanceContourHelper = {}

-- Functions --
-- ============================================================================
-- 1. NEST CAPTURE CONTOUR SAMPLING & OUTLINE MESHING
-- ============================================================================

--[=[
	Checks whether a guide build revision remains current and within preparation range.
	@param NestModel Model -- Target SpawnedNests child model.
	@param GuideEntry NestGuidanceGeometryHelper.Guide -- Guide state being built.
	@param BuildRevision number -- Revision snapshot at build start.
	@param VisibleGuides { [Model]: NestGuidanceGeometryHelper.Guide } -- Active nest guide map.
	@param IsStopped () -> boolean -- Lifecycle stop predicate.
	@return boolean -- True when the build is still valid to continue and publish.
]=]
function NestGuidanceContourHelper.IsCurrent(
	NestModel: Model,
	GuideEntry: NestGuidanceGeometryHelper.Guide,
	BuildRevision: number,
	VisibleGuides: { [Model]: NestGuidanceGeometryHelper.Guide },
	IsStopped: () -> boolean
): boolean
	if IsStopped() or VisibleGuides[NestModel] ~= GuideEntry or GuideEntry.revision ~= BuildRevision then
		return false
	end
	const NestsFolder = Workspace:FindFirstChild("SpawnedNests")
	const Character = LocalPlayer.Character
	const Root = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
	if
		not NestsFolder
		or NestModel.Parent ~= NestsFolder
		or NestModel:GetAttribute("Claimed") == true
		or NestModel:GetAttribute("Reserved") == true
		or NestModel:GetAttribute("CaptureCenter") ~= GuideEntry.center
		or not Root
		or not Root:IsA("BasePart")
	then
		return false
	end
	const PreviewAttr = NestsFolder:GetAttribute("PreviewRadius")
	const PreviewRadius = if type(PreviewAttr) == "number" then PreviewAttr else DEFAULT_PREVIEW_RADIUS
	const MaxRadius = NestGuidanceGeometryHelper.PreparationRadius(Root, PreviewRadius)
	return (Root.Position - GuideEntry.center).Magnitude < MaxRadius
end

--[=[
	Raycasts terrain/ground heights around a nest capture radius and adaptively subdivides cliff edges.
	@param NestModel Model -- Target SpawnedNests model.
	@param GuideEntry NestGuidanceGeometryHelper.Guide -- Active guide state.
	@param Radius number -- Capture ring radius in studs.
	@param GuidesFolder Folder -- LocalNestCaptureRings container.
	@param VisibleGuides { [Model]: NestGuidanceGeometryHelper.Guide } -- Active nest guide map.
	@param IsStopped () -> boolean -- Lifecycle stop predicate.
	@return { NestGuidanceGeometryHelper.Segment }? -- Ordered 3D contour segments, or nil if canceled.
	@return number -- Total raycasts executed during sampling.
]=]
function NestGuidanceContourHelper.BuildContour(
	NestModel: Model,
	GuideEntry: NestGuidanceGeometryHelper.Guide,
	Radius: number,
	GuidesFolder: Folder,
	VisibleGuides: { [Model]: NestGuidanceGeometryHelper.Guide },
	IsStopped: () -> boolean
): ({ NestGuidanceGeometryHelper.Segment }?, number)
	const Center = GuideEntry.center
	const Revision = GuideEntry.revision
	local Parameters = NestGuidanceGeometryHelper.BuildGroundParams(GuidesFolder)
	const Reach = Radius + 64
	local SliceRays = 0
	local TotalRays = 0
	local Canceled = false

	const function SampleAngle(Angle: number): Vector3?
		if SliceRays >= RAYS_PER_SLICE then
			SliceRays = 0
			task.wait(0.03)
			if not NestGuidanceContourHelper.IsCurrent(NestModel, GuideEntry, Revision, VisibleGuides, IsStopped) then
				Canceled = true
				return nil
			end
			Parameters = NestGuidanceGeometryHelper.BuildGroundParams(GuidesFolder)
		end
		SliceRays += 1
		TotalRays += 1
		const SampleX = Center.X + math.cos(Angle) * Radius
		const SampleZ = Center.Z + math.sin(Angle) * Radius
		const Hit = Workspace:Raycast(
			Vector3.new(SampleX, Center.Y + Reach, SampleZ),
			Vector3.new(0, -Reach * 2, 0),
			Parameters
		)
		return if Hit then Vector3.new(SampleX, Hit.Position.Y, SampleZ) + SURFACE_LIFT else nil
	end

	const Points = {} :: { [number]: Vector3? }
	for Index = 0, CONTOUR_SAMPLE_COUNT - 1 do
		Points[Index + 1] = SampleAngle(Index * math.pi * 2 / CONTOUR_SAMPLE_COUNT)
		if Canceled then
			return nil, TotalRays
		end
	end

	const Segments = {} :: { NestGuidanceGeometryHelper.Segment }
	local ConnectSpan: (PointA: Vector3, PointB: Vector3, FromAngle: number, ToAngle: number, Depth: number) -> ()
	ConnectSpan = function(PointA: Vector3, PointB: Vector3, FromAngle: number, ToAngle: number, Depth: number)
		const MidAngle = (FromAngle + ToAngle) / 2
		const Middle = SampleAngle(MidAngle)
		if not Middle or Canceled then
			return
		end
		if math.abs(Middle.Y - (PointA.Y + PointB.Y) / 2) <= 0.2 then
			table.insert(Segments, { a = PointA, b = PointB })
		elseif Depth < 3 then
			ConnectSpan(PointA, Middle, FromAngle, MidAngle, Depth + 1)
			ConnectSpan(Middle, PointB, MidAngle, ToAngle, Depth + 1)
		else
			const TopY = math.max(PointA.Y, Middle.Y, PointB.Y)
			const RaisedA = Vector3.new(PointA.X, TopY, PointA.Z)
			const RaisedB = Vector3.new(PointB.X, TopY, PointB.Z)
			if (RaisedA - PointA).Magnitude > 0.001 then
				table.insert(Segments, { a = PointA, b = RaisedA })
			end
			table.insert(Segments, { a = RaisedA, b = RaisedB })
			if (RaisedB - PointB).Magnitude > 0.001 then
				table.insert(Segments, { a = RaisedB, b = PointB })
			end
		end
	end

	for Index = 1, CONTOUR_SAMPLE_COUNT do
		const PointA = Points[Index]
		const PointB = Points[Index % CONTOUR_SAMPLE_COUNT + 1]
		if PointA and PointB then
			const AngleStep = math.pi * 2 / CONTOUR_SAMPLE_COUNT
			ConnectSpan(PointA, PointB, (Index - 1) * AngleStep, Index * AngleStep, 0)
		end
		if Canceled then
			return nil, TotalRays
		end
	end

	if NestGuidanceContourHelper.IsCurrent(NestModel, GuideEntry, Revision, VisibleGuides, IsStopped) then
		return Segments, TotalRays
	end
	return nil, TotalRays
end

--[=[
	Instantiates time-sliced dual-layer neon GlowLine parts for a sampled nest capture contour.
	@param NestModel Model -- Target SpawnedNests model.
	@param GuideEntry NestGuidanceGeometryHelper.Guide -- Active guide state.
	@param Revision number -- Build revision snapshot.
	@param Segments { NestGuidanceGeometryHelper.Segment } -- Contour line segments.
	@param GuidesFolder Folder -- LocalNestCaptureRings container.
	@param VisibleGuides { [Model]: NestGuidanceGeometryHelper.Guide } -- Active nest guide map.
	@param IsStopped () -> boolean -- Lifecycle stop predicate.
	@return Model? -- Completed CaptureRadius model, or nil if canceled mid-build.
]=]
function NestGuidanceContourHelper.MakeOutline(
	NestModel: Model,
	GuideEntry: NestGuidanceGeometryHelper.Guide,
	Revision: number,
	Segments: { NestGuidanceGeometryHelper.Segment },
	GuidesFolder: Folder,
	VisibleGuides: { [Model]: NestGuidanceGeometryHelper.Guide },
	IsStopped: () -> boolean
): Model?
	const RingModel = Instance.new("Model")
	RingModel.Name = "CaptureRadiusBuilding"
	RingModel.Parent = GuidesFolder

	local SliceAt = os.clock()
	local SliceParts = 0
	const function YieldSliceIfNeeded(): boolean
		SliceParts += 1
		if SliceParts < OUTLINE_PARTS_PER_SLICE and os.clock() - SliceAt < OUTLINE_SLICE_SECONDS then
			return true
		end
		task.wait()
		SliceAt = os.clock()
		SliceParts = 0
		return NestGuidanceContourHelper.IsCurrent(NestModel, GuideEntry, Revision, VisibleGuides, IsStopped)
	end

	for _, Seg: NestGuidanceGeometryHelper.Segment in Segments do
		const PointA = Seg.a
		const PointB = Seg.b
		const Length = (PointB - PointA).Magnitude
		const SegmentFrame = CFrame.lookAt((PointA + PointB) / 2, PointB)

		for _, Layer: GlowLayer in GLOW_LAYERS do
			const LinePart = Instance.new("Part")
			LinePart.Name = "GlowLine"
			LinePart.Anchored = true
			LinePart.CanCollide = false
			LinePart.CanTouch = false
			LinePart.CanQuery = false
			LinePart.CastShadow = false
			LinePart.Material = Enum.Material.Neon
			LinePart.Color = GLOW_BLUE
			LinePart.Size = Vector3.new(Layer.width, 0.08, Length)
			LinePart.CFrame = SegmentFrame
			LinePart.Transparency = 1
			LinePart:SetAttribute("FullAlpha", Layer.alpha)
			LinePart.Parent = RingModel
			if not YieldSliceIfNeeded() then
				RingModel:Destroy()
				return nil
			end
		end
	end

	if not NestGuidanceContourHelper.IsCurrent(NestModel, GuideEntry, Revision, VisibleGuides, IsStopped) then
		RingModel:Destroy()
		return nil
	end

	const Character = LocalPlayer.Character
	const Root = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
	const NestsFolder = Workspace:FindFirstChild("SpawnedNests")
	const Center = NestModel:GetAttribute("CaptureCenter") :: Vector3
	const PreviewAttr = if NestsFolder then NestsFolder:GetAttribute("PreviewRadius") else nil
	const PreviewRadius = if type(PreviewAttr) == "number" then PreviewAttr else DEFAULT_PREVIEW_RADIUS
	const Fade = if Root and Root:IsA("BasePart")
		then math.clamp(((Root.Position - Center).Magnitude - PreviewRadius + 60) / 60, 0, 1)
		else 1

	for _, Child: Instance in RingModel:GetChildren() do
		if Child:IsA("BasePart") then
			const FullAlpha = Child:GetAttribute("FullAlpha") :: number
			Child.Transparency = FullAlpha + (1 - FullAlpha) * Fade
		end
	end

	if not NestGuidanceContourHelper.IsCurrent(NestModel, GuideEntry, Revision, VisibleGuides, IsStopped) then
		RingModel:Destroy()
		return nil
	end

	RingModel.Name = "CaptureRadius"
	RingModel:SetAttribute("NestLocationId", NestModel:GetAttribute("NestLocationId"))
	return RingModel
end

return NestGuidanceContourHelper
