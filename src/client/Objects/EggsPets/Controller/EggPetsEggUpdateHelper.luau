--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Libraries --
const EggPetPools = require(ReplicatedStorage.Shared.Utilities.EggsPets.info.EggPetPools)
const EggPetIncomeHelper = require(ReplicatedStorage.Shared.Utilities.EggsPets.Rewards.EggPetIncomeHelper)
const UiMath = require(ReplicatedStorage.Shared.Utilities.UI.Core.UiMath)
const EggPetsStateHelper = require(script.Parent.EggPetsStateHelper)
const EggPetsWarmupHelper = require(script.Parent.EggPetsWarmupHelper)
const EggPetsBindingHelper = require(script.Parent.EggPetsBindingHelper)

-- Tables --
const EggPetsEggUpdateHelper = {}

-- Local Functions --
const function BuildHatchingShellClone(SourceModel: Model, OwnerId: number): Model
	const ShellClone = SourceModel:Clone()
	ShellClone.Name = `HatchingEgg_{OwnerId}_{SourceModel.Name}`
	for _, Descendant: Instance in ipairs(ShellClone:GetDescendants()) do
		if
			Descendant:IsA("LuaSourceContainer")
			or Descendant:IsA("ProximityPrompt")
			or Descendant.Name == "HatchFlash"
			or Descendant.Name == "EggCountdown"
		then
			Descendant:Destroy()
		end
	end
	return ShellClone
end

const function HideSourceEggParts(SourceModel: Model, Egg: EggPetsStateHelper.EggVisual)
	for _, Descendant: Instance in ipairs(SourceModel:GetDescendants()) do
		if Descendant:IsA("BasePart") then
			if Egg.hiddenParts[Descendant] == nil then
				Egg.hiddenParts[Descendant] = Descendant.LocalTransparencyModifier
			end
			Descendant.LocalTransparencyModifier = 1
		end
	end
end

const function DestroyEggVisual(EggModel: Model, Egg: EggPetsStateHelper.EggVisual)
	EggPetsWarmupHelper.ClearPreparation(Egg)
	EggPetsStateHelper.HatchAudioController.clearShake(Egg.audio)
	Egg.countdown:Destroy()
	if Egg.flash then
		Egg.flash:Destroy()
	end
	if Egg.shell then
		Egg.shell:Destroy()
	end
	EggPetsStateHelper.Eggs[EggModel] = nil
end

const function UpdateEggCountdownBillboards(EggModel: Model, Egg: EggPetsStateHelper.EggVisual, ServerNow: number)
	Egg.countdown.MaxDistance = 90
	const BoundsFrame, BoundsSize = EggModel:GetBoundingBox()
	const PrimaryPart = EggModel.PrimaryPart :: BasePart

	if Egg.glow then
		const Diameter = math.max(BoundsSize.X, BoundsSize.Y, BoundsSize.Z) * 2.4
		Egg.glow.Size = UDim2.new(Diameter, 24, Diameter, 24)
		Egg.glow.StudsOffsetWorldSpace = BoundsFrame.Position - PrimaryPart.Position
	end

	const WorldTop = BoundsFrame.Position.Y
		+ (
				math.abs(BoundsFrame.RightVector.Y) * BoundsSize.X
				+ math.abs(BoundsFrame.UpVector.Y) * BoundsSize.Y
				+ math.abs(BoundsFrame.LookVector.Y) * BoundsSize.Z
			)
			* 0.5
	Egg.countdown.StudsOffsetWorldSpace = Vector3.new(0, WorldTop - PrimaryPart.Position.Y + 2, 0)
	Egg.countdownLabel.Text = UiMath.eggCountdown(Egg.readyAt, ServerNow)
end

-- Functions --
-- ============================================================================
-- 1. PER-FRAME PLACED EGG GROWTH & HATCH TRANSITION
-- ============================================================================

--[=[
	Advances growth scaling, rocking, countdown billboards, shake audio, and pet hatch handoff for all tracked eggs.

	@param ServerNow Current synchronized server timestamp.
]=]
function EggPetsEggUpdateHelper.StepEggs(ServerNow: number)
	const ActiveCamera = Workspace.CurrentCamera
	for EggModel, Egg in EggPetsStateHelper.Eggs do
		const SourceExists = EggModel:IsDescendantOf(Workspace)
		if SourceExists then
			const PlacedAt = EggModel:GetAttribute("PlacedAt")
			if type(PlacedAt) == "number" then
				Egg.placedAt = PlacedAt
			end
			const ReadyAt = EggModel:GetAttribute("ReadyAt")
			if type(ReadyAt) == "number" then
				Egg.readyAt = ReadyAt
			end
		end

		const HatchStartedAttr = EggModel:GetAttribute("HatchStartedAt")
		Egg.countdown.Enabled = SourceExists and HatchStartedAttr == nil and Egg.hatchStartedAt == nil
		if Egg.glow then
			Egg.glow.Enabled = Egg.countdown.Enabled
		end
		if type(HatchStartedAttr) == "number" then
			Egg.hatchStartedAt = HatchStartedAttr
		end

		local ShouldDiscard = not Egg.patch:IsDescendantOf(Workspace) or not Egg.folder:IsDescendantOf(Workspace)
		if Egg.hatchStartedAt then
			const OwnerPlayer = Players:GetPlayerByUserId(Egg.owner)
			const InventoryFolder = OwnerPlayer and OwnerPlayer:FindFirstChild("PetInventory")
			const StoredRecord = InventoryFolder and InventoryFolder:FindFirstChild(EggModel.Name)
			const StoredHatchedAt = StoredRecord and StoredRecord:GetAttribute("HatchedAt")
			const IsValidHatch = StoredRecord ~= nil
				and StoredRecord:GetAttribute("OwnerUserId") == Egg.owner
				and type(StoredHatchedAt) == "number"
				and StoredHatchedAt >= Egg.hatchStartedAt + EggPetPools.hatchSeconds

			if IsValidHatch then
				EggPetsBindingHelper.BindPet(StoredRecord :: Instance, Egg.patch, "Hatching")
			end

			const StoredKey = if StoredRecord then EggPetsStateHelper.PetKey(StoredRecord) else ""
			if
				IsValidHatch
				and (EggPetsStateHelper.Pets[StoredKey] ~= nil or EggPetsStateHelper.CompletedHatches[StoredKey] == true)
			then
				EggPetsStateHelper.HatchAudioController.clearShake(Egg.audio)
				Egg.countdown:Destroy()
				if SourceExists then
					HideSourceEggParts(EggModel, Egg)
				end
				if Egg.shell then
					Egg.shell:Destroy()
					Egg.shell = nil
				end
				if Egg.flash then
					Egg.flash:Destroy()
					Egg.flash = nil
				end
				if not SourceExists then
					EggPetsStateHelper.Eggs[EggModel] = nil
				end
				continue
			end

			ShouldDiscard = ShouldDiscard or ServerNow > Egg.hatchStartedAt + EggPetPools.hatchSeconds + 5
			if not ShouldDiscard and not Egg.shell and SourceExists then
				Egg.shell = BuildHatchingShellClone(EggModel, Egg.owner)
			end
		else
			ShouldDiscard = ShouldDiscard or not SourceExists
		end

		if ShouldDiscard or (not SourceExists and not Egg.shell) then
			DestroyEggVisual(EggModel, Egg)
			continue
		end

		if Egg.hatchStartedAt then
			Egg.audio = EggPetsStateHelper.HatchAudioController.shake(
				Egg.audio,
				Egg.patch,
				Egg.foot,
				ServerNow - Egg.hatchStartedAt,
				EggPetPools.hatchSeconds
			)
		end

		const DisplayModel = if SourceExists then EggModel else Egg.shell :: Model
		if not SourceExists then
			DisplayModel.Parent = Egg.patch.Parent
		end

		const IsDistant = not ActiveCamera or (ActiveCamera.CFrame.Position - Egg.foot).Magnitude > 90
		if IsDistant and Egg.lastVisualAt and ServerNow - Egg.lastVisualAt < 0.2 then
			continue
		end
		Egg.lastVisualAt = ServerNow

		if not IsDistant and Egg.hatchStartedAt and SourceExists then
			EggPetsWarmupHelper.TryPrepareHatch(Egg, ServerNow)
		end

		const GrowthProgress = EggPetIncomeHelper.progress(Egg.placedAt, Egg.readyAt, ServerNow)
		local ScaleFactor = (EggPetPools.carryScale + (EggPetPools.plantedScale - EggPetPools.carryScale) * GrowthProgress)
			/ EggPetPools.plantedScale
		const ActiveHatchStart = Egg.hatchStartedAt
		local HatchProgress = 0

		if type(ActiveHatchStart) == "number" then
			const HatchElapsed = ServerNow - ActiveHatchStart
			HatchProgress = math.clamp(HatchElapsed / EggPetPools.hatchSeconds, 0, 1)
			const Swell = math.clamp((HatchElapsed - EggPetPools.hatchSeconds + 0.2) / 0.2, 0, 1)
			ScaleFactor *= 1 - 0.04 * math.sin(HatchProgress * math.pi * 4) ^ 2 * (1 - Swell) + 0.2 * Swell * Swell
			if HatchElapsed >= EggPetPools.hatchSeconds - 0.12 then
				if not Egg.flash or Egg.flash.Adornee ~= DisplayModel then
					if Egg.flash then
						Egg.flash:Destroy()
					end
					Egg.flash = EggPetsStateHelper.CreateHatchFlash(DisplayModel)
				end
				const Flash = Egg.flash :: Highlight
				Flash.FillTransparency = 1 - 0.95 * math.clamp((HatchElapsed - EggPetPools.hatchSeconds + 0.12) / 0.12, 0, 1)
			end
		end

		const RockingRotation = if type(ActiveHatchStart) == "number"
			then CFrame.Angles(
				0,
				0,
				math.sin((3 * HatchProgress + 7 * HatchProgress * HatchProgress) * math.pi * 2)
					* EggPetPools.rockingAngle
					* (0.35 + 0.65 * HatchProgress)
			)
			elseif GrowthProgress == 1 then CFrame.Angles(0, 0, math.sin(ServerNow * 5) * EggPetPools.rockingAngle)
			else CFrame.identity

		const CombinedRotation = Egg.frame.Rotation * RockingRotation
		if DisplayModel:GetScale() ~= Egg.baseScale * ScaleFactor then
			DisplayModel:ScaleTo(Egg.baseScale * ScaleFactor)
		end
		DisplayModel:PivotTo(
			CFrame.new(Egg.foot - CombinedRotation:VectorToWorldSpace(Egg.bottom * ScaleFactor)) * CombinedRotation
		)

		if Egg.countdown.Enabled then
			UpdateEggCountdownBillboards(EggModel, Egg, ServerNow)
		end
		if Egg.shell and SourceExists then
			if Egg.shell:GetScale() ~= Egg.baseScale * ScaleFactor then
				Egg.shell:ScaleTo(Egg.baseScale * ScaleFactor)
			end
			Egg.shell:PivotTo(DisplayModel:GetPivot())
		end
		DisplayModel:SetAttribute("GrowthProgress", GrowthProgress)
	end
end

return EggPetsEggUpdateHelper
