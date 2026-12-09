--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService
const Workspace = game:GetService("Workspace") :: Workspace

-- Libraries --
const EggPetPools = require(ReplicatedStorage.Shared.Utilities.EggsPets.info.EggPetPools)
const PetTraitVisuals = require(script.Parent.PetTraitVisuals)
const HatchRevealEffects = require(script.Parent.HatchRevealEffects)
const EggPetsStateHelper = require(script.Parent.EggPetsStateHelper)
const EggPetsNameplateHelper = require(script.Parent.EggPetsNameplateHelper)
const EggPetsRigHelper = require(script.Parent.EggPetsRigHelper)
const EggPetsWarmupHelper = require(script.Parent.EggPetsWarmupHelper)
const EggPetsGreetingHelper = require(script.Parent.EggPetsGreetingHelper)
const EggPetsEggBindHelper = require(script.Parent.EggPetsEggBindHelper)

-- Tables --
const EggPetsBindingHelper = {
	BindEgg = EggPetsEggBindHelper.BindEgg,
}

-- Functions --
-- ============================================================================
-- 1. DEPLOYED PET VISUAL BINDING
-- ============================================================================

--[=[
	Creates or updates a world `PetVisual` model, rig, nameplate, and reveal state for a `PetInventory` record.

	@param Record Replicated `PetInventory` child record.
	@param PatchPart Optional station `GrowPatch` `BasePart`.
	@param Mode Active `PetMode` (`Hatching`, `Held`, `Roaming`, or `Returning`).
	@param RiderRoot Optional owner `HumanoidRootPart` when binding off-station companions/held pets.
]=]
function EggPetsBindingHelper.BindPet(
	Record: Instance,
	PatchPart: BasePart?,
	Mode: EggPetsStateHelper.PetMode,
	RiderRoot: BasePart?
)
	const Key = EggPetsStateHelper.PetKey(Record)
	const PatchParent = PatchPart and PatchPart.Parent
	const Plate = if PatchParent and PatchParent:IsA("BasePart") then PatchParent else nil
	if not Plate and not RiderRoot then
		return
	end
	if Mode == "Hatching" and EggPetsStateHelper.CompletedHatches[Key] then
		return
	end

	const Existing = EggPetsStateHelper.Pets[Key]
	if Existing then
		EggPetsEggBindHelper.UpdateExistingPet(Existing, Key, Record, Plate, PatchPart, Mode)
		return
	end

	const PetName = Record:GetAttribute("PetName")
	const SizeMultiplier = Record:GetAttribute("PetSizeMultiplier")
	const MutationName = Record:GetAttribute("Mutation")
	const IncomeAmount = Record:GetAttribute("IncomePerSecond")
	const SpawnPos = Record:GetAttribute("SpawnPosition")
	const OwnerId = Record:GetAttribute("OwnerUserId")
	const HatchedAt = Record:GetAttribute("HatchedAt")

	for EggModel, Egg in EggPetsStateHelper.Eggs do
		if EggModel.Name == Record.Name and Egg.owner == OwnerId and Egg.hatchStartedAt then
			if type(HatchedAt) ~= "number" or HatchedAt < Egg.hatchStartedAt + EggPetPools.hatchSeconds then
				return
			end
			break
		end
	end

	if
		type(PetName) ~= "string"
		or type(SizeMultiplier) ~= "number"
		or type(MutationName) ~= "string"
		or type(IncomeAmount) ~= "number"
		or typeof(SpawnPos) ~= "Vector3"
		or type(OwnerId) ~= "number"
		or (Mode == "Hatching" and type(HatchedAt) ~= "number")
		or type(Record:GetAttribute("HatchReadyAt")) ~= "number"
	then
		return
	end

	const Definition = EggPetPools.pets[PetName]
	const PetsRoot = ReplicatedStorage:FindFirstChild("Pets")
	const RarityFolder = PetsRoot and Definition and PetsRoot:FindFirstChild(Definition.rarity)
	const TemplateModel = RarityFolder and Definition and RarityFolder:FindFirstChild(Definition.model)
	const SourcesFolder = ReplicatedStorage:FindFirstChild("PetAnimationSources")
	const SequenceInstance = SourcesFolder and SourcesFolder:FindFirstChild(PetName)
	if
		not Definition
		or not TemplateModel
		or not TemplateModel:IsA("Model")
		or not SequenceInstance
		or #TemplateModel:GetDescendants() ~= SequenceInstance:GetAttribute("RigDescendantCount")
	then
		return
	end

	const Prepared, ShouldWaitPreparation =
		EggPetsEggBindHelper.TryConsumeHatchPreparation(Record.Name, OwnerId, PetName, MutationName, SizeMultiplier)
	if ShouldWaitPreparation then
		return
	end

	const WalkOrIdleFrames = EggPetsRigHelper.GetFramesOf(PetName)
	const FlightFrames = if Definition.flightClip then EggPetsRigHelper.GetFramesOf(`{PetName}_Flight`) else nil
	if not WalkOrIdleFrames or (Definition.flightClip and not FlightFrames) then
		return
	end

	const PetModel = if Prepared then Prepared.model :: Model else TemplateModel:Clone()
	PetModel.Name = `Pet_{OwnerId}_{Record.Name}`
	PetModel:SetAttribute("PetId", Record.Name)
	PetModel:SetAttribute("PetName", PetName)
	PetModel:SetAttribute("OwnerUserId", OwnerId)
	PetModel:SetAttribute("AnimationSource", SequenceInstance:GetAttribute("SourcePath"))

	const Rig = if Prepared
		then Prepared.rig :: EggPetsStateHelper.PreparedRig
		else EggPetsRigHelper.PrepareRig(PetModel, TemplateModel, MutationName, SizeMultiplier)

	const RevealEffect = if Prepared
		then Prepared.revealEffect
		elseif Mode == "Hatching" then HatchRevealEffects.prepare(
			PetModel,
			Definition.rarity,
			MutationName,
			Rig.minimum,
			Rig.maximum
		)
		else nil

	const MoveQuery = RaycastParams.new()
	MoveQuery.FilterDescendantsInstances = { PetModel }
	MoveQuery.RespectCanCollide = true
	MoveQuery.CollisionGroup = "PetMovement"

	const ObstacleQuery = OverlapParams.new()
	ObstacleQuery.FilterDescendantsInstances = { PetModel }
	ObstacleQuery.RespectCanCollide = true
	ObstacleQuery.CollisionGroup = "PetMovement"
	ObstacleQuery.MaxParts = 0

	const LocalPos = if Plate then Plate.CFrame:PointToObjectSpace(SpawnPos) - Vector3.new(0, 0.1, 0) else SpawnPos
	const ServerNow = Workspace:GetServerTimeNow()
	const IsRevealing = Mode == "Hatching"
	const OneInAttr = if IsRevealing then Record:GetAttribute("HatchOneIn") else nil
	const Nameplate = if Prepared
		then Prepared.nameplate :: BillboardGui
		else EggPetsNameplateHelper.BuildPetNameplate(
			PetModel,
			PetName,
			MutationName,
			IncomeAmount,
			Rig.maximum.Y,
			if type(OneInAttr) == "number" then OneInAttr else nil
		)

	EggPetsNameplateHelper.FitPetNameplate(Nameplate)
	Nameplate.Enabled = Mode == "Roaming" or (IsRevealing and OneInAttr ~= nil)

	const InitialYaw = if IsRevealing and Plate
		then EggPetsStateHelper.ComputeHatchYaw(Plate, LocalPos, OwnerId, 0)
		else 0
	const InitialRevealScale = if IsRevealing then 0.75 else 1
	if not Prepared then
		PetModel:ScaleTo(Rig.ratio * InitialRevealScale)
	end

	const FlightLift = if Definition.walk then 0 else 3
	const SpawnHeight = LocalPos.Y + Rig.bottom * InitialRevealScale + 0.1 + FlightLift
	const InitialPivot = if Plate
		then Plate.CFrame * CFrame.new(LocalPos.X, SpawnHeight, LocalPos.Z) * CFrame.Angles(0, InitialYaw, 0) * Rig.rotation
		else (RiderRoot :: BasePart).CFrame * Rig.rotation
	PetModel:PivotTo(InitialPivot)

	const FlashHighlight = if Prepared
		then Prepared.flash
		elseif IsRevealing then EggPetsStateHelper.CreateHatchFlash(PetModel)
		else nil
	if FlashHighlight then
		FlashHighlight.FillTransparency = 0.05
	end

	PetModel:SetAttribute("VisualMode", Mode)
	if Prepared then
		EggPetsWarmupHelper.RestorePreparedVisibility(Prepared, PetModel, Nameplate, Mode, OneInAttr)
	end

	PetModel.Parent = if Mode == "Held" or not Plate then Workspace else Plate
	if not EggPetsStateHelper.NextAffection[OwnerId] then
		EggPetsStateHelper.NextAffection[OwnerId] = ServerNow + EggPetsStateHelper.GREETING_INTERVAL
	end

	if IsRevealing then
		EggPetsStateHelper.HatchAudioController.reveal(PetModel, Definition.rarity)
		HatchRevealEffects.play(RevealEffect)
		if RunService:IsStudio() then
			PetModel:SetAttribute("HatchPublishedAt", Workspace:GetServerTimeNow())
		end
	end

	const NumericRecordId = tonumber(Record.Name) or 0
	const BoundsSpan = Rig.maximum - Rig.minimum
	const CreatedVisual: EggPetsStateHelper.PetVisual = {
		model = PetModel,
		gleam = if MutationName == "Diamond" then PetTraitVisuals.diamondGleam(PetModel) else nil,
		nameplate = Nameplate,
		income = IncomeAmount,
		record = Record,
		plate = Plate,
		patch = PatchPart,
		penned = false,
		moveQuery = MoveQuery,
		obstacleQuery = ObstacleQuery,
		bones = Rig.bones,
		frames = WalkOrIdleFrames,
		flightFrames = FlightFrames,
		ratio = Rig.ratio,
		radius = Rig.radius,
		bottom = Rig.bottom,
		height = BoundsSpan.Y,
		minimum = Rig.minimum,
		maximum = Rig.maximum,
		boxSize = Vector3.new(
			math.clamp(BoundsSpan.X * 0.2, 1, 5),
			math.clamp(BoundsSpan.Y * 0.2, 1, 5),
			math.clamp(BoundsSpan.Z * 0.2, 1, 5)
		),
		boxOffset = Rig.boxOffset,
		escapeParts = {},
		detourUntil = 0,
		retreatUntil = 0,
		avoidance = Vector3.zero,
		detourSide = if NumericRecordId % 2 == 0 then 1 else -1,
		flightLift = FlightLift,
		rotation = Rig.rotation,
		position = LocalPos,
		target = LocalPos,
		from = LocalPos,
		stepTime = (NumericRecordId % 13) / 13 * 0.2,
		updateTime = 0,
		yaw = InitialYaw,
		targetYaw = InitialYaw,
		revealUntil = ServerNow + (if IsRevealing then EggPetPools.petRevealSeconds else 0.3),
		revealStartedAt = if IsRevealing then ServerNow else nil,
		mode = Mode,
		heldRig = {},
		flash = FlashHighlight,
		effects = Rig.effects,
	}

	EggPetsStateHelper.Pets[Key] = CreatedVisual
	if Plate then
		EggPetsGreetingHelper.SetPenMode(CreatedVisual, Plate:GetAttribute("PetsPenned") == true)
	end
end

return EggPetsBindingHelper
