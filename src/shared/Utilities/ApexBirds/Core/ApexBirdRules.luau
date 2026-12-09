--!strict
--!native
--!optimize 2

-- Configs --
export type EggRarity = "Epic" | "Legendary"
export type Mutation = "Ordinary" | "Silver" | "Golden" | "Diamond" | "Rainbow"
export type WeightTier = "Large" | "Huge"
export type ZoneConfig = {
	name: string,
	bird: string,
	baseBirds: number,
}

-- Tables --
const Zones: { ZoneConfig } = {
	table.freeze({ name = "Grasslands", bird = "UnderVulture", baseBirds = 2 }),
	table.freeze({ name = "Desert", bird = "UnderVulture", baseBirds = 2 }),
	table.freeze({ name = "Mountains", bird = "BirdDemon", baseBirds = 3 }),
	table.freeze({ name = "Ocean", bird = "BirdDemon", baseBirds = 4 }),
}

const ApexBirdRules = {
	CaptureRadius = 80,
	RespawnSeconds = 120,
	ClaimStep = 0.05,
	Zones = table.freeze(Zones),
}

-- Functions --
-- ============================================================================
-- 1. APEX POPULATION, LOOT ROLLS & SWEPT INTERSECTION
-- ============================================================================

--[=[
	Computes active Apex bird population for a zone given connected player count.
	@param PlayerCount number -- Active player count.
	@param Zone number -- Course zone index (`1..4`).
	@return number -- Target active bird count.
]=]
function ApexBirdRules.population(PlayerCount: number, Zone: number): number
	if PlayerCount <= 0 then
		return 0
	end
	const Extra = if PlayerCount >= 4 then 2 elseif PlayerCount >= 2 then 1 else 0
	const Count = ApexBirdRules.Zones[Zone].baseBirds + Extra
	return if Zone == 1 then math.min(Count, 2) else Count
end

--[=[
	Rolls Apex egg rarity (`Epic` or `Legendary`) from `[0, 1]`.
	@param Roll number -- Uniform random roll in `[0, 1]`.
	@return EggRarity -- Rolled rarity.
]=]
function ApexBirdRules.eggRarity(Roll: number): EggRarity
	assert(Roll >= 0 and Roll <= 1, "Apex egg rarity roll must be within zero and one")
	return if Roll < 0.7 then "Epic" else "Legendary"
end

--[=[
	Rolls Apex mutation tier from `[0, 1]`.
	@param Roll number -- Uniform random roll in `[0, 1]`.
	@return Mutation -- Rolled mutation.
]=]
function ApexBirdRules.mutation(Roll: number): Mutation
	assert(Roll >= 0 and Roll <= 1, "Apex mutation roll must be within zero and one")
	if Roll < 0.6 then
		return "Ordinary"
	elseif Roll < 0.7 then
		return "Silver"
	elseif Roll < 0.85 then
		return "Golden"
	elseif Roll < 0.94 then
		return "Diamond"
	end
	return "Rainbow"
end

--[=[
	Rolls Apex weight tier (`Large` or `Huge`) from `[0, 1]`.
	@param Roll number -- Uniform random roll in `[0, 1]`.
	@return WeightTier -- Rolled weight tier.
]=]
function ApexBirdRules.weightTier(Roll: number): WeightTier
	assert(Roll >= 0 and Roll <= 1, "Apex size roll must be within zero and one")
	return if Roll < 0.3 then "Large" else "Huge"
end

--[=[
	Finds the earliest `[0, 1]` swept sphere intersection time between rider and moving bird.
	@param FromPos Vector3 -- Rider segment start.
	@param ToPos Vector3 -- Rider segment end.
	@param BirdFrom Vector3 -- Bird segment start.
	@param BirdTo Vector3 -- Bird segment end.
	@param Radius number -- Capture sphere radius.
	@return number? -- Normalized intersection time in `[0, 1]`, or `nil`.
]=]
function ApexBirdRules.crossing(
	FromPos: Vector3,
	ToPos: Vector3,
	BirdFrom: Vector3,
	BirdTo: Vector3,
	Radius: number
): number?
	const Relative = FromPos - BirdFrom
	const Travel = (ToPos - BirdTo) - Relative
	const C = Relative:Dot(Relative) - Radius * Radius
	if C <= 0 then
		return 0
	end
	const A = Travel:Dot(Travel)
	if A < 1e-8 then
		return nil
	end
	const B = 2 * Relative:Dot(Travel)
	const Discriminant = B * B - 4 * A * C
	if Discriminant < 0 then
		return nil
	end
	const FirstHit = (-B - math.sqrt(Discriminant)) / (2 * A)
	return if FirstHit >= 0 and FirstHit <= 1 then FirstHit else nil
end

return table.freeze(ApexBirdRules)
