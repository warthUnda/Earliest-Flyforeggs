--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService
const Workspace = game:GetService("Workspace") :: Workspace

-- Libraries --
const EggPetPools = require(ReplicatedStorage.Shared.Utilities.EggsPets.info.EggPetPools)
const EggPetIncomeHelper = require(ReplicatedStorage.Shared.Utilities.EggsPets.Rewards.EggPetIncomeHelper)
const PetLabelStyle = require(ReplicatedStorage.Shared.Utilities.UI.Core.PetLabelStyle)
const UiMath = require(ReplicatedStorage.Shared.Utilities.UI.Core.UiMath)
const EggPetsStateHelper = require(script.Parent.EggPetsStateHelper)
const EggPetsWarmupHelper = require(script.Parent.EggPetsWarmupHelper)
const EggPetsGreetingHelper = require(script.Parent.EggPetsGreetingHelper)

-- Tables --
const EggPetsEggBindHelper = {}

-- Functions --
-- ============================================================================
-- 1. PLACED EGG BINDING & EXISTING PET TRANSITIONS
-- ============================================================================

--[=[
	Mounts countdown/rarity `BillboardGui` and optional Mythic glow onto a newly discovered placed egg model.

	@param EggModel Placed egg `Model` under `PlacedEggs`.
	@param PatchPart Station `GrowPatch` `BasePart`.
]=]
function EggPetsEggBindHelper.BindEgg(EggModel: Model, PatchPart: BasePart)
	if EggPetsStateHelper.Eggs[EggModel] or not EggModel:FindFirstChildWhichIsA("BasePart", true) then
		return
	end

	const FullScale = EggModel:GetAttribute("FullScale")
	const PlacedAt = EggModel:GetAttribute("PlacedAt")
	const ReadyAt = EggModel:GetAttribute("ReadyAt")
	if type(FullScale) ~= "number" or type(PlacedAt) ~= "number" or type(ReadyAt) ~= "number" then
		return
	end

	const PlacementFrame = EggModel:GetAttribute("PlacementFrame")
	const FootPosition = EggModel:GetAttribute("FootPosition")
	const BottomOffset = EggModel:GetAttribute("BottomOffset")
	const OwnerId = EggModel:GetAttribute("OwnerUserId")
	const PrimaryPart = EggModel.PrimaryPart
	const ParentFolder = EggModel.Parent
	if
		typeof(PlacementFrame) ~= "CFrame"
		or typeof(FootPosition) ~= "Vector3"
		or typeof(BottomOffset) ~= "Vector3"
		or not PrimaryPart
		or type(OwnerId) ~= "number"
		or not ParentFolder
	then
		return
	end

	const CountdownGui = Instance.new("BillboardGui")
	CountdownGui.Name = "EggCountdown"
	CountdownGui.Adornee = PrimaryPart
	CountdownGui.Size = UDim2.fromOffset(288, 76)
	CountdownGui.SizeOffset = Vector2.new(0, 0.5)
	CountdownGui.MaxDistance = 90
	CountdownGui.LightInfluence = 0
	CountdownGui.Enabled = EggModel:GetAttribute("HatchStartedAt") == nil

	const CountdownLabel = Instance.new("TextLabel")
	CountdownLabel.Name = "Countdown"
	CountdownLabel.Text = UiMath.eggCountdown(ReadyAt, Workspace:GetServerTimeNow())
	CountdownLabel.Position = UDim2.fromOffset(5, 36)
	CountdownLabel.Size = UDim2.new(1, -10, 0, 40)
	CountdownLabel.BackgroundTransparency = 1
	CountdownLabel.TextSize = 29
	CountdownLabel.TextScaled = true

	const SizeConstraint = Instance.new("UITextSizeConstraint")
	SizeConstraint.MinTextSize = 13
	SizeConstraint.MaxTextSize = 29
	SizeConstraint.Parent = CountdownLabel
	PetLabelStyle.name(CountdownLabel)
	CountdownLabel.Parent = CountdownGui

	const RarityLabel = CountdownLabel:Clone()
	const EggRarityAttr = EggModel:GetAttribute("EggRarity")
	const EggRarityName = if type(EggRarityAttr) == "string" then EggRarityAttr else "Common"
	RarityLabel.Name = "Rarity"
	RarityLabel.Text = EggRarityName
	RarityLabel.Position = UDim2.fromOffset(5, 0)
	RarityLabel.Size = UDim2.new(1, -10, 0, 36)
	PetLabelStyle.rarity(RarityLabel, EggRarityName)
	RarityLabel.Parent = CountdownGui
	CountdownGui.Parent = EggModel

	const MythicGlow = if EggRarityName == "Mythic"
		then PetLabelStyle.eggGlow(EggModel, PrimaryPart, 0, "Mythic")
		else nil
	if MythicGlow then
		MythicGlow.MaxDistance = 200
		CountdownGui.Destroying:Once(function()
			MythicGlow:Destroy()
		end)
	end

	EggPetsStateHelper.Eggs[EggModel] = {
		model = EggModel,
		countdown = CountdownGui,
		countdownLabel = CountdownLabel,
		glow = MythicGlow,
		baseScale = FullScale,
		frame = PlacementFrame,
		bottom = BottomOffset,
		foot = FootPosition,
		placedAt = PlacedAt,
		readyAt = ReadyAt,
		patch = PatchPart,
		folder = ParentFolder,
		owner = OwnerId,
		sourceScale = EggModel:GetScale(),
		sourceFrame = EggModel:GetPivot(),
		hiddenParts = {},
	}
end

--[=[
	Updates home station, income label, and mode transitions for an already-instantiated `PetVisual`.

	@param Existing Existing `PetVisual` record.
	@param Key Canonical `<OwnerUserId>_<PetId>` key.
	@param Record Replicated `PetInventory` child record.
	@param Plate Optional station `PlayerPlate` part.
	@param PatchPart Optional station `GrowPatch` part.
	@param Mode Target `PetMode`.
]=]
function EggPetsEggBindHelper.UpdateExistingPet(
	Existing: EggPetsStateHelper.PetVisual,
	Key: string,
	Record: Instance,
	Plate: BasePart?,
	PatchPart: BasePart?,
	Mode: EggPetsStateHelper.PetMode
)
	Existing.record = Record
	const HomeChanged = Plate ~= nil and (Existing.plate ~= Plate or Existing.patch ~= PatchPart)
	if Plate then
		Existing.plate = Plate
		Existing.patch = PatchPart
	end

	const IncomeAttr = Record:GetAttribute("IncomePerSecond")
	if type(IncomeAttr) == "number" and IncomeAttr ~= Existing.income then
		Existing.income = IncomeAttr
		const CashLabel = Existing.nameplate:FindFirstChild("CashFlow")
		if CashLabel and CashLabel:IsA("TextLabel") then
			CashLabel.Text = EggPetIncomeHelper.incomeText(IncomeAttr)
		end
	end

	if Existing.mode == "Hatching" and not EggPetsStateHelper.CompletedHatches[Key] then
		return
	end

	if Existing.mode ~= Mode or HomeChanged then
		EggPetsGreetingHelper.ClearHeldPose(Existing)
		if Existing.mode == "Hatching" and Mode ~= "Hatching" and Existing.flash then
			Existing.flash:Destroy()
			Existing.flash = nil
		end
		Existing.mode = Mode
		Existing.nameplate.Enabled = Mode == "Roaming"

		if Mode == "Returning" then
			const NowTime = Workspace:GetServerTimeNow()
			Existing.absorbStartedAt = NowTime
			Existing.revealFinishedAt = NowTime
			Existing.absorbFrom = Existing.model:GetPivot().Position
			return
		end

		Existing.absorbStartedAt = nil
		Existing.absorbFrom = nil
		Existing.revealFinishedAt = nil
		Existing.model:SetAttribute("AbsorbProgress", nil)
		Existing.model:ScaleTo(Existing.ratio)

		const SpawnPos = Record:GetAttribute("SpawnPosition")
		if typeof(SpawnPos) == "Vector3" and Plate then
			Existing.position = Plate.CFrame:PointToObjectSpace(SpawnPos) - Vector3.new(0, 0.1, 0)
			Existing.from = Existing.position
			Existing.target = Existing.position
		end
		if Plate then
			EggPetsGreetingHelper.SetPenMode(Existing, Plate:GetAttribute("PetsPenned") == true, true)
		end
	end

	if Mode == "Held" then
		Existing.model.Parent = Workspace
	elseif Plate and not Existing.companion then
		Existing.model.Parent = Plate
	end
end

--[=[
	Claims a pre-warmed `HatchPreparation` matching the hatched pet record, or defers until warmup completes/expires.

	@param RecordName Replicated pet ID matching the egg model name.
	@param OwnerId Owner's Roblox `UserId`.
	@param PetName Canonical pet catalog identifier.
	@param MutationName Pet mutation tier name.
	@param SizeMultiplier Pet size multiplier.
	@return Consumed `HatchPreparation` (or `nil`) and `true` when binding should defer for active warmup.
]=]
function EggPetsEggBindHelper.TryConsumeHatchPreparation(
	RecordName: string,
	OwnerId: number,
	PetName: string,
	MutationName: string,
	SizeMultiplier: number
): (EggPetsStateHelper.HatchPreparation?, boolean)
	for EggModel, Egg in EggPetsStateHelper.Eggs do
		if EggModel.Name ~= RecordName or Egg.owner ~= OwnerId then
			continue
		end
		const Preparation = Egg.preparation
		if
			Preparation
			and Preparation.name == PetName
			and Preparation.mutation == MutationName
			and Preparation.scale == SizeMultiplier
		then
			const ExpiresAt = (Egg.hatchStartedAt :: number) + EggPetPools.hatchSeconds + 5
			if not Preparation.ready and Workspace:GetServerTimeNow() < ExpiresAt then
				return nil, true
			end
			Egg.preparationConsumed = true
			if Preparation.ready then
				Egg.preparation = nil
				return Preparation, false
			end
			if RunService:IsStudio() then
				Egg.model:SetAttribute("HatchPreloadTimedOut", true)
			end
			EggPetsWarmupHelper.ClearPreparation(Egg)
		else
			EggPetsWarmupHelper.ClearPreparation(Egg)
		end
		break
	end
	return nil, false
end

return EggPetsEggBindHelper
