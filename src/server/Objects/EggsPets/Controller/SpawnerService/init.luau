--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const EggsPetsShared = SharedFolder:WaitForChild("Utilities"):WaitForChild("EggsPets") :: Folder

-- Libraries --
const EggPetPools = require(EggsPetsShared:WaitForChild("info"):WaitForChild("EggPetPools"))
const EggPetRollHelper = require(EggsPetsShared:WaitForChild("Rewards"):WaitForChild("EggPetRollHelper"))
const PetTraitFinishHelper = require(EggsPetsShared:WaitForChild("Changer"):WaitForChild("PetTraitFinishHelper"))
const NestSpawns = require(script:WaitForChild("NestSpawns"))
const AssetHelper = require(script:WaitForChild("EggPetsAssetHelper"))
const CreationHelper = require(script:WaitForChild("EggPetsCreationHelper"))
const RecordHelper = require(script:WaitForChild("EggPetsRecordHelper"))

-- Configs --
export type EggRarity = EggPetPools.EggRarity
export type Mutation = EggPetPools.Mutation
export type WeightTier = EggPetPools.WeightTier
export type Egg = EggPetPools.Egg
export type CreationContext = CreationHelper.CreationContext

export type RolledEggTraits = {
	rarity: EggRarity,
	mutation: Mutation,
	weightTier: WeightTier,
	sizeMultiplier: number,
	weightRoll: number,
}

export type ServiceApi = {
	StartWorldSpawns: () -> (),
	EnsureStarterNest: (targetPlayer: Player) -> Model?,
	RollEggTraits: (rarity: EggRarity, rng: Random?) -> RolledEggTraits,
	ApplyRarityVisuals: (eggModel: Instance, mutation: Mutation) -> (),
	BuildEggModel: (eggRecord: Egg) -> Model,
	CreateEggRecord: (
		context: CreationContext,
		targetPlayer: Player,
		zone: number,
		rarity: EggRarity,
		sizeVariant: WeightTier,
		sizeMultiplier: number,
		fullScale: number,
		placement: CFrame,
		mutation: Mutation,
		weightRoll: number,
		premiumPet: string?
	) -> Egg?,
	CanPlaceEgg: (
		context: CreationContext,
		targetPlayer: Player,
		carried: Model,
		placement: CFrame,
		fullScale: number
	) -> boolean,
	PlaceWorldEgg: (
		context: CreationContext,
		targetPlayer: Player,
		carried: Model,
		placement: CFrame,
		fullScale: number
	) -> boolean,
	PlaceSavedEgg: (
		context: CreationContext,
		targetPlayer: Player,
		eggId: string,
		kind: "Fusion" | "Apex",
		carried: Model,
		placement: CFrame,
		fullScale: number
	) -> boolean,
	ProjectEggModel: typeof(RecordHelper.ProjectEggModel),
}

-- Variables --
const DefaultRng = Random.new()

-- Tables --
const SpawnerService = {}

-- Functions --

-- ============================================================================
-- 1. WORLD NEST SPAWNING, RARITY/TRAIT ROLLING & EGG MODEL CREATION
-- ============================================================================

--[=[
	Starts world nest spawning across all authored course spawn points and distant egg replication.
]=]
function SpawnerService.StartWorldSpawns()
	NestSpawns.start()
end

--[=[
	Ensures a private onboarding starter nest exists for `targetPlayer`.
	@param targetPlayer Player -- Player needing a starter nest.
	@return Model? -- Starter nest model if provisioned.
]=]
function SpawnerService.EnsureStarterNest(targetPlayer: Player): Model?
	return NestSpawns.ensureStarter(targetPlayer)
end

--[=[
	Rolls mutation, weight tier, size multiplier, and weight scalar for a newly spawned egg.
	@param rarity EggRarity -- Egg rarity tier.
	@param rng Random? -- Optional RNG instance (defaults to shared service RNG).
	@return RolledEggTraits -- Rolled trait bundle.
]=]
function SpawnerService.RollEggTraits(rarity: EggRarity, rng: Random?): RolledEggTraits
	const Generator = rng or DefaultRng
	const MutationName = EggPetRollHelper.rollMutation(Generator:NextNumber())
	const WeightTierName = EggPetRollHelper.rollWeightTier(Generator:NextNumber())
	const SizeMultiplier = EggPetPools.sizes[WeightTierName] or 1
	return {
		rarity = rarity,
		mutation = MutationName,
		weightTier = WeightTierName,
		sizeMultiplier = SizeMultiplier,
		weightRoll = Generator:NextNumber(),
	}
end

--[=[
	Applies 3D rarity/mutation visual finishes (Silver, Golden, Diamond, Rainbow) to an egg model.
	@param eggModel Instance -- Target egg model or part root.
	@param mutation Mutation -- Mutation tier to apply.
]=]
function SpawnerService.ApplyRarityVisuals(eggModel: Instance, mutation: Mutation)
	PetTraitFinishHelper.apply(eggModel, mutation)
end

--[=[
	Builds a scaled, mutation-applied egg Model from an `Egg` data record.
	@param eggRecord Egg -- Egg data record.
	@return Model -- Constructed egg Model ready for carrying or station projection.
]=]
function SpawnerService.BuildEggModel(eggRecord: Egg): Model
	return AssetHelper.BuildEggModel(eggRecord)
end

--[=[
	Creates a rolled `Egg` data record with species, traits, and incubation timing.
]=]
function SpawnerService.CreateEggRecord(
	context: CreationContext,
	targetPlayer: Player,
	zone: number,
	rarity: EggRarity,
	sizeVariant: WeightTier,
	sizeMultiplier: number,
	fullScale: number,
	placement: CFrame,
	mutation: Mutation,
	weightRoll: number,
	premiumPet: string?
): Egg?
	return CreationHelper.MakeEgg(
		context,
		targetPlayer,
		zone,
		rarity,
		sizeVariant,
		sizeMultiplier,
		fullScale,
		placement,
		mutation,
		weightRoll,
		premiumPet
	)
end

--[=[
	Checks whether a carried egg fits inside the player's station GrowPatch without overlap.
]=]
function SpawnerService.CanPlaceEgg(
	context: CreationContext,
	targetPlayer: Player,
	carried: Model,
	placement: CFrame,
	fullScale: number
): boolean
	return CreationHelper.CanPlace(context, targetPlayer, carried, placement, fullScale)
end

--[=[
	Plants a carried world egg onto the player's station GrowPatch.
]=]
function SpawnerService.PlaceWorldEgg(
	context: CreationContext,
	targetPlayer: Player,
	carried: Model,
	placement: CFrame,
	fullScale: number
): boolean
	return CreationHelper.PlaceWorldEgg(context, targetPlayer, carried, placement, fullScale)
end

--[=[
	Plants a saved pending Fusion or Apex egg onto the player's station GrowPatch.
]=]
function SpawnerService.PlaceSavedEgg(
	context: CreationContext,
	targetPlayer: Player,
	eggId: string,
	kind: "Fusion" | "Apex",
	carried: Model,
	placement: CFrame,
	fullScale: number
): boolean
	return CreationHelper.PlaceSavedEgg(context, targetPlayer, eggId, kind, carried, placement, fullScale)
end

SpawnerService.ProjectEggModel = RecordHelper.ProjectEggModel

return table.freeze(SpawnerService)
