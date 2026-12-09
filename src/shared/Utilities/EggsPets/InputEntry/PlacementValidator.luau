--!strict
--!native
--!optimize 2

-- Libraries --
const Events = require(script.Parent:WaitForChild("Events"))

-- Configs --
const SURFACE_CLEARANCE = 0.1

type PlacementRequest = Events.PlacementRequest
type PlacementValidatedPayload = Events.PlacementValidatedPayload
type FootprintBox = Events.FootprintBox

-- Tables --
const PlacementValidator = {}

-- Functions --

-- ============================================================================
-- 1. LOT PATCH PLACEMENT POSE & 2D AABB OVERLAP MATH
-- ============================================================================

--[=[
	Computes a patch-local CFrame seating an egg model's scaled bounding box flush atop `patch`.
	@param patch CFrame -- World CFrame of the placement lot patch.
	@param patchSize Vector3 -- Dimensions of the placement lot patch.
	@param point Vector3 -- Target world surface point.
	@param bounds CFrame -- Unscaled model bounding box offset CFrame relative to model pivot.
	@param size Vector3 -- Unscaled model bounding box size.
	@param ratio number -- Scale ratio applied to the egg model.
	@param inset number? -- Optional vertical ground inset for decorative lower geometry.
	@return CFrame -- Patch-local placement CFrame.
]=]
function PlacementValidator.pose(
	patch: CFrame,
	patchSize: Vector3,
	point: Vector3,
	bounds: CFrame,
	size: Vector3,
	ratio: number,
	inset: number?
): CFrame
	const TargetLocal = patch:PointToObjectSpace(point)
	const ScaledOffset = bounds.Position * ratio
	const ProjectedHeight = (
		math.abs(bounds.RightVector.Y) * size.X
		+ math.abs(bounds.UpVector.Y) * size.Y
		+ math.abs(bounds.LookVector.Y) * size.Z
	)
		* ratio
		/ 2
	const LocalY = patchSize.Y / 2 + SURFACE_CLEARANCE + ProjectedHeight - (inset or 0) - ScaledOffset.Y
	return CFrame.new(TargetLocal.X - ScaledOffset.X, LocalY, TargetLocal.Z - ScaledOffset.Z)
end

--[=[
	Projects an oriented 3D bounding box onto its 2D XZ center and axis-aligned half-extents.
	@param frame CFrame -- Oriented box CFrame.
	@param size Vector3 -- Box dimensions.
	@return (Vector2, Vector2) -- 2D XZ center and half-extents.
]=]
function PlacementValidator.footprint(frame: CFrame, size: Vector3): (Vector2, Vector2)
	const HalfSize = size / 2
	const HalfExtentX = math.abs(frame.RightVector.X) * HalfSize.X
		+ math.abs(frame.UpVector.X) * HalfSize.Y
		+ math.abs(frame.LookVector.X) * HalfSize.Z
	const HalfExtentZ = math.abs(frame.RightVector.Z) * HalfSize.X
		+ math.abs(frame.UpVector.Z) * HalfSize.Y
		+ math.abs(frame.LookVector.Z) * HalfSize.Z
	return Vector2.new(frame.X, frame.Z), Vector2.new(HalfExtentX, HalfExtentZ)
end

--[=[
	Tests strict 2D AABB overlap between two XZ footprints.
	@param center Vector2 -- First footprint XZ center.
	@param extent Vector2 -- First footprint XZ half-extents.
	@param otherCenter Vector2 -- Second footprint XZ center.
	@param otherExtent Vector2 -- Second footprint XZ half-extents.
	@return boolean -- True when footprints strictly overlap on both X and Z axes.
]=]
function PlacementValidator.overlaps(
	center: Vector2,
	extent: Vector2,
	otherCenter: Vector2,
	otherExtent: Vector2
): boolean
	const Delta = center - otherCenter
	return math.abs(Delta.X) < extent.X + otherExtent.X and math.abs(Delta.Y) < extent.Y + otherExtent.Y
end

-- ============================================================================
-- 2. EGG PLACEMENT PERMISSION & BOUNDS VALIDATION
-- ============================================================================

--[=[
	Validates whether the player is carrying an egg and may place it at the requested patch point
	without exceeding patch bounds or overlapping existing footprints.
	@param request PlacementRequest -- Candidate egg placement input.
	@return (boolean, string?, PlacementValidatedPayload?) -- Allowed flag, rejection reason, and validated payload.
]=]
function PlacementValidator.Check(request: PlacementRequest): (boolean, string?, PlacementValidatedPayload?)
	if not request.isCarrying or not request.carriedEgg then
		return false, "NotCarrying", nil
	end
	if not request.patch or not request.point then
		return false, "InvalidTarget", nil
	end
	if request.customCheck then
		const CustomOk: boolean, CustomReason: string? = request.customCheck()
		if not CustomOk then
			return false, CustomReason or "Blocked", nil
		end
	end

	const Patch = request.patch
	const Point = request.point
	const Ratio = request.ratio or 1

	local Bounds = request.bounds
	local Size = request.size
	if not Bounds or not Size then
		const ModelFrame, ModelSize = request.carriedEgg:GetBoundingBox()
		Bounds = request.carriedEgg:GetPivot():ToObjectSpace(ModelFrame)
		Size = ModelSize
	end

	const LocalPoint = Patch.CFrame:PointToObjectSpace(Point)
	const CandidatePose = PlacementValidator.pose(Patch.CFrame, Patch.Size, Point, Bounds, Size, Ratio, 0)
	const Center, Extent = PlacementValidator.footprint(CandidatePose * Bounds, Size * Ratio)
	const HalfPatchX = Patch.Size.X * 0.5
	const HalfPatchZ = Patch.Size.Z * 0.5

	if
		math.abs(LocalPoint.X) > HalfPatchX
		or math.abs(LocalPoint.Z) > HalfPatchZ
		or math.abs(Center.X) + Extent.X > HalfPatchX
		or math.abs(Center.Y) + Extent.Y > HalfPatchZ
	then
		return false, "OutOfBounds", nil
	end

	if request.existingFootprints then
		for _, Existing: FootprintBox in ipairs(request.existingFootprints) do
			if PlacementValidator.overlaps(Center, Extent, Existing.center, Existing.extent) then
				return false, "Overlapping", nil
			end
		end
	end

	return true, nil, {
		request = request,
		patch = Patch,
		point = Point,
		bounds = Bounds,
		size = Size,
		ratio = Ratio,
	}
end

return table.freeze(PlacementValidator)
