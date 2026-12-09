--!strict
--!native
--!optimize 2

-- Static References --
const InfoFolder = script.Parent.Parent:WaitForChild("info") :: Folder

-- Libraries --
const EggPetCatalog = require(InfoFolder:WaitForChild("EggPetCatalog"))
const EggPetPools = require(InfoFolder:WaitForChild("EggPetPools"))

-- Configs --
type EggRarity = EggPetCatalog.EggRarity
type Mutation = EggPetCatalog.Mutation
type WeightTier = EggPetCatalog.WeightTier
type Traits = EggPetCatalog.Traits

const EGG_RARITY_ORDER = table.freeze({ "Common", "Rare", "Epic", "Legendary" } :: { EggRarity })

-- Tables --
const EggPetRollHelper = {}

-- Local Functions --
const function LerpRange(Bounds: { number }, Alpha: number): number
	return Bounds[1] + (Bounds[2] - Bounds[1]) * Alpha
end

-- Functions --

-- ============================================================================
-- 1. MUTATION, WEIGHT TIER & SPECIES ODDS ROLLS
-- ============================================================================

--[=[
	Selects a mutation tier from a uniform `[0, 1]` roll.
	@param roll number -- Uniform random fraction.
	@return Mutation -- Selected mutation identifier.
]=]
function EggPetRollHelper.rollMutation(roll: number): Mutation
	const Clamped = math.clamp(roll, 0, 1)
	local Cumulative = 0
	for _, Entry in ipairs(EggPetPools.mutations) do
		Cumulative += Entry.chance
		if Clamped < Cumulative then
			return Entry.name
		end
	end
	return "Rainbow"
end

--[=[
	Selects a weight tier (`"Normal"`, `"Large"`, `"Huge"`) from a uniform `[0, 1]` roll.
	@param roll number -- Uniform random fraction.
	@return WeightTier -- Selected weight tier.
]=]
function EggPetRollHelper.rollWeightTier(roll: number): WeightTier
	const Clamped = math.clamp(roll, 0, 1)
	const NormalChance = EggPetPools.weightTiers.Normal.chance
	const LargeChance = EggPetPools.weightTiers.Large.chance
	return if Clamped < NormalChance then "Normal" elseif Clamped < NormalChance + LargeChance then "Large" else "Huge"
end

--[=[
	Computes correlated weight (kg), model scale multiplier, and income factor traits for a hatched species.
	@param name string -- Species key.
	@param tier WeightTier -- Rolled weight tier.
	@param roll number -- Within-tier uniform random fraction.
	@param mutation Mutation -- Rolled mutation tier.
	@return Traits -- Resolved pet trait record.
]=]
function EggPetRollHelper.traits(name: string, tier: WeightTier, roll: number, mutation: Mutation): Traits
	const Band = EggPetPools.weightTiers[tier]
	const CurvedAlpha = math.clamp(roll, 0, 1) ^ Band.exponent
	return {
		mutation = mutation,
		weightTier = tier,
		weightKg = EggPetCatalog.baseWeights[name] * LerpRange(Band.weight, CurvedAlpha),
		scaleMultiplier = LerpRange(Band.scale, CurvedAlpha),
		incomeFactor = LerpRange(Band.income, CurvedAlpha) * EggPetPools.mutationFactors[mutation],
	}
end

--[=[
	Applies active 2x timed luck boost onto stored player luck (in tenths).
	@param luck number -- Stored player luck value.
	@param boostUntil number -- Timed luck boost expiration timestamp.
	@param now number -- Current timestamp.
	@return number -- Effective hatch luck.
]=]
function EggPetRollHelper.hatchLuck(luck: number, boostUntil: number, now: number): number
	const Boosted = math.max(10, luck) * 2
	return if boostUntil > now and Boosted < math.huge then Boosted else luck
end

--[=[
	Computes rarity-tier probability weights for a zone egg under diminishing-returns luck scaling.
	@param zone number -- Course zone index (1..4).
	@param rarity EggRarity -- Egg rarity tier.
	@param luck number? -- Optional player luck value (defaults to 1).
	@return { number } -- Per-rarity weight distribution array.
]=]
function EggPetRollHelper.weights(zone: number, rarity: EggRarity, luck: number?): { number }
	local Multiplier = luck or 1
	assert(
		Multiplier == Multiplier and Multiplier >= 1 and Multiplier < math.huge,
		"Luck must be finite and at least one"
	)
	const DisplayedLuck = Multiplier / 10
	Multiplier = 1
		+ math.clamp(DisplayedLuck - 1, 0, 19) * 0.25
		+ math.clamp(DisplayedLuck - 20, 0, 30) * 0.15
		+ math.max(DisplayedLuck - 50, 0) * 0.05

	const Result = table.create(#EggPetPools.rarities, 0) :: { number }
	const ZoneMap = EggPetPools.zoneTierMaps[zone]
	const ZonePools = EggPetPools.pools[zone]
	local MinimumTier = ZoneMap[EggPetPools.minimumTiers[rarity]]
	while #ZonePools[MinimumTier] == 0 do
		MinimumTier += 1
	end

	for Index: number, BaseWeight: number in ipairs(EggPetPools.odds[rarity]) do
		const MappedTier = ZoneMap[Index]
		const TargetTier = if #ZonePools[MappedTier] > 0 then MappedTier else MinimumTier
		Result[TargetTier] += BaseWeight
	end

	local HighestTier = MinimumTier
	for TierIndex: number, TierWeight: number in ipairs(Result) do
		if TierWeight > 0 then
			HighestTier = TierIndex
		end
	end

	for TierIndex = MinimumTier + 1, HighestTier do
		const OriginalWeight = Result[TierIndex]
		const ReducedWeight = OriginalWeight / (if TierIndex == HighestTier then 30 else 10)
		Result[TierIndex] = ReducedWeight
		Result[MinimumTier] += OriginalWeight - ReducedWeight
	end

	if Multiplier ~= 1 then
		const Tails = table.create(#Result + 1, 0) :: { number }
		for Index = #Result, 1, -1 do
			Tails[Index] = Tails[Index + 1] + Result[Index]
		end
		local Remaining = Tails[1]
		for Index = MinimumTier, HighestTier - 1 do
			const CurrentWeight = Result[Index]
			if CurrentWeight > 0 then
				const NextTail = math.min(Multiplier * Tails[Index + 1], Remaining - math.min(10, Multiplier * CurrentWeight))
				Result[Index] = Remaining - NextTail
				Remaining = NextTail
			end
		end
		Result[HighestTier] = Remaining
	end

	return Result
end

--[=[
	Rounds an inverse probability (`1 in N`) to one leading significant digit without rounding >1 into 1.
	@param inverse number -- Raw inverse probability.
	@return number -- Rounded denominator `N`.
]=]
function EggPetRollHelper.roundedOneIn(inverse: number): number
	const Unit = 10 ^ math.floor(math.log10(inverse))
	return math.max(if inverse > 1 then 2 else 1, math.floor(inverse / Unit + 0.5) * Unit)
end

--[=[
	Computes unboosted `1 in N` hatch odds denominator for `name` from a specific zone egg rarity.
	@param zone number -- Course zone index.
	@param rarity EggRarity -- Egg rarity tier.
	@param name string -- Species key.
	@return number? -- Rounded `1 in N` denominator, or nil if unobtainable under current odds.
]=]
function EggPetRollHelper.hatchOneIn(zone: number, rarity: EggRarity, name: string): number?
	const Definition = assert(EggPetCatalog.pets[name], "Unknown hatch pet")
	const Tier = table.find(EggPetPools.rarities, Definition.rarity) :: number
	const Pool = EggPetPools.pools[zone][Tier]
	assert(
		table.find(Pool, name) or EggPetPools.legacyLegendaryPets[zone] == name,
		"Hatch pet must belong to the egg's zone pool"
	)

	const Distribution = EggPetRollHelper.weights(zone, rarity)
	const TierWeight = Distribution[Tier]
	if TierWeight == 0 then
		return nil
	end

	local TotalWeight = 0
	for _, Weight: number in ipairs(Distribution) do
		TotalWeight += Weight
	end
	return EggPetRollHelper.roundedOneIn((TotalWeight * #Pool) / TierWeight)
end

--[=[
	Computes baseline reveal `1 in N` denominator against the lowest eligible normal egg in the species' home zone.
	@param name string -- Species key.
	@return number -- Baseline `1 in N` denominator.
]=]
function EggPetRollHelper.baseHatchOneIn(name: string): number
	const HomeZone = assert(EggPetPools.petZones[name], "Unknown hatch pet")
	for _, CandidateRarity: EggRarity in ipairs(EGG_RARITY_ORDER) do
		const OneIn = EggPetRollHelper.hatchOneIn(HomeZone, CandidateRarity, name)
		if OneIn then
			return OneIn
		end
	end
	error("Hatch pet has no eligible normal egg")
end

--[=[
	Rolls a species name from a normal zone egg given rarity and within-pool uniform rolls.
	@param zone number -- Course zone index (1..4).
	@param rarity EggRarity -- Egg rarity tier.
	@param rarityRoll number -- Uniform `[0, 1)` tier roll.
	@param petRoll number -- Uniform `[0, 1)` species pool roll.
	@param luck number? -- Optional effective luck.
	@return string -- Selected species name.
]=]
function EggPetRollHelper.choose(
	zone: number,
	rarity: EggRarity,
	rarityRoll: number,
	petRoll: number,
	luck: number?
): string
	const Distribution = EggPetRollHelper.weights(zone, rarity, luck)
	local TotalWeight = 0
	for _, Weight: number in ipairs(Distribution) do
		TotalWeight += Weight
	end

	local RemainingRoll = rarityRoll * TotalWeight
	const ZonePools = EggPetPools.pools[zone]
	local FallbackPool = ZonePools[table.find(EggPetPools.rarities, rarity) :: number]

	for TierIndex: number, Weight: number in ipairs(Distribution) do
		if Weight > 0 then
			FallbackPool = ZonePools[TierIndex]
		end
		if RemainingRoll < Weight then
			const Pool = ZonePools[TierIndex]
			return Pool[math.min(#Pool, math.floor(petRoll * #Pool) + 1)]
		end
		RemainingRoll -= Weight
	end
	return FallbackPool[math.min(#FallbackPool, math.floor(petRoll * #FallbackPool) + 1)]
end

--[=[
	Rolls a premium rainbow-egg species and its home zone from uniform rarity and species rolls.
	@param rarityRoll number -- Uniform `[0, 1)` rarity roll.
	@param petRoll number -- Uniform `[0, 1)` pool roll.
	@return (string, number) -- Selected species name and home zone index.
]=]
function EggPetRollHelper.choosePremium(rarityRoll: number, petRoll: number): (string, number)
	const LegendaryCut = EggPetPools.premiumOdds.Legendary
	const MythicCut = LegendaryCut + EggPetPools.premiumOdds.Mythic
	const SelectedRarity = if rarityRoll < LegendaryCut
		then "Legendary"
		elseif rarityRoll < MythicCut then "Mythic"
		else "Divine"
	const Pool = EggPetPools.premiumPools[SelectedRarity]
	const SelectedName = Pool[math.clamp(math.floor(petRoll * #Pool) + 1, 1, #Pool)]
	return SelectedName, EggPetPools.petZones[SelectedName]
end

return table.freeze(EggPetRollHelper)
