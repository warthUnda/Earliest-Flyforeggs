--!strict
--!native
--!optimize 2

-- Libraries --
const Configs = require(script:WaitForChild("Configs"))
const EggPetCatalog = require(script:WaitForChild("EggPetCatalog"))
const EggPetPools = require(script:WaitForChild("EggPetPools"))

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

-- Tables --
const Info = {}

-- Functions --

-- ============================================================================
-- 1. EGG & PET INFO ACCESSORS
-- ============================================================================

--[=[
	Returns the frozen list of valid reward origins (`Earned`, `Paid`, `Unknown`).
	@return { RewardOrigin }
]=]
function Info.getRewardOrigins(): { RewardOrigin }
	return EggPetPools.rewardOrigins
end

--[=[
	Returns the frozen ordered list of pet rarity tiers.
	@return { PetRarity }
]=]
function Info.getRarities(): { PetRarity }
	return EggPetPools.rarities
end

--[=[
	Returns the frozen zone-by-tier species pool table.
	@return { { { string } } }
]=]
function Info.getPools(): { { { string } } }
	return EggPetPools.pools
end

--[=[
	Returns the frozen zone tier mapping table.
	@return { { number } }
]=]
function Info.getZoneTierMaps(): { { number } }
	return EggPetPools.zoneTierMaps
end

--[=[
	Returns the frozen premium egg rarity probability map.
	@return { [string]: number }
]=]
function Info.getPremiumOdds(): { [string]: number }
	return EggPetPools.premiumOdds
end

--[=[
	Returns the frozen premium egg species pools keyed by rarity.
	@return { [string]: { string } }
]=]
function Info.getPremiumPools(): { [string]: { string } }
	return EggPetPools.premiumPools
end

--[=[
	Returns the frozen species-to-zone index lookup table.
	@return { [string]: number }
]=]
function Info.getPetZones(): { [string]: number }
	return EggPetPools.petZones
end

--[=[
	Returns the frozen `Core/info/Configs` table.
	@return typeof(Configs)
]=]
function Info.getConfigs(): typeof(Configs)
	return Configs
end

--[=[
	Returns the frozen `EggPetCatalog` module table.
	@return typeof(EggPetCatalog)
]=]
function Info.getCatalog(): typeof(EggPetCatalog)
	return EggPetCatalog
end

--[=[
	Returns the full aggregated `EggPetPools` info table.
	@return typeof(EggPetPools)
]=]
function Info.getAll(): typeof(EggPetPools)
	return EggPetPools
end

return table.freeze(Info)
