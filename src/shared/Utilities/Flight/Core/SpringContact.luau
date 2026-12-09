--!strict
--!native
--!optimize 2

-- Services --
const CollectionService = game:GetService("CollectionService") :: CollectionService

-- Configs --
const SPRING_TAG = "AvailableFlightSpring"
const COOLDOWN_SECONDS = 0.75
const BOB_HEIGHT = 2
const CELL_SIZE = 128
const MAX_CELL_SWEEP = 32 * CELL_SIZE
const SQRT_3 = math.sqrt(3)

type CellLocation = {
	x: number,
	z: number,
}

-- Variables --
local MaxRadius = 0 :: number

-- Tables --
const Cells = {} :: { [number]: { [number]: { [BasePart]: boolean } } }
const Locations = {} :: { [Instance]: CellLocation }

const SpringContact = {
	Tag = SPRING_TAG,
	Cooldown = COOLDOWN_SECONDS,
	BobHeight = BOB_HEIGHT,
}

-- Local Functions --
const function TrackSpring(TargetInstance: Instance)
	if not TargetInstance:IsA("BasePart") or Locations[TargetInstance] then
		return
	end

	const Pos = TargetInstance.Position
	const CellX = math.floor(Pos.X / CELL_SIZE)
	const CellZ = math.floor(Pos.Z / CELL_SIZE)
	const Row = Cells[CellX] or {}
	const Cell = Row[CellZ] or {}
	Cell[TargetInstance] = true
	Row[CellZ] = Cell
	Cells[CellX] = Row
	Locations[TargetInstance] = { x = CellX, z = CellZ }
	-- Active sensors only oscillate within BOB_HEIGHT while tagged.
	MaxRadius = math.max(MaxRadius, TargetInstance.Size.Magnitude / 2 + BOB_HEIGHT)
end

const function UntrackSpring(TargetInstance: Instance)
	const Location = Locations[TargetInstance]
	if not Location then
		return
	end

	Locations[TargetInstance] = nil
	const Row = Cells[Location.x]
	if not Row then
		return
	end

	const Cell = Row[Location.z]
	if Cell then
		Cell[TargetInstance :: BasePart] = nil
		if next(Cell) == nil then
			Row[Location.z] = nil
		end
	end
	if next(Row) == nil then
		Cells[Location.x] = nil
	end
end

const function ClipSlab(StartCoord: number, DeltaCoord: number, HalfExtent: number, Entry: number, Exit: number): (number, number)
	if DeltaCoord == 0 then
		return if math.abs(StartCoord) <= HalfExtent then Entry else math.huge, Exit
	end
	const First = (-HalfExtent - StartCoord) / DeltaCoord
	const Last = (HalfExtent - StartCoord) / DeltaCoord
	return math.max(Entry, math.min(First, Last)), math.min(Exit, math.max(First, Last))
end

-- Functions --

-- ============================================================================
-- 1. REACTIVE SPATIAL HASH REGISTRATION
-- ============================================================================

CollectionService:GetInstanceAddedSignal(SPRING_TAG):Connect(TrackSpring)
CollectionService:GetInstanceRemovedSignal(SPRING_TAG):Connect(UntrackSpring)
for _, TaggedInstance: Instance in ipairs(CollectionService:GetTagged(SPRING_TAG)) do
	TrackSpring(TaggedInstance)
end

-- ============================================================================
-- 2. SWEPT SEGMENT-OBB SPRING QUERIES
-- ============================================================================

--[=[
	Computes earliest normalized segment entry fraction `[0, 1]` against a margin-inflated oriented spring box.
	@param frame CFrame -- Oriented spring sensor CFrame.
	@param size Vector3 -- Spring sensor box dimensions.
	@param from Vector3 -- Segment start position in world space.
	@param to Vector3 -- Segment end position in world space.
	@param margin number -- Radial expansion margin around each box half-axis.
	@return number? -- Entry fraction in [0, 1], or nil if missed.
]=]
function SpringContact.fraction(frame: CFrame, size: Vector3, from: Vector3, to: Vector3, margin: number): number?
	const LocalStart = frame:PointToObjectSpace(from)
	const LocalDelta = frame:VectorToObjectSpace(to - from)
	const HalfSize = size / 2
	local Entry: number, Exit: number = ClipSlab(LocalStart.X, LocalDelta.X, HalfSize.X + margin, 0, 1)
	Entry, Exit = ClipSlab(LocalStart.Y, LocalDelta.Y, HalfSize.Y + margin, Entry, Exit)
	Entry, Exit = ClipSlab(LocalStart.Z, LocalDelta.Z, HalfSize.Z + margin, Entry, Exit)
	return if Entry <= Exit then Entry else nil
end

--[=[
	Finds the earliest available flight spring intersected along a swept flight segment.
	@param from Vector3 -- Previous step world position.
	@param to Vector3 -- Current step world position.
	@param margin number -- Rider contact margin in studs.
	@param used { [number]: boolean }? -- Optional set of already-consumed spring IDs.
	@return (BasePart?, Vector2?) -- Earliest hit spring part and its `SpringContact` `(Id, Height)` attribute.
]=]
function SpringContact.find(
	from: Vector3,
	to: Vector3,
	margin: number,
	used: { [number]: boolean }?
): (BasePart?, Vector2?)
	const Delta = to - from
	const Travel = Delta.Magnitude
	if not (Travel > 0 and Travel <= MAX_CELL_SWEEP) or next(Cells) == nil then
		return nil, nil
	end

	const Padding = MaxRadius + margin * SQRT_3
	const MinX = math.floor((math.min(from.X, to.X) - Padding) / CELL_SIZE)
	const MaxX = math.floor((math.max(from.X, to.X) + Padding) / CELL_SIZE)
	const MinZ = math.floor((math.min(from.Z, to.Z) - Padding) / CELL_SIZE)
	const MaxZ = math.floor((math.max(from.Z, to.Z) + Padding) / CELL_SIZE)
	const Midpoint = from + Delta / 2
	const ReachSq = (Travel / 2 + Padding) ^ 2

	local BestPart: BasePart? = nil
	local BestContact: Vector2? = nil
	local EarliestFraction = math.huge

	for OffsetX = 0, MaxX - MinX do
		const Row = Cells[MinX + OffsetX]
		if not Row then
			continue
		end

		for OffsetZ = 0, MaxZ - MinZ do
			const Cell = Row[MinZ + OffsetZ]
			if not Cell then
				continue
			end

			for Part: BasePart in pairs(Cell) do
				const Offset = Part.Position - Midpoint
				if Offset:Dot(Offset) > ReachSq or not Part.CanTouch then
					continue
				end

				const ContactAttr = Part:GetAttribute("SpringContact")
				if typeof(ContactAttr) ~= "Vector2" or (used and used[ContactAttr.X]) then
					continue
				end

				const HitFraction = SpringContact.fraction(Part.CFrame, Part.Size, from, to, margin)
				if not HitFraction then
					continue
				end

				const IsEarlier = HitFraction < EarliestFraction
					or (HitFraction == EarliestFraction and BestContact ~= nil and ContactAttr.X < BestContact.X)
				if IsEarlier then
					BestPart = Part
					BestContact = ContactAttr
					EarliestFraction = HitFraction
				end
			end
		end
	end

	return BestPart, BestContact
end

return table.freeze(SpringContact)
