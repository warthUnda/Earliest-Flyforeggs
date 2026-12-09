--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const ServerScriptService = game:GetService("ServerScriptService") :: ServerScriptService
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const SharedUtilities = SharedFolder:WaitForChild("Utilities") :: Folder
const ApexBirdsCore = SharedUtilities:WaitForChild("ApexBirds"):WaitForChild("Core") :: Folder
const EconomyCore = SharedUtilities:WaitForChild("Economy"):WaitForChild("Core") :: Folder
const EggsPetsCore = SharedUtilities:WaitForChild("EggsPets") :: Folder

const ServerRoot = ServerScriptService:WaitForChild("Server") :: Folder
const ObjectsFolder = ServerRoot:WaitForChild("Objects") :: Folder
const ProgressionController = ObjectsFolder:WaitForChild("Progression"):WaitForChild("Controller") :: Folder

-- Libraries --
const EggPetPools = require(EggsPetsCore.info.EggPetPools)
const EggPetRollHelper = require(EggsPetsCore.Rewards.EggPetRollHelper)
const EggPetValidationHelper = require(EggsPetsCore.InputEntry.EggPetValidationHelper)
const ApexRules = require(ApexBirdsCore:WaitForChild("ApexBirdRules"))
const FusionRules = require(EggsPetsCore:WaitForChild("Changer"):WaitForChild("FusionRules"))
const CommerceRules = require(EconomyCore:WaitForChild("CommerceRules"))
const BossProgress = require(ProgressionController:WaitForChild("BossProgress"))
const ProgressAnalytics = require(ProgressionController:WaitForChild("ProgressAnalytics"))
const DeliveryState = require(script.Parent.Parent:WaitForChild("DeliveryState"))
const AssetHelper = require(script.Parent.Parent:WaitForChild("SpawnerService"):WaitForChild("EggPetsAssetHelper"))
const CreationHelper = require(script.Parent.Parent:WaitForChild("SpawnerService"):WaitForChild("EggPetsCreationHelper"))

-- Configs --
type CreationContext = CreationHelper.CreationContext

-- Tables --
const EggPetsRewardHelper = {}

-- Functions --

-- ============================================================================
-- 1. REWARD, FUSION, PREMIUM & APEX EGG PREPARATION
-- ============================================================================

--[=[
	Finds a free spot on the player's GrowPatch and constructs a Legendary or Premium reward egg.

	@param Context CreationContext -- EggPets controller state bindings.
	@param TargetPlayer Player -- Player claiming the reward egg.
	@param Zone number -- Egg zone index (1..4).
	@param PremiumPet string? -- Optional guaranteed premium species name.
	@return EggPetPools.Egg? -- Prepared egg data record.
	@return string? -- Failure reason when unavailable.
]=]
function EggPetsRewardHelper.PrepareReward(
	Context: CreationContext,
	TargetPlayer: Player,
	Zone: number,
	PremiumPet: string?
): (EggPetPools.Egg?, string?)
	const Data = BossProgress.dataOf(TargetPlayer)
	const ActiveProjection = Context.projections[TargetPlayer]
	const Rarity: EggPetPools.EggRarity = "Legendary"
	const Source = AssetHelper.EggTemplate(Rarity, Zone, PremiumPet ~= nil)
	if not Data or not ActiveProjection or not Context.hasClips() or TargetPlayer:GetAttribute("UiAtStation") ~= true or Context.isBusy(TargetPlayer) then
		return nil, "Return to your station before claiming the egg."
	end
	if not Source or not (Source:IsA("Model") or Source:IsA("BasePart")) or Data.EggPets.nextId >= 9007199254740991 then
		return nil, "Your reward egg is not available yet."
	end
	for ExistingId: string in Data.EggPets.eggs do
		if not ActiveProjection.eggs:FindFirstChild(ExistingId) then
			return nil, "Your egg patch is still loading. Please try again."
		end
	end

	const ProbeModel = Instance.new("Model")
	const Visual: Instance = Source:Clone()
	Visual.Parent = ProbeModel
	const Primary = assert(ProbeModel:FindFirstChildWhichIsA("BasePart", true), "Egg has no real visual part")
	Primary.PivotOffset = Primary.CFrame:ToObjectSpace(ProbeModel:GetPivot())
	ProbeModel.PrimaryPart = Primary
	ProbeModel:ScaleTo(EggPetPools.plantedScale)
	ProbeModel:PivotTo(ActiveProjection.patch.CFrame)

	const Grounded: Vector3?, Bounds: CFrame? = AssetHelper.PlacementCenter(ProbeModel, ActiveProjection, nil, true)
	if not Grounded or not Bounds then
		ProbeModel:Destroy()
		return nil, "Make room on your egg patch before claiming."
	end
	const Placement = ActiveProjection.patch.CFrame:ToObjectSpace(ProbeModel:GetPivot()) + (Grounded - Bounds.Position)
	ProbeModel:Destroy()

	const Mutation: EggPetPools.Mutation = if PremiumPet then EggPetRollHelper.rollMutation(Context.rng:NextNumber()) else "Ordinary"
	const WeightTier: EggPetPools.WeightTier = if PremiumPet then EggPetRollHelper.rollWeightTier(Context.rng:NextNumber()) else "Normal"
	const CreatedEgg = CreationHelper.MakeEgg(Context, TargetPlayer, Zone, Rarity, WeightTier, EggPetPools.sizes[WeightTier], 1, Placement, Mutation, Context.rng:NextNumber(), PremiumPet)
	return CreatedEgg, nil
end

--[=[
	Prepares a fusion output egg record and carryable visual model for an idle player at station.

	@param Context CreationContext -- EggPets controller state bindings.
	@param TargetPlayer Player -- Player fusing pets.
	@param Zone number -- Output zone index.
	@param PetName string -- Rolled output species name.
	@param Rarity EggPetPools.PetRarity -- Rolled output rarity.
	@param OneIn number -- Rounded fusion odds denominator.
	@return EggPetPools.Egg? -- Prepared fusion egg record.
	@return Model? -- Prepared fusion egg visual model.
]=]
function EggPetsRewardHelper.PrepareFusion(
	Context: CreationContext,
	TargetPlayer: Player,
	Zone: number,
	PetName: string,
	Rarity: EggPetPools.PetRarity,
	OneIn: number
): (EggPetPools.Egg?, Model?)
	const Data = BossProgress.dataOf(TargetPlayer)
	const ActiveProjection = Context.projections[TargetPlayer]
	const Character = TargetPlayer.Character
	const Root = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
	const Humanoid = if Character then Character:FindFirstChildOfClass("Humanoid") else nil
	const BaseTierIndex = math.min(4, table.find(EggPetPools.rarities, Rarity) :: number)
	const BaseRarity = EggPetPools.rarities[BaseTierIndex] :: EggPetPools.EggRarity
	const Source = AssetHelper.EggTemplate(BaseRarity, Zone)
	if
		not Data
		or Data.EggPets.pendingFusion
		or Data.EggPets.pendingApex
		or not ActiveProjection
		or not Context.hasClips()
		or not Root
		or not Root:IsA("BasePart")
		or not Humanoid
		or Humanoid.Health <= 0
		or TargetPlayer:GetAttribute("UiAtStation") ~= true
		or Context.isBusy(TargetPlayer)
		or not Source
		or not (Source:IsA("Model") or Source:IsA("BasePart"))
		or Data.EggPets.nextId >= 9007199254740991
	then
		return nil, nil
	end

	const WeightTier: EggPetPools.WeightTier = EggPetRollHelper.rollWeightTier(Context.rng:NextNumber())
	const CreatedEgg = CreationHelper.MakeEgg(
		Context,
		TargetPlayer,
		Zone,
		BaseRarity,
		WeightTier,
		EggPetPools.sizes[WeightTier],
		1,
		ActiveProjection.patch.CFrame:ToObjectSpace(Root.CFrame),
		EggPetRollHelper.rollMutation(Context.rng:NextNumber()),
		Context.rng:NextNumber(),
		PetName
	)
	if not CreatedEgg then
		return nil, nil
	end
	CreatedEgg.premium, CreatedEgg.fusionRarity, CreatedEgg.fusionOneIn = nil, Rarity, OneIn
	return CreatedEgg, AssetHelper.BuildEggModel(CreatedEgg)
end

--[=[
	Secures an intercepted Apex egg into the player's pendingApex profile slot.

	@param Context CreationContext -- EggPets controller state bindings.
	@param TargetPlayer Player -- Gliding player claiming the Apex egg.
	@param Zone number -- Apex route zone (1..4).
	@param Rarity EggPetPools.EggRarity -- Apex egg rarity (Epic or Legendary).
	@param Mutation EggPetPools.Mutation -- Rolled mutation.
	@param WeightRoll number? -- Optional pre-rolled weight scalar [0, 1].
	@return string? -- Pending Apex egg ID on success.
]=]
function EggPetsRewardHelper.SecureApex(
	Context: CreationContext,
	TargetPlayer: Player,
	Zone: number,
	Rarity: EggPetPools.EggRarity,
	Mutation: EggPetPools.Mutation,
	WeightRoll: number?
): string?
	const Data = BossProgress.dataOf(TargetPlayer)
	if
		not Data
		or Data.EggPets.pendingApex
		or Data.EggPets.pendingFusion
		or DeliveryState.get().phaseOf(TargetPlayer) ~= nil
		or Zone % 1 ~= 0
		or Zone < 1
		or Zone > 4
		or (Rarity ~= "Epic" and Rarity ~= "Legendary")
		or EggPetPools.mutationFactors[Mutation] == nil
		or Data.EggPets.nextId >= 9007199254740991
		or not AssetHelper.EggTemplate(Rarity, Zone)
	then
		return nil
	end
	const Roll = WeightRoll or Context.rng:NextNumber()
	if Roll ~= Roll or Roll < 0 or Roll > 1 then
		return nil
	end
	const Tier: EggPetPools.WeightTier = ApexRules.weightTier(Context.rng:NextNumber())
	const CreatedEgg = CreationHelper.MakeEgg(Context, TargetPlayer, Zone, Rarity, Tier, EggPetPools.sizes[Tier], 1, CFrame.identity, Mutation, Roll, nil)
	if not CreatedEgg then
		return nil
	end

	const EggId = tostring(Data.EggPets.nextId)
	const Candidate = table.clone(Data.EggPets)
	Candidate.pendingApex, Candidate.nextId = { id = EggId, egg = CreatedEgg }, Candidate.nextId + 1
	if not EggPetValidationHelper.validate(Candidate) then
		return nil
	end

	Data.EggPets.pendingApex, Data.EggPets.nextId = Candidate.pendingApex, Candidate.nextId
	TargetPlayer:SetAttribute("ApexEggId", EggId)
	TargetPlayer:SetAttribute("ApexEggZone", Zone)
	TargetPlayer:SetAttribute("ApexEggRarity", Rarity)
	TargetPlayer:SetAttribute("ApexEggMutation", Mutation)
	ProgressAnalytics.egg(TargetPlayer, Zone)
	BossProgress.save(TargetPlayer)
	return EggId
end

--[=[
	Fuses three matching inactive pets into a carried fusion egg.

	@param Context CreationContext -- EggPets controller state bindings.
	@param TargetPlayer Player -- Player requesting fusion.
	@param Ids any -- Array of three pet IDs.
	@return boolean -- True when fusion succeeded.
	@return string -- Status message for UI feedback.
	@return string? -- Pending fusion egg ID on success.
]=]
function EggPetsRewardHelper.Fuse(Context: CreationContext, TargetPlayer: Player, Ids: any): (boolean, string, string?)
	const Data = BossProgress.dataOf(TargetPlayer)
	if not Data then
		return false, "Your pets are still loading.", nil
	end
	const SpeciesName: string?, Reason: string? = FusionRules.selection(Data.EggPets, Ids, Workspace:GetServerTimeNow(), TargetPlayer:GetAttribute("PaidRandomAllowed") == true)
	if not SpeciesName then
		return false, Reason or "Choose three matching pets.", nil
	end

	const OutputPet: string, Zone: number, Rarity: EggPetPools.PetRarity, OneIn: number = FusionRules.choose(SpeciesName, Context.rng:NextNumber(), Context.rng:NextNumber())
	const CreatedEgg: EggPetPools.Egg?, PreparedModel: Model? = EggPetsRewardHelper.PrepareFusion(Context, TargetPlayer, Zone, OutputPet, Rarity, OneIn)
	if not CreatedEgg or not PreparedModel then
		return false, "Your fusion egg is not ready. Return to your station and try again.", nil
	end
	if BossProgress.settlePetIncome(TargetPlayer) == nil then
		PreparedModel:Destroy()
		return false, "Your pet income is still loading.", nil
	end

	const EggId = FusionRules.commit(Data.EggPets, Ids, CreatedEgg, Workspace:GetServerTimeNow(), TargetPlayer:GetAttribute("PaidRandomAllowed") == true)
	if not EggId then
		PreparedModel:Destroy()
		return false, "Those pets could not be fused. Please try again.", nil
	end

	Context.selectPet(TargetPlayer, nil)
	BossProgress.save(TargetPlayer)
	Context.reconcile(TargetPlayer, nil)
	Context.restoreFusion(TargetPlayer, PreparedModel)
	return true, "Carry your " .. Rarity .. " Egg to the egg patch to place it!", EggId
end

--[=[
	Claims one EarnedPremiumEgg or Paid PremiumEgg onto an open spot on the player's GrowPatch.

	@param Context CreationContext -- EggPets controller state bindings.
	@param TargetPlayer Player -- Player claiming a Premium Egg.
	@return boolean -- True when planted.
	@return string -- Status message for UI feedback.
]=]
function EggPetsRewardHelper.ClaimPremium(Context: CreationContext, TargetPlayer: Player): (boolean, string)
	const Data = BossProgress.dataOf(TargetPlayer)
	if not Data then
		return false, "Your eggs are still loading."
	end
	const SourceField = CommerceRules.premiumSource(Data, TargetPlayer:GetAttribute("PaidRandomAllowed") == true)
	if not SourceField then
		return false, "You do not have a Premium Egg to place."
	end
	const PetName: string, Zone: number = EggPetRollHelper.choosePremium(Context.rng:NextNumber(), Context.rng:NextNumber())
	const CreatedEgg: EggPetPools.Egg?, Reason: string? = EggPetsRewardHelper.PrepareReward(Context, TargetPlayer, Zone, PetName)
	if not CreatedEgg then
		return false, Reason or "Your Premium Egg could not be placed."
	end

	const EggId = tostring(Data.EggPets.nextId)
	if SourceField == "PremiumEggs" then
		Data.PremiumEggs -= 1
	else
		Data.EarnedPremiumEggs -= 1
	end
	CreatedEgg.rewardOrigin = if SourceField == "PremiumEggs" then "Paid" else "Earned"
	Data.EggPets.eggs[EggId] = CreatedEgg
	Data.EggPets.nextId += 1
	TargetPlayer:SetAttribute("PremiumEggs", Data.PremiumEggs)
	TargetPlayer:SetAttribute("EarnedPremiumEggs", Data.EarnedPremiumEggs)
	BossProgress.save(TargetPlayer)
	task.defer(Context.reconcile, TargetPlayer, EggId)
	return true, "Premium Egg placed!"
end

return EggPetsRewardHelper
