--!strict
--!native
--!optimize 2

-- Libraries --
const RingCrossingMath = require(script.Parent:WaitForChild("RingCrossingMath"))

-- Configs --
const SIGNS = table.freeze({ -1, 1 })
const PLANE_EPSILON = 1e-8
const HALF_TURN = CFrame.Angles(0, math.pi, 0)

type State = RingCrossingMath.State

type Point = {
	x: number,
	y: number,
	time: number,
}

export type Body = {
	root: BasePart,
	parts: { BasePart },
	radius: number,
	dirty: boolean,
	connections: { RBXScriptConnection },
}

-- Tables --
const RingVesselContact = {}

-- Local Functions --
const function CrossProduct2D(Origin: Point, First: Point, Second: Point): number
	return (First.x - Origin.x) * (Second.y - Origin.y) - (First.y - Origin.y) * (Second.x - Origin.x)
end

const function AppendBoxVertices(Vertices: { Vector3 }, Frame: CFrame, HalfSize: Vector3)
	const Pos = Frame.Position
	const Right = Frame.RightVector * HalfSize.X
	const Up = Frame.UpVector * HalfSize.Y
	const Look = Frame.LookVector * HalfSize.Z
	for _, SignX: number in ipairs(SIGNS) do
		for _, SignY: number in ipairs(SIGNS) do
			for _, SignZ: number in ipairs(SIGNS) do
				table.insert(Vertices, Pos + Right * SignX + Up * SignY + Look * SignZ)
			end
		end
	end
end

const function BuildConvexHull(Points: { Point }): { Point }
	table.sort(Points, function(Left: Point, Right: Point): boolean
		return Left.x < Right.x or (Left.x == Right.x and Left.y < Right.y)
	end)

	const Hull = {} :: { Point }
	for _, Sample: Point in ipairs(Points) do
		while #Hull >= 2 and CrossProduct2D(Hull[#Hull - 1], Hull[#Hull], Sample) <= 0 do
			table.remove(Hull)
		end
		table.insert(Hull, Sample)
	end

	const LowerCount = #Hull
	for Index = #Points - 1, 1, -1 do
		const Sample = Points[Index]
		while #Hull > LowerCount and CrossProduct2D(Hull[#Hull - 1], Hull[#Hull], Sample) <= 0 do
			table.remove(Hull)
		end
		table.insert(Hull, Sample)
	end

	table.remove(Hull)
	return Hull
end

const function RefreshVesselParts(VesselBody: Body)
	table.clear(VesselBody.parts)
	const RootPart = VesselBody.root
	VesselBody.radius = RootPart.Size.Magnitude / 2

	const ParentModel = RootPart.Parent
	const GliderModel = if ParentModel then ParentModel:FindFirstChild("EquippedGlider") else nil
	if GliderModel then
		for _, Descendant: Instance in ipairs(GliderModel:GetDescendants()) do
			if not Descendant:IsA("BasePart") or Descendant.Transparency >= 1 then
				continue
			end
			table.insert(VesselBody.parts, Descendant)
			const PartReach = (Descendant.Position - RootPart.Position).Magnitude + Descendant.Size.Magnitude / 2
			VesselBody.radius = math.max(VesselBody.radius, PartReach)
		end
	end

	-- Preserve pilot entry for vessels whose canopy sits entirely above the opening.
	table.insert(VesselBody.parts, RootPart)
	VesselBody.dirty = false
end

-- Functions --

-- ============================================================================
-- 1. SWEPT BOX-PLANE DISK INTERSECTION
-- ============================================================================

--[=[
	Slices a swept oriented box at local X = `plane` and finds the earliest intersection with a YZ disk of `radius`.
	@param previous CFrame -- Box CFrame at start of step (ring-local).
	@param current CFrame -- Box CFrame at end of step (ring-local).
	@param size Vector3 -- Box dimensions.
	@param plane number -- Ring entrance plane X coordinate.
	@param radius number -- Ring inner opening radius.
	@return number? -- Earliest normalized contact time in [0, 1], or nil if disjoint.
]=]
function RingVesselContact.section(
	previous: CFrame,
	current: CFrame,
	size: Vector3,
	plane: number,
	radius: number
): number?
	const HalfSize = size / 2
	const Vertices = table.create(16) :: { Vector3 }
	AppendBoxVertices(Vertices, previous, HalfSize)
	AppendBoxVertices(Vertices, current, HalfSize)

	const Points = {} :: { Point }
	local BestTime = math.huge
	const RadiusSq = radius * radius

	for IndexA, VertexA: Vector3 in ipairs(Vertices) do
		for IndexB = IndexA + 1, #Vertices do
			const VertexB = Vertices[IndexB]
			const SpanX = VertexB.X - VertexA.X
			if (VertexA.X - plane) * (VertexB.X - plane) > 0 or math.abs(SpanX) <= PLANE_EPSILON then
				continue
			end

			const Fraction = (plane - VertexA.X) / SpanX
			const SlicePoint = VertexA:Lerp(VertexB, Fraction)
			const StartTime = if IndexA <= 8 then 0 else 1
			const EndTime = if IndexB <= 8 then 0 else 1
			const HitTime = StartTime + (EndTime - StartTime) * Fraction
			table.insert(Points, { x = SlicePoint.Y, y = SlicePoint.Z, time = HitTime })
			if SlicePoint.Y * SlicePoint.Y + SlicePoint.Z * SlicePoint.Z <= RadiusSq then
				BestTime = math.min(BestTime, HitTime)
			end
		end
	end

	if BestTime < math.huge then
		return BestTime
	end
	if #Points < 3 then
		return nil
	end

	const Hull = BuildConvexHull(Points)
	local ContainsCenter = #Hull >= 3
	for Index, PointA: Point in ipairs(Hull) do
		const PointB = Hull[Index % #Hull + 1]
		const DeltaX = PointB.x - PointA.x
		const DeltaY = PointB.y - PointA.y
		const LengthSq = DeltaX * DeltaX + DeltaY * DeltaY
		const EdgeFraction = if LengthSq > 0 then math.clamp(-(PointA.x * DeltaX + PointA.y * DeltaY) / LengthSq, 0, 1) else 0
		const NearestX = PointA.x + DeltaX * EdgeFraction
		const NearestY = PointA.y + DeltaY * EdgeFraction
		if NearestX * NearestX + NearestY * NearestY <= RadiusSq then
			BestTime = math.min(BestTime, PointA.time + (PointB.time - PointA.time) * EdgeFraction)
		end
		if DeltaX * -PointA.y - DeltaY * -PointA.x < 0 then
			ContainsCenter = false
		end
	end

	return if BestTime < math.huge then BestTime elseif ContainsCenter then 0 else nil
end

-- ============================================================================
-- 2. VESSEL BODY CACHE & RING CROSSING ADVANCE
-- ============================================================================

--[=[
	Creates a reactive vessel part cache tracking `EquippedGlider` descendants on a mounted character.
	@param root BasePart -- Character HumanoidRootPart.
	@return Body -- Tracked vessel body handle.
]=]
function RingVesselContact.new(root: BasePart): Body
	const Character = assert(root.Parent, "Mounted character required")
	const VesselBody: Body = {
		root = root,
		parts = {},
		radius = 0,
		dirty = true,
		connections = {},
	}
	const function MarkDirty(Item: Instance)
		if Item:IsA("BasePart") then
			VesselBody.dirty = true
		end
	end
	table.insert(VesselBody.connections, Character.DescendantAdded:Connect(MarkDirty))
	table.insert(VesselBody.connections, Character.DescendantRemoving:Connect(MarkDirty))
	return VesselBody
end

--[=[
	Disconnects descendant listeners and clears cached vessel part references.
	@param body Body -- Tracked vessel body handle.
]=]
function RingVesselContact.destroy(body: Body)
	for _, Connection: RBXScriptConnection in ipairs(body.connections) do
		Connection:Disconnect()
	end
	table.clear(body.connections)
	table.clear(body.parts)
end

--[=[
	Advances swept multi-part vessel intersection against a ring opening.
	@param state State -- Mutable per-ring crossing state.
	@param body Body -- Cached rider + glider vessel body.
	@param ring CFrame -- Ring world CFrame.
	@param size Vector3 -- Ring bounding box size.
	@param forwardOnly boolean? -- Restrict valid entry to the ring's forward direction.
	@return (boolean, number) -- Whether the vessel crossed the ring opening and normalized contact time.
]=]
function RingVesselContact.advance(
	state: State,
	body: Body,
	ring: CFrame,
	size: Vector3,
	forwardOnly: boolean?
): (boolean, number)
	if state.passed then
		return false, 0
	end
	if body.dirty then
		RefreshVesselParts(body)
	end

	const RingFrame = if forwardOnly then ring * HALF_TURN else ring
	const CurrentRootFrame = body.root.CFrame
	const PreviousRootFrame = state.vesselPrevious
	state.vesselPrevious = CurrentRootFrame
	const LocalPos = RingFrame:PointToObjectSpace(CurrentRootFrame.Position)
	state.previous = LocalPos
	const HalfThickness = size.X / 2

	if not PreviousRootFrame or not state.entryDirection then
		state.entryDirection = if LocalPos.X < -HalfThickness then 1 elseif LocalPos.X > HalfThickness then -1 else nil
		return false, 0
	end

	const Direction = assert(state.entryDirection, "An outside approach must establish the crossing direction")
	const FromPos = RingFrame:PointToObjectSpace(PreviousRootFrame.Position)
	if (forwardOnly and Direction ~= 1) or (LocalPos.X - FromPos.X) * Direction <= 0 then
		if LocalPos.X < -HalfThickness - body.radius then
			state.entryDirection = 1
		elseif LocalPos.X > HalfThickness + body.radius then
			state.entryDirection = -1
		end
		return false, 0
	end

	const EntrancePlane = -Direction * HalfThickness
	if math.min(FromPos.X, LocalPos.X) > EntrancePlane + body.radius or math.max(FromPos.X, LocalPos.X) < EntrancePlane - body.radius then
		if LocalPos.X * Direction > HalfThickness + body.radius then
			state.entryDirection = -Direction
		end
		return false, 0
	end

	const OpeningRadius = RingCrossingMath.openingRadius(size, 0)
	const OpeningRadiusSq = OpeningRadius * OpeningRadius
	local BestTime = math.huge

	for _, Part: BasePart in ipairs(body.parts) do
		if not Part.Parent then
			continue
		end
		const CurrentPartFrame = RingFrame:ToObjectSpace(Part.CFrame)
		const OldPartFrame = RingFrame:ToObjectSpace(PreviousRootFrame * CurrentRootFrame:ToObjectSpace(Part.CFrame))
		const PartExtent = Part.Size.Magnitude / 2
		if math.min(OldPartFrame.X, CurrentPartFrame.X) > EntrancePlane + PartExtent or math.max(OldPartFrame.X, CurrentPartFrame.X) < EntrancePlane - PartExtent then
			continue
		end

		const NearestY = if OldPartFrame.Y * CurrentPartFrame.Y <= 0
			then 0
			else math.max(0, math.min(math.abs(OldPartFrame.Y), math.abs(CurrentPartFrame.Y)) - PartExtent)
		const NearestZ = if OldPartFrame.Z * CurrentPartFrame.Z <= 0
			then 0
			else math.max(0, math.min(math.abs(OldPartFrame.Z), math.abs(CurrentPartFrame.Z)) - PartExtent)
		if NearestY * NearestY + NearestZ * NearestZ > OpeningRadiusSq then
			continue
		end

		const HitTime = RingVesselContact.section(OldPartFrame, CurrentPartFrame, Part.Size, EntrancePlane, OpeningRadius)
		if HitTime then
			BestTime = math.min(BestTime, HitTime)
		end
	end

	if BestTime < math.huge then
		state.passed = true
		return true, BestTime
	end
	if LocalPos.X * Direction > HalfThickness + body.radius then
		state.entryDirection = -Direction
	end
	return false, 0
end

return table.freeze(RingVesselContact)
