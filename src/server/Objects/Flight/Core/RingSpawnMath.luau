--!strict
--!native
--!optimize 2

-- Libraries --
const SpawnDistribution = require(script.Parent:WaitForChild("SpawnDistribution"))

-- Configs --
const MIN_Y = 82 * 1.6
const PEAK_Y = 425
const MAX_Y = 800
const CELL_SCALE = math.sqrt(2)
const CELL_SIZE = 650 * CELL_SCALE
const SLOT_JITTER = 18 * CELL_SCALE

const LOW_WEIGHT = 0.5
const PEAK_WEIGHT = 1
const HIGH_WEIGHT = 0.4
const LOW_SPAN = PEAK_Y - MIN_Y
const HIGH_SPAN = MAX_Y - PEAK_Y
const LOW_AREA = LOW_SPAN * (LOW_WEIGHT + PEAK_WEIGHT) * 0.5
const HIGH_AREA = HIGH_SPAN * (PEAK_WEIGHT + HIGH_WEIGHT) * 0.5
const TOTAL_AREA = LOW_AREA + HIGH_AREA

export type Bounds = {
	minX: number,
	maxX: number,
	minZ: number,
	maxZ: number,
	earlyMinX: number?,
}

export type Spawn = {
	x: number,
	y: number,
	z: number,
	slot: number,
}

export type Cell = {
	minX: number,
	minZ: number,
	sizeX: number,
	sizeZ: number,
	preferredZBand: number,
	targetCount: number,
	spawns: { Spawn },
}

export type RandomSource = SpawnDistribution.RandomSource

type AllowedPredicate = (Spawn) -> boolean
type LatticeSlot = { x: number, z: number }

-- Tables --
const LatticeOffsets = { 120 * CELL_SCALE, 325 * CELL_SCALE, 530 * CELL_SCALE }
const Slots = {} :: { LatticeSlot }
for _, OffsetX: number in ipairs(LatticeOffsets) do
	for _, OffsetZ: number in ipairs(LatticeOffsets) do
		table.insert(Slots, { x = OffsetX, z = OffsetZ })
	end
end

const RingSpawnMath = {}

-- Functions --
-- ============================================================================
-- 1. BOOST RING HEIGHT SAMPLING & LATTICE ALLOCATION
-- ============================================================================

const function SampleHeight(Rng: RandomSource): number
	const SampledArea = Rng:NextNumber() * TOTAL_AREA
	if SampledArea < LOW_AREA then
		const NormalizedArea = SampledArea / LOW_SPAN
		const T = (
			math.sqrt(LOW_WEIGHT * LOW_WEIGHT + 2 * (PEAK_WEIGHT - LOW_WEIGHT) * NormalizedArea) - LOW_WEIGHT
		) / (PEAK_WEIGHT - LOW_WEIGHT)
		return MIN_Y + LOW_SPAN * T
	end

	const NormalizedArea = (SampledArea - LOW_AREA) / HIGH_SPAN
	const T = (
		PEAK_WEIGHT - math.sqrt(PEAK_WEIGHT * PEAK_WEIGHT - 2 * (PEAK_WEIGHT - HIGH_WEIGHT) * NormalizedArea)
	) / (PEAK_WEIGHT - HIGH_WEIGHT)
	return PEAK_Y + HIGH_SPAN * T
end

const function HasOccupiedSlot(TargetCell: Cell, SlotIndex: number): boolean
	for _, ExistingSpawn: Spawn in ipairs(TargetCell.spawns) do
		if ExistingSpawn.slot == SlotIndex then
			return true
		end
	end
	return false
end

const function CreateSpawnCandidate(TargetCell: Cell, SlotIndex: number, Rng: RandomSource): Spawn
	const Slot = Slots[SlotIndex]
	return {
		x = TargetCell.minX + (Slot.x + (Rng:NextNumber() * 2 - 1) * SLOT_JITTER) * TargetCell.sizeX / CELL_SIZE,
		y = SampleHeight(Rng),
		z = TargetCell.minZ + (Slot.z + (Rng:NextNumber() * 2 - 1) * SLOT_JITTER) * TargetCell.sizeZ / CELL_SIZE,
		slot = SlotIndex,
	}
end

const function AllocateInCell(TargetCell: Cell, Rng: RandomSource, IsAllowed: AllowedPredicate?): Spawn?
	const TriedSlots = {} :: { [number]: boolean }
	for _ = 1, #Slots do
		local CandidateSlots = {} :: { number }
		const PreferredSlots = {} :: { number }
		for SlotIndex = 1, #Slots do
			if not TriedSlots[SlotIndex] and not HasOccupiedSlot(TargetCell, SlotIndex) then
				table.insert(CandidateSlots, SlotIndex)
				if (SlotIndex - 1) % 3 + 1 == TargetCell.preferredZBand then
					table.insert(PreferredSlots, SlotIndex)
				end
			end
		end
		if #CandidateSlots == 0 then
			return nil
		end
		if #PreferredSlots > 0 then
			CandidateSlots = PreferredSlots
		end

		const PickIndex = math.min(math.floor(Rng:NextNumber() * #CandidateSlots) + 1, #CandidateSlots)
		const Candidate = CreateSpawnCandidate(TargetCell, CandidateSlots[PickIndex], Rng)
		if not IsAllowed or IsAllowed(Candidate) then
			table.insert(TargetCell.spawns, Candidate)
			return Candidate
		end
		TriedSlots[Candidate.slot] = true
	end
	return nil
end

--[=[
	Replenishes a depleted ring cell back up to its target spawn count.
	@param TargetCell Cell -- Coarse cell requiring replacement ring spawns.
	@param Rng RandomSource -- Random number generator.
	@param IsAllowed ((Spawn) -> boolean)? -- Optional clearance and occupancy predicate.
	@return { Spawn } -- Newly allocated ring spawns added to `TargetCell.spawns`.
]=]
function RingSpawnMath.replenish(
	TargetCell: Cell,
	Rng: RandomSource,
	IsAllowed: AllowedPredicate?
): { Spawn }
	const Additions = {} :: { Spawn }
	while #TargetCell.spawns < TargetCell.targetCount do
		const Allocated = AllocateInCell(TargetCell, Rng, IsAllowed)
		if not Allocated then
			break
		end
		table.insert(Additions, Allocated)
	end
	return Additions
end

--[=[
	Generates an initial stratified grid of boost ring spawns across the course bounds.
	@param CourseBounds Bounds -- Course X/Z region bounds.
	@param Rng RandomSource -- Random number generator.
	@param IsAllowed ((Spawn) -> boolean)? -- Optional clearance and occupancy predicate.
	@return ({ Spawn }, { Cell }) -- Allocated ring spawns and backing cells for replenishment.
]=]
function RingSpawnMath.generate(
	CourseBounds: Bounds,
	Rng: RandomSource,
	IsAllowed: AllowedPredicate?
): ({ Spawn }, { Cell })
	const MinX = CourseBounds.minX
	const MaxX = CourseBounds.maxX
	if MaxX <= MinX or CourseBounds.maxZ <= CourseBounds.minZ then
		return {}, {}
	end

	const GridWidth = math.floor((MaxX - MinX) / CELL_SIZE)
	const GridDepth = math.floor((CourseBounds.maxZ - CourseBounds.minZ) / CELL_SIZE)
	if GridWidth == 0 or GridDepth == 0 then
		return {}, {}
	end

	const BandTargets = SpawnDistribution.roll(GridWidth, GridDepth, CourseBounds, 0.92125, Rng)
	const CellSizeX = (MaxX - MinX) / GridWidth
	const CellSizeZ = (CourseBounds.maxZ - CourseBounds.minZ) / GridDepth

	const AllSpawns = {} :: { Spawn }
	const AllCells = {} :: { Cell }
	for CellX = 0, GridWidth - 1 do
		for CellZ = 0, GridDepth - 1 do
			const PreferredBand = BandTargets[CellX * GridDepth + CellZ + 1]
			table.insert(AllCells, {
				minX = MinX + CellX * CellSizeX,
				minZ = CourseBounds.minZ + CellZ * CellSizeZ,
				sizeX = CellSizeX,
				sizeZ = CellSizeZ,
				preferredZBand = PreferredBand,
				targetCount = if PreferredBand > 0 then 1 else 0,
				spawns = {},
			})
		end
	end

	for CellIndex: number, TargetCell: Cell in ipairs(AllCells) do
		if TargetCell.targetCount == 0 or #TargetCell.spawns > 0 then
			continue
		end
		local Allocated = AllocateInCell(TargetCell, Rng, IsAllowed)
		if not Allocated then
			const RowStart = math.floor((CellIndex - 1) / GridDepth) * GridDepth + 1
			for AlternateIdx = RowStart, RowStart + GridDepth - 1 do
				const AlternateCell = AllCells[AlternateIdx]
				if AlternateCell.targetCount == 0 then
					Allocated = AllocateInCell(AlternateCell, Rng, IsAllowed)
					if Allocated then
						TargetCell.targetCount = 0
						TargetCell.preferredZBand = 0
						AlternateCell.targetCount = 1
						AlternateCell.preferredZBand = (Allocated.slot - 1) % 3 + 1
						break
					end
				end
			end
		end
		if Allocated then
			table.insert(AllSpawns, Allocated)
		end
	end

	return AllSpawns, AllCells
end

return table.freeze(RingSpawnMath)
