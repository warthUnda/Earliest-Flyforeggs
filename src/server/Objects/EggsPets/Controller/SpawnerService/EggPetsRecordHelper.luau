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
const EggPetIncomeHelper = require(EggsPetsCore.Rewards.EggPetIncomeHelper)
const PlacementRules = require(EggsPetsCore:WaitForChild("InputEntry"):WaitForChild("PlacementValidator"))
const FusionRules = require(EggsPetsCore:WaitForChild("Changer"):WaitForChild("FusionRules"))
const BossProgress = require(ProgressionController:WaitForChild("BossProgress"))
const AssetHelper = require(script.Parent:WaitForChild("EggPetsAssetHelper"))

-- Configs --
const HATCH_DISTANCE = 12 :: number
type Projection = AssetHelper.Projection

-- Tables --
const EggPetsRecordHelper = {}

-- Functions --

-- ============================================================================
-- 1. PLANTED EGG MODEL & PET RECORD ATTRIBUTE PROJECTION
-- ============================================================================

--[=[
	Instantiates, grounds, scales, and attaches a HatchEgg ProximityPrompt to a planted
	egg model inside the player's PlacedEggs folder.

	@param TargetPlayer Player -- Owning player.
	@param EggId string -- Planted egg ID.
	@param EggRecord EggPetPools.Egg -- Saved egg state.
	@param TargetProjection Projection -- Station projection container.
	@param OnHatch (Player, string) -> boolean? -- Prompt hatch callback.
]=]
function EggPetsRecordHelper.ProjectEggModel(
	TargetPlayer: Player,
	EggId: string,
	EggRecord: EggPetPools.Egg,
	TargetProjection: Projection,
	OnHatch: (Player, string) -> boolean?
)
	const EggModel = AssetHelper.BuildEggModel(EggRecord)
	EggModel.Name = EggId
	const Primary = EggModel.PrimaryPart :: BasePart
	EggModel:ScaleTo(EggRecord.fullScale * EggPetPools.plantedScale)

	const Pose = EggRecord.placement
	EggModel:PivotTo(TargetProjection.patch.CFrame * CFrame.new(Pose.x, Pose.y, Pose.z) * CFrame.Angles(0, Pose.yaw, 0))
	const _: CFrame, EggSize: Vector3 = EggModel:GetBoundingBox()
	const Inset = if EggRecord.premium then 0 else EggPetIncomeHelper.eggGroundInset(EggRecord.rarity, EggRecord.zone, EggSize.Y)
	const Grounded: Vector3?, LocalBounds: CFrame? = AssetHelper.PlacementCenter(EggModel, TargetProjection, Inset)
	assert(Grounded and LocalBounds, "Saved egg position missing")

	const Half = TargetProjection.patch.Size / 2
	EggModel:PivotTo(EggModel:GetPivot() + TargetProjection.patch.CFrame:VectorToWorldSpace(Grounded - LocalBounds.Position))
	const Corrected = TargetProjection.patch.CFrame:ToObjectSpace(EggModel:GetPivot())
	if (Corrected.Position - Vector3.new(Pose.x, Pose.y, Pose.z)).Magnitude > 0.001 then
		Pose.x, Pose.y, Pose.z = Corrected.X, Corrected.Y, Corrected.Z
		BossProgress.save(TargetPlayer)
	end

	const Foot = TargetProjection.patch.CFrame:PointToWorldSpace(Vector3.new(Grounded.X, Half.Y + 0.1, Grounded.Z))
	const MatureFrame = EggModel:GetPivot()
	const BottomOffset = MatureFrame:PointToObjectSpace(Foot)
	const PlacedBounds: CFrame, PlacedSize: Vector3 = EggModel:GetBoundingBox()
	const FootprintCenter: Vector2, PlacementExtent: Vector2 =
		PlacementRules.footprint(TargetProjection.patch.CFrame:ToObjectSpace(PlacedBounds), PlacedSize)

	const Data = BossProgress.dataOf(TargetPlayer)
	const MoneyMultiplier = if Data and BossProgress.passBonus(TargetPlayer, Data.Entitlements.Money) then 2 else 1
	const Attrs: { [string]: any } = {
		PlacementFrame = MatureFrame,
		PlacementCenter = FootprintCenter,
		PlacementExtent = PlacementExtent,
		FootPosition = Foot,
		BottomOffset = BottomOffset,
		EggId = EggId,
		OwnerUserId = TargetPlayer.UserId,
		EggRarity = if EggRecord.premium then "Mythic" else EggRecord.fusionRarity or EggRecord.rarity,
		Fusion = EggRecord.fusionRarity ~= nil,
		Premium = EggRecord.premium == true,
		EggNumber = EggRecord.zone,
		EggSizeVariant = EggRecord.sizeVariant,
		EggSizeMultiplier = EggRecord.sizeMultiplier,
		PetSizeMultiplier = EggRecord.scaleMultiplier,
		Mutation = EggRecord.mutation,
		WeightTier = EggRecord.weightTier,
		WeightKg = EggRecord.weightKg,
		IncomePerSecond = EggPetIncomeHelper.petIncome(EggRecord) * MoneyMultiplier,
		FullScale = EggRecord.fullScale * EggPetPools.plantedScale,
		PlacedAt = EggRecord.placedAt,
		ReadyAt = EggRecord.readyAt,
		HatchPetName = if EggRecord.hatchStartedAt then EggRecord.pet else nil,
		HatchStartedAt = EggRecord.hatchStartedAt,
	}
	for Key: string, Val: any in Attrs do
		EggModel:SetAttribute(Key, Val)
	end

	const Attachment = Instance.new("Attachment")
	Attachment.Name, Attachment.Parent = "HatchAttachment", Primary
	const Prompt = Instance.new("ProximityPrompt")
	Prompt.Name, Prompt.ActionText = "HatchEgg", "Hatch egg"
	Prompt.ObjectText = if EggRecord.premium then "Premium Egg" else (EggRecord.fusionRarity or EggRecord.rarity) .. " Egg"
	Prompt.KeyboardKeyCode, Prompt.GamepadKeyCode = Enum.KeyCode.E, Enum.KeyCode.ButtonX
	Prompt.MaxActivationDistance, Prompt.RequiresLineOfSight = HATCH_DISTANCE, false
	Prompt.Enabled = not EggRecord.hatchStartedAt and Workspace:GetServerTimeNow() >= EggRecord.readyAt
	Prompt.Triggered:Connect(function(TriggeringPlayer: Player)
		if TriggeringPlayer == TargetPlayer then
			OnHatch(TargetPlayer, EggId)
		end
	end)
	Prompt.Parent = Attachment

	const GrowthProgress = EggPetIncomeHelper.progress(EggRecord.placedAt, EggRecord.readyAt, Workspace:GetServerTimeNow())
	const ScaleRatio = (EggPetPools.carryScale + (EggPetPools.plantedScale - EggPetPools.carryScale) * GrowthProgress) / EggPetPools.plantedScale
	EggModel:ScaleTo(EggRecord.fullScale * EggPetPools.plantedScale * ScaleRatio)
	EggModel:PivotTo(CFrame.new(Foot - MatureFrame.Rotation:VectorToWorldSpace(BottomOffset * ScaleRatio)) * MatureFrame.Rotation)
	EggModel:SetAttribute("GrowthProgress", GrowthProgress)
	EggModel.Parent = TargetProjection.eggs
end

--[=[
	Synchronizes a single pet ID across the player's PetInventory and ActivePets folders.

	@param TargetPlayer Player -- Owning player.
	@param Id string -- Pet ID.
	@param PetRecord EggPetPools.Pet? -- Saved pet record, or nil if deleted/fused/sold.
	@param MoneyMultiplier number -- Active Money pass multiplier (1 or 2).
	@param Patch BasePart -- Station GrowPatch part.
	@param StationName string -- Station plate name.
	@param ActiveProjection Projection -- Station projection container.
]=]
function EggPetsRecordHelper.ProjectPetRecords(
	TargetPlayer: Player,
	Id: string,
	PetRecord: EggPetPools.Pet?,
	MoneyMultiplier: number,
	Patch: BasePart,
	StationName: string,
	ActiveProjection: Projection
)
	for _, ParentContainer: Folder in { ActiveProjection.inventory, ActiveProjection.pets } do
		const PreviousRecord = ParentContainer:FindFirstChild(Id)
		if not PetRecord or (ParentContainer == ActiveProjection.pets and not PetRecord.active) then
			if PreviousRecord then
				PreviousRecord:Destroy()
			end
			continue
		end
		const RecordInstance: Instance = PreviousRecord or Instance.new("Folder")
		RecordInstance.Name = Id
		const SpawnPos = if PetRecord.origin
			then Patch.CFrame:PointToWorldSpace(Vector3.new(PetRecord.origin.x, PetRecord.origin.y, PetRecord.origin.z))
			else Patch.Position + Vector3.new(0, Patch.Size.Y / 2 + 0.1, 0)
		const PetAttrs: { [string]: any } = {
			PetName = PetRecord.name,
			PetRarity = EggPetPools.pets[PetRecord.name].rarity,
			IncomePerSecond = EggPetIncomeHelper.petIncome(PetRecord) * MoneyMultiplier,
			PetSizeMultiplier = PetRecord.scaleMultiplier,
			Mutation = PetRecord.mutation,
			WeightTier = PetRecord.weightTier,
			WeightKg = PetRecord.weightKg,
			Active = PetRecord.active,
			RewardOrigin = FusionRules.rewardOrigin(PetRecord),
			OwnerUserId = TargetPlayer.UserId,
			SpawnPosition = SpawnPos,
			HatchedAt = PetRecord.hatchedAt,
			HatchOneIn = PetRecord.hatchOneIn,
			HatchReadyAt = EggPetIncomeHelper.petReadyAt(PetRecord),
			StationName = StationName,
		}
		for Key: string, Val: any in PetAttrs do
			RecordInstance:SetAttribute(Key, Val)
		end
		RecordInstance.Parent = ParentContainer
	end
end

return EggPetsRecordHelper
