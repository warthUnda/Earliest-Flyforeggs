--!strict
--!native
--!optimize 2

-- Libraries --
const Configs = require(script.Parent:WaitForChild("Configs"))
const EggPetCatalog = require(script.Parent:WaitForChild("EggPetCatalog"))
const Pools = require(script.Parent:WaitForChild("Pools"))

-- Configs --
export type EggRarity = EggPetCatalog.EggRarity
export type PetRarity = EggPetCatalog.PetRarity
export type Mutation = EggPetCatalog.Mutation
export type WeightTier = EggPetCatalog.WeightTier
export type RewardOrigin = EggPetCatalog.RewardOrigin
export type PetDefinition = EggPetCatalog.PetDefinition
export type Traits = EggPetCatalog.Traits
export type Placement = EggPetCatalog.Placement
export type Egg = EggPetCatalog.Egg
export type Pet = EggPetCatalog.Pet
export type PendingFusion = EggPetCatalog.PendingFusion
export type PendingApex = EggPetCatalog.PendingApex
export type Data = EggPetCatalog.Data
export type MutationEntry = Configs.MutationEntry
export type WeightTierBand = Configs.WeightTierBand

-- Tables --
const PetZones = {} :: { [string]: number }
const PremiumPools: { [string]: { string } } = {
	Legendary = {},
	Mythic = {},
	Divine = {},
}

for ZoneIndex: number, ZoneTiers: { { string } } in ipairs(Pools) do
	for _, SpeciesPool: { string } in ipairs(ZoneTiers) do
		for _, SpeciesName: string in ipairs(SpeciesPool) do
			PetZones[SpeciesName] = ZoneIndex
			const SpeciesRarity = EggPetCatalog.pets[SpeciesName].rarity
			const TargetPremiumPool = PremiumPools[SpeciesRarity]
			if TargetPremiumPool and ZoneIndex > 1 and SpeciesName ~= "Butterfly" and SpeciesName ~= "Crane" then
				table.insert(TargetPremiumPool, SpeciesName)
			end
		end
	end
end

for _, TargetPool: { string } in pairs(PremiumPools) do
	table.sort(TargetPool)
	table.freeze(TargetPool)
end
table.freeze(PremiumPools)
table.freeze(PetZones)

const EggPetPools = table.freeze({
	configs = Configs,
	catalog = EggPetCatalog,
	pets = EggPetCatalog.pets,
	baseIncomes = EggPetCatalog.baseIncomes,
	baseWeights = EggPetCatalog.baseWeights,
	displayName = EggPetCatalog.displayName,
	rewardOrigins = Configs.rewardOrigins,
	rarities = Configs.rarities,
	pools = Pools,
	zoneTierMaps = Configs.zoneTierMaps,
	premiumOdds = Configs.premiumOdds,
	premiumPools = PremiumPools,
	petZones = PetZones,
	legacyLegendaryPets = Configs.legacyLegendaryPets,
	regionalPets = Configs.regionalPets,
	odds = Configs.odds,
	minimumTiers = Configs.minimumTiers,
	seconds = Configs.seconds,
	multipliers = Configs.multipliers,
	sizes = Configs.sizes,
	mutations = Configs.mutations,
	mutationFactors = Configs.mutationFactors,
	mutationIncomeFactors = Configs.mutationIncomeFactors,
	weightTiers = Configs.weightTiers,
	hatchSeconds = Configs.hatchSeconds,
	petRevealSeconds = Configs.petRevealSeconds,
	petRevealHoldSeconds = Configs.petRevealHoldSeconds,
	petAbsorbSeconds = Configs.petAbsorbSeconds,
	penCapacities = Configs.penCapacities,
	maximumCapacity = Configs.maximumCapacity,
	growAllProductId = Configs.growAllProductId,
	carryScale = Configs.carryScale,
	plantedScale = Configs.plantedScale,
	rockingAngle = Configs.rockingAngle,
	template = Configs.template,
})

return EggPetPools
