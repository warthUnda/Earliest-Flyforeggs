--!strict
--!native
--!optimize 2

-- Libraries --
const EggPetCatalog = require(script.Parent:WaitForChild("EggPetCatalog"))

-- Configs --
type EggRarity = EggPetCatalog.EggRarity
type PetRarity = EggPetCatalog.PetRarity
type Mutation = EggPetCatalog.Mutation
type RewardOrigin = EggPetCatalog.RewardOrigin
type Data = EggPetCatalog.Data

export type MutationEntry = {
	name: Mutation,
	chance: number,
	factor: number,
}

export type WeightTierBand = {
	chance: number,
	exponent: number,
	weight: { number },
	scale: { number },
	income: { number },
}

const GROW_ALL_PRODUCT_ID = 3720277502
const CARRY_SCALE = 0.2805
const PLANTED_SCALE = 0.6375
const ROCKING_ANGLE = math.rad(9)
const HATCH_SECONDS = 2.5 / 1.5
const PET_REVEAL_SECONDS = 0.6 / 1.5
const PET_REVEAL_HOLD_SECONDS = 2
const PET_ABSORB_SECONDS = 0.7 / 1.5

-- Tables --
const RewardOrigins: { RewardOrigin } = table.freeze({ "Earned", "Paid", "Unknown" })
const Rarities: { PetRarity } = table.freeze({ "Common", "Rare", "Epic", "Legendary", "Mythic", "Divine" })
const EggRarities: { EggRarity } = table.freeze({ "Common", "Rare", "Epic", "Legendary" })
const PremiumRarities = table.freeze({ "Legendary", "Mythic", "Divine" })
const ZoneNames = table.freeze({ "Grasslands", "Desert", "Mountains", "Ocean" })
const WeightTierNames = table.freeze({ "Normal", "Large", "Huge" })

const PremiumOdds: { [string]: number } = table.freeze({
	Legendary = 0.5,
	Mythic = 0.48,
	Divine = 0.02,
})

const ZoneTierMaps: { { number } } = table.freeze({
	table.freeze({ 1, 2, 3, 4, 5 }),
	table.freeze({ 2, 2, 3, 4, 5 }),
	table.freeze({ 2, 3, 3, 4, 5 }),
	table.freeze({ 3, 3, 4, 5, 6 }),
})

const LegacyLegendaryPets: { [number]: string } = table.freeze({
	[2] = "Crane",
	[3] = "Butterfly",
})

const RegionalPets: { [number]: { [string]: string } } = table.freeze({
	[2] = table.freeze({ Bat = "DesertBat" }),
	[3] = table.freeze({ Toucan = "HighlandToucan", UglyDuckling = "Wasp" }),
	[4] = table.freeze({ Bumblebee = "OceanBumblebee", Macaw = "IslandMacaw" }),
})

const Odds: { [EggRarity]: { number } } = table.freeze({
	Common = table.freeze({ 75.05, 20, 4, 0.9, 0.05 }),
	Rare = table.freeze({ 0, 80.1, 17, 2.8, 0.1 }),
	Epic = table.freeze({ 0, 0, 90.25, 9.5, 0.25 }),
	Legendary = table.freeze({ 0, 50, 30, 19.5, 0.5 }),
})

const MinimumTiers: { [EggRarity]: number } = table.freeze({
	Common = 1,
	Rare = 2,
	Epic = 3,
	Legendary = 2,
})

const Seconds: { [string]: number } = table.freeze({
	Common = 5,
	Rare = 20,
	Epic = 60,
	Legendary = 300,
})

const Multipliers: { number } = table.freeze({ 1, 6, 12, 18 })

const Sizes: { [string]: number } = table.freeze({
	Normal = 1,
	Large = 1.25,
	Huge = 1.6,
})

const Mutations: { MutationEntry } = table.freeze({
	table.freeze({ name = "Ordinary" :: Mutation, chance = 0.87, factor = 1 }),
	table.freeze({ name = "Silver" :: Mutation, chance = 0.06, factor = 1.5 }),
	table.freeze({ name = "Golden" :: Mutation, chance = 0.04, factor = 2.25 }),
	table.freeze({ name = "Diamond" :: Mutation, chance = 0.02, factor = 3 }),
	table.freeze({ name = "Rainbow" :: Mutation, chance = 0.01, factor = 4 }),
})

const MutationFactors: { [string]: number } = table.freeze({
	Ordinary = 1,
	Silver = 1.5,
	Golden = 2.25,
	Diamond = 3,
	Rainbow = 4,
})

const MutationIncomeFactors = {} :: { [string]: number }
for MutationKey: string, Factor: number in pairs(MutationFactors) do
	MutationIncomeFactors[MutationKey] = 1 + (Factor - 1) * 3 + (if MutationKey == "Ordinary" then 0 else 0.5)
end
table.freeze(MutationIncomeFactors)

const WeightTiers: { [string]: WeightTierBand } = table.freeze({
	Normal = table.freeze({ chance = 0.85, exponent = 1.5, weight = table.freeze({ 1, 2 }), scale = table.freeze({ 1, 1.4 }), income = table.freeze({ 1, 1.3 }) }),
	Large = table.freeze({ chance = 0.11, exponent = 2, weight = table.freeze({ 2.5, 3.5 }), scale = table.freeze({ 1.7, 2.1 }), income = table.freeze({ 1.4, 2 }) }),
	Huge = table.freeze({ chance = 0.04, exponent = 3, weight = table.freeze({ 4.2, 6 }), scale = table.freeze({ 2.4, 3 }), income = table.freeze({ 2.1, 3.5 }) }),
})

const PenCapacities: { number } = table.freeze({ 5, 6, 7, 8, 9, 10, 11, 12 })
const MaximumCapacity = PenCapacities[#PenCapacities]

const Template: Data = {
	nextId = 1,
	capacity = PenCapacities[1],
	eggs = {},
	pets = {},
	discovered = {},
	equippedTrail = 0,
	unreadTrails = 0,
	trailGuideCompleted = false,
}

const Configs = table.freeze({
	rewardOrigins = RewardOrigins,
	rarities = Rarities,
	eggRarities = EggRarities,
	premiumRarities = PremiumRarities,
	zoneNames = ZoneNames,
	weightTierNames = WeightTierNames,
	premiumOdds = PremiumOdds,
	zoneTierMaps = ZoneTierMaps,
	legacyLegendaryPets = LegacyLegendaryPets,
	regionalPets = RegionalPets,
	odds = Odds,
	minimumTiers = MinimumTiers,
	seconds = Seconds,
	multipliers = Multipliers,
	sizes = Sizes,
	mutations = Mutations,
	mutationFactors = MutationFactors,
	mutationIncomeFactors = MutationIncomeFactors,
	weightTiers = WeightTiers,
	penCapacities = PenCapacities,
	maximumCapacity = MaximumCapacity,
	growAllProductId = GROW_ALL_PRODUCT_ID,
	carryScale = CARRY_SCALE,
	plantedScale = PLANTED_SCALE,
	rockingAngle = ROCKING_ANGLE,
	hatchSeconds = HATCH_SECONDS,
	petRevealSeconds = PET_REVEAL_SECONDS,
	petRevealHoldSeconds = PET_REVEAL_HOLD_SECONDS,
	petAbsorbSeconds = PET_ABSORB_SECONDS,
	template = Template,
})

return Configs
