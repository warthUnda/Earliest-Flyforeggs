--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const ServerScriptService = game:GetService("ServerScriptService") :: ServerScriptService
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const EggsPetsCore = SharedFolder:WaitForChild("Utilities"):WaitForChild("EggsPets") :: Folder

const ServerRoot = ServerScriptService:WaitForChild("Server") :: Folder
const ObjectsFolder = ServerRoot:WaitForChild("Objects") :: Folder
const ProgressionController = ObjectsFolder:WaitForChild("Progression"):WaitForChild("Controller") :: Folder

-- Libraries --
const EggPetPools = require(EggsPetsCore.info.EggPetPools)
const EggPetRollHelper = require(EggsPetsCore.Rewards.EggPetRollHelper)
const EggPetIncomeHelper = require(EggsPetsCore.Rewards.EggPetIncomeHelper)
const EggPetMigrateHelper = require(EggsPetsCore.Changer.EggPetMigrateHelper)
const PlacementRules = require(EggsPetsCore:WaitForChild("InputEntry"):WaitForChild("PlacementValidator"))
const FusionRules = require(EggsPetsCore:WaitForChild("Changer"):WaitForChild("FusionRules"))
const BossProgress = require(ProgressionController:WaitForChild("BossProgress"))
const AssetHelper = require(script.Parent:WaitForChild("EggPetsAssetHelper"))

-- Configs --
type Projection = AssetHelper.Projection

export type CreationContext = {
	projections: { [Player]: Projection },
	templates: { [string]: Model },
	rng: Random,
	hasClips: () -> boolean,
	isBusy: (Player) -> boolean,
	selectPet: (Player, string?) -> (),
	reconcile: (Player, string?) -> (),
	restoreFusion: (Player, Model?) -> boolean,
}

-- Tables --
const EggPetsCreationHelper = {}

-- Functions --

-- ============================================================================
-- 1. EGG RECORD CREATION & GROW-PATCH PLANTING
-- ============================================================================

--[=[
	Constructs a rolled Egg data record with traits, maturity timestamp, and patch pose.

	@param Context CreationContext -- EggPets controller state bindings.
	@param TargetPlayer Player -- Owning player.
	@param Zone number -- Course zone index (1..4).
	@param Rarity EggPetPools.EggRarity -- Base egg rarity.
	@param SizeVariant EggPetPools.WeightTier -- Size tier.
	@param SizeMultiplier number -- Size multiplier.
	@param FullScale number -- Mature egg scale.
	@param Placement CFrame -- Patch-local placement CFrame.
	@param Mutation EggPetPools.Mutation -- Rolled mutation.
	@param WeightRoll number -- Rolled weight scalar [0, 1].
	@param PremiumPet string? -- Optional explicit pet species override.
	@return EggPetPools.Egg? -- Rolled egg record, or nil if template missing.
]=]
function EggPetsCreationHelper.MakeEgg(
	Context: CreationContext,
	TargetPlayer: Player,
	Zone: number,
	Rarity: EggPetPools.EggRarity,
	SizeVariant: EggPetPools.WeightTier,
	SizeMultiplier: number,
	FullScale: number,
	Placement: CFrame,
	Mutation: EggPetPools.Mutation,
	WeightRoll: number,
	PremiumPet: string?
): EggPetPools.Egg?
	const ChosenPet = PremiumPet
		or EggPetRollHelper.choose(Zone, Rarity, Context.rng:NextNumber(), Context.rng:NextNumber(), BossProgress.hatchLuck(TargetPlayer))
	if not Context.templates[ChosenPet] then
		return nil
	end
	const Now = Workspace:GetServerTimeNow()
	const Data = BossProgress.dataOf(TargetPlayer)
	const GrowthRate = if Data and BossProgress.passBonus(TargetPlayer, Data.Entitlements.Growth) then 2.5 else 1
	const Outcome = EggPetRollHelper.traits(ChosenPet, SizeVariant, WeightRoll, Mutation)
	const _: number, Yaw: number = Placement:ToOrientation()
	return {
		premium = if PremiumPet then true else nil,
		rewardOrigin = "Earned",
		growthRate = GrowthRate,
		zone = Zone,
		rarity = Rarity,
		sizeVariant = SizeVariant,
		sizeMultiplier = SizeMultiplier,
		fullScale = FullScale,
		placedAt = Now,
		readyAt = Now + EggPetIncomeHelper.duration(Zone, Rarity) / GrowthRate,
		placement = { x = Placement.X, y = Placement.Y, z = Placement.Z, yaw = Yaw },
		pet = ChosenPet,
		mutation = Outcome.mutation,
		weightTier = Outcome.weightTier,
		weightKg = Outcome.weightKg,
		scaleMultiplier = Outcome.scaleMultiplier,
		incomeFactor = Outcome.incomeFactor,
	}
end

--[=[
	Checks whether a carried egg fits inside the station's GrowPatch without overlapping
	any existing planted eggs.

	@param Context CreationContext -- EggPets controller state bindings.
	@param TargetPlayer Player -- Player placing the egg.
	@param Carried Model -- Carried egg visual model.
	@param Placement CFrame -- Patch-local placement pose.
	@param FullScale number -- Mature egg scale multiplier.
	@return boolean -- True when placement is unobstructed.
]=]
function EggPetsCreationHelper.CanPlace(
	Context: CreationContext,
	TargetPlayer: Player,
	Carried: Model,
	Placement: CFrame,
	FullScale: number
): boolean
	const Data = BossProgress.dataOf(TargetPlayer)
	const ActiveProjection = Context.projections[TargetPlayer]
	if not Data or not ActiveProjection or not Context.hasClips() or Carried.Parent ~= TargetPlayer.Character then
		return false
	end

	const Bounds: CFrame, Size: Vector3 = Carried:GetBoundingBox()
	const Relative = Carried:GetPivot():ToObjectSpace(Bounds)
	const Ratio = FullScale * EggPetPools.plantedScale / Carried:GetScale()
	const Center: Vector2, Extent: Vector2 = PlacementRules.footprint(Placement * (Relative.Rotation + Relative.Position * Ratio), Size * Ratio)
	const Half = ActiveProjection.patch.Size / 2
	if math.abs(Center.X) > Half.X + 0.001 or math.abs(Center.Y) > Half.Z + 0.001 then
		return false
	end

	for ExistingId: string in Data.EggPets.eggs do
		const ExistingModel = ActiveProjection.eggs:FindFirstChild(ExistingId)
		const OtherCenter = if ExistingModel then ExistingModel:GetAttribute("PlacementCenter") else nil
		const OtherExtent = if ExistingModel then ExistingModel:GetAttribute("PlacementExtent") else nil
		if typeof(OtherCenter) ~= "Vector2" or typeof(OtherExtent) ~= "Vector2" or PlacementRules.overlaps(Center, Extent, OtherCenter, OtherExtent) then
			return false
		end
	end
	return true
end

--[=[
	Validates and plants a captured world/starter nest egg onto the player's GrowPatch.

	@param Context CreationContext -- EggPets controller state bindings.
	@param TargetPlayer Player -- Player placing the egg.
	@param Carried Model -- Carried egg model.
	@param SourceNest Model -- Reserved source nest model.
	@param Placement CFrame -- Patch-local placement pose.
	@param FullScale number -- Mature egg scale multiplier.
	@return string? -- Newly planted egg ID, or nil if invalid.
]=]
function EggPetsCreationHelper.PlaceWorldEgg(
	Context: CreationContext,
	TargetPlayer: Player,
	Carried: Model,
	SourceNest: Model,
	Placement: CFrame,
	FullScale: number
): string?
	const Data = BossProgress.dataOf(TargetPlayer)
	const Zone = SourceNest:GetAttribute("EggNumber")
	const Rarity = SourceNest:GetAttribute("EggRarity")
	const SizeVariant = SourceNest:GetAttribute("EggSizeVariant")
	const SizeMultiplier = SourceNest:GetAttribute("EggSizeMultiplier")
	const Mutation = SourceNest:GetAttribute("Mutation")
	const WeightRoll = SourceNest:GetAttribute("WeightRoll")
	if
		not Data
		or type(Zone) ~= "number"
		or Zone % 1 ~= 0
		or Zone < 1
		or Zone > 4
		or (Rarity ~= "Common" and Rarity ~= "Rare" and Rarity ~= "Epic" and Rarity ~= "Legendary")
		or type(SizeVariant) ~= "string"
		or type(SizeMultiplier) ~= "number"
		or EggPetPools.sizes[SizeVariant] ~= SizeMultiplier
		or type(Mutation) ~= "string"
		or EggPetPools.mutationFactors[Mutation] == nil
		or type(WeightRoll) ~= "number"
		or WeightRoll ~= WeightRoll
		or WeightRoll < 0
		or WeightRoll > 1
		or FullScale <= 0
		or FullScale >= math.huge
		or FullScale ~= FullScale
		or not AssetHelper.EggTemplate(Rarity :: EggPetPools.EggRarity, Zone)
		or Data.EggPets.nextId >= 9007199254740991
		or not EggPetsCreationHelper.CanPlace(Context, TargetPlayer, Carried, Placement, FullScale)
	then
		return nil
	end

	const CreatedEgg = EggPetsCreationHelper.MakeEgg(
		Context,
		TargetPlayer,
		Zone,
		Rarity :: EggPetPools.EggRarity,
		SizeVariant :: EggPetPools.WeightTier,
		SizeMultiplier,
		FullScale,
		Placement,
		Mutation :: EggPetPools.Mutation,
		WeightRoll,
		nil
	)
	if not CreatedEgg then
		return nil
	end
	if SourceNest:GetAttribute("OnboardingOwnerUserId") == TargetPlayer.UserId then
		CreatedEgg.readyAt = CreatedEgg.placedAt + 3
	end

	const EggId = tostring(Data.EggPets.nextId)
	Data.EggPets.eggs[EggId] = CreatedEgg
	Data.EggPets.nextId += 1
	BossProgress.onboardingEvent(TargetPlayer, "EggPlaced", EggId)
	BossProgress.save(TargetPlayer)
	task.defer(Context.reconcile, TargetPlayer, EggId)
	return EggId
end

--[=[
	Plants a carried pending Apex or Fusion egg onto the player's GrowPatch.

	@param Context CreationContext -- EggPets controller state bindings.
	@param TargetPlayer Player -- Player placing the egg.
	@param Carried Model -- Carried egg model.
	@param EggId string -- Pending egg ID.
	@param Placement CFrame -- Patch-local placement pose.
	@param IsApex boolean -- True for pendingApex, false for pendingFusion.
	@return string? -- Planted egg ID on success.
]=]
function EggPetsCreationHelper.PlaceSavedEgg(
	Context: CreationContext,
	TargetPlayer: Player,
	Carried: Model,
	EggId: string,
	Placement: CFrame,
	IsApex: boolean
): string?
	const Data = BossProgress.dataOf(TargetPlayer)
	const PendingRecord = if Data then (if IsApex then Data.EggPets.pendingApex else Data.EggPets.pendingFusion) else nil
	if not Data or not PendingRecord or PendingRecord.id ~= EggId or Carried:GetAttribute("EggId") ~= EggId or not EggPetsCreationHelper.CanPlace(Context, TargetPlayer, Carried, Placement, PendingRecord.egg.fullScale) then
		return nil
	end

	const _: number, Yaw: number = Placement:ToOrientation()
	const PoseRecord = { x = Placement.X, y = Placement.Y, z = Placement.Z, yaw = Yaw }
	const GrowthRate = if BossProgress.passBonus(TargetPlayer, Data.Entitlements.Growth) then 2.5 else 1
	const Placed = if IsApex
		then EggPetMigrateHelper.placeApex(Data.EggPets, EggId, PoseRecord, Workspace:GetServerTimeNow(), GrowthRate)
		else FusionRules.placePending(Data.EggPets, EggId, PoseRecord, Workspace:GetServerTimeNow(), GrowthRate)
	if not Placed then
		return nil
	end

	if IsApex then
		TargetPlayer:SetAttribute("ApexEggId", nil)
		TargetPlayer:SetAttribute("ApexEggZone", nil)
		TargetPlayer:SetAttribute("ApexEggRarity", nil)
		TargetPlayer:SetAttribute("ApexEggMutation", nil)
		BossProgress.onboardingEvent(TargetPlayer, "EggPlaced", EggId)
	end
	BossProgress.save(TargetPlayer)
	task.defer(Context.reconcile, TargetPlayer, EggId)
	return EggId
end

return EggPetsCreationHelper
