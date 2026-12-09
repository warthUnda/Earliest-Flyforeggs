--!strict
--!native
--!optimize 2

-- Configs --
const FIRST_CHANCE = 0.5 * 0.67 * 0.67
const SECOND_CHANCE = 0.2 * 0.67 * 0.67
const OCCUPIED_CHANCE = FIRST_CHANCE + SECOND_CHANCE - FIRST_CHANCE * SECOND_CHANCE

export type RandomSource = {
	NextNumber: (self: RandomSource) -> number,
}

export type RollBounds = {
	minX: number,
	maxX: number,
	earlyMinX: number?,
}

-- Tables --
const SpawnDistribution = {}

-- Functions --
-- ============================================================================
-- 1. STRATIFIED COARSE-CELL & Z-BAND DISTRIBUTION
-- ============================================================================

const function PickLeastUsed(Counts: { number }, Rng: RandomSource): number
	local MinimumUsed = math.huge
	const TieIndices = {} :: { number }
	for Index: number, UsedCount: number in ipairs(Counts) do
		if UsedCount < MinimumUsed then
			MinimumUsed = UsedCount
			table.clear(TieIndices)
		end
		if UsedCount == MinimumUsed then
			table.insert(TieIndices, Index)
		end
	end
	const PickedSlot = math.clamp(math.floor(Rng:NextNumber() * #TieIndices) + 1, 1, #TieIndices)
	return TieIndices[PickedSlot]
end

--[=[
	Assigns `TotalCount` spawns across a `Width x Depth` coarse grid, balancing lateral lanes and Z-bands (`1..3`).
	@param Width number -- Number of X rows along the course.
	@param Depth number -- Number of lateral Z lanes across the course.
	@param TotalCount number -- Total quota of cells to populate.
	@param Rng RandomSource -- Deterministic or live random number source.
	@return { number } -- Row-major cell band assignments (`0` = empty, `1..3` = preferred Z-band).
]=]
function SpawnDistribution.plan(Width: number, Depth: number, TotalCount: number, Rng: RandomSource): { number }
	const Targets = table.create(Width * Depth, 0) :: { number }
	if TotalCount == 0 then
		return Targets
	end

	const LaneUsage = table.create(Depth, 0) :: { number }
	const BandUsageByLane = {} :: { { number } }
	for Lane = 1, Depth do
		BandUsageByLane[Lane] = { 0, 0, 0 }
	end

	const BasePerRow = math.floor(TotalCount / Width)
	const Remainder = TotalCount % Width
	const Phase = math.clamp(math.floor(Rng:NextNumber() * Width), 0, Width - 1)
	local PreviousPrefix = 0

	for Row = 1, Width do
		const CurrentPrefix = math.floor((Row * Remainder + Phase) / Width)
		const AvailableLanes = table.clone(LaneUsage)
		for _ = 1, BasePerRow + CurrentPrefix - PreviousPrefix do
			const ChosenLane = PickLeastUsed(AvailableLanes, Rng)
			const ChosenBand = PickLeastUsed(BandUsageByLane[ChosenLane], Rng)
			Targets[(Row - 1) * Depth + ChosenLane] = ChosenBand
			LaneUsage[ChosenLane] += 1
			BandUsageByLane[ChosenLane][ChosenBand] += 1
			AvailableLanes[ChosenLane] = math.huge
		end
		PreviousPrefix = CurrentPrefix
	end
	return Targets
end

--[=[
	Rolls early and late course region spawn quotas and generates a stratified row-major Z-band plan.
	@param Width number -- Total coarse X rows.
	@param Depth number -- Total coarse Z lanes.
	@param Bounds RollBounds -- Course X bounds and optional early-zone split coordinate.
	@param AdmissionRate number -- Prop-specific admission probability scalar.
	@param Rng RandomSource -- Random number generator.
	@return { number } -- Row-major cell band assignments across the entire course.
]=]
function SpawnDistribution.roll(
	Width: number,
	Depth: number,
	Bounds: RollBounds,
	AdmissionRate: number,
	Rng: RandomSource
): { number }
	local LateRowCount = Width
	const RowSizeX = (Bounds.maxX - Bounds.minX) / Width
	if Bounds.earlyMinX then
		for Row = 1, Width do
			if Bounds.minX + (Row - 0.5) * RowSizeX > Bounds.earlyMinX then
				LateRowCount = Row - 1
				break
			end
		end
	end

	const CombinedTargets = {} :: { number }
	for RegionIndex: number, RegionRows: number in ipairs({ LateRowCount, Width - LateRowCount }) do
		const RegionRate = (if RegionIndex == 2 then 1.1 else 0.9 * 0.8) * (0.75 * 0.75)
		const PrimaryChance = (OCCUPIED_CHANCE * RegionRate - SECOND_CHANCE) / (1 - SECOND_CHANCE)
		const RollChances = { PrimaryChance, SECOND_CHANCE }
		local RegionCount = 0
		for _ = 1, RegionRows * Depth do
			local IsOccupied = false
			for _, Chance: number in ipairs(RollChances) do
				if Rng:NextNumber() < Chance then
					IsOccupied = true
				end
			end
			if Rng:NextNumber() < AdmissionRate * 0.85 and IsOccupied then
				RegionCount += 1
			end
		end

		if RegionRows > 0 then
			for _, BandTarget: number in ipairs(SpawnDistribution.plan(RegionRows, Depth, RegionCount, Rng)) do
				table.insert(CombinedTargets, BandTarget)
			end
		end
	end
	return CombinedTargets
end

return table.freeze(SpawnDistribution)
