--!strict
--!native
--!optimize 2

-- Services --
const ContentProvider = game:GetService("ContentProvider") :: ContentProvider
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService
const Workspace = game:GetService("Workspace") :: Workspace

-- Libraries --
const EggPetRollHelper = require(ReplicatedStorage.Shared.Utilities.EggsPets.Rewards.EggPetRollHelper)
const EggPetPools = require(ReplicatedStorage.Shared.Utilities.EggsPets.info.EggPetPools)
const HatchRevealEffects = require(script.Parent.HatchRevealEffects)
const EggPetsStateHelper = require(script.Parent.EggPetsStateHelper)
const EggPetsNameplateHelper = require(script.Parent.EggPetsNameplateHelper)
const EggPetsRigHelper = require(script.Parent.EggPetsRigHelper)
const EggPetsModeHelper = require(script.Parent.EggPetsModeHelper)

-- Tables --
const EggPetsWarmupHelper = {}

-- Functions --
-- ============================================================================
-- 1. HATCH ASSET PRE-STAGING & VIEWPORT WARMUP
-- ============================================================================

--[=[
	Cancels and destroys any in-flight or completed hatch preparation attached to an egg visual.

	@param Egg Target `EggVisual` record.
]=]
function EggPetsWarmupHelper.ClearPreparation(Egg: EggPetsStateHelper.EggVisual)
	const Preparation = Egg.preparation
	if not Preparation then
		return
	end
	Egg.preparation = nil
	if Preparation.thread and coroutine.status(Preparation.thread) ~= "dead" then
		task.cancel(Preparation.thread)
	end
	if Preparation.model then
		Preparation.model:Destroy()
	end
	if Preparation.warmup then
		Preparation.warmup:Destroy()
	end
end

--[=[
	Restores saved transparency, enabled, and `CanQuery` flags when publishing a pre-staged hatch model.

	@param Prepared Consumed `HatchPreparation` record.
	@param TargetModel Published pet `Model`.
	@param Nameplate Pet `BillboardGui`.
	@param Mode Target `PetMode`.
	@param OneIn Optional `HatchOneIn` odds value.
]=]
function EggPetsWarmupHelper.RestorePreparedVisibility(
	Prepared: EggPetsStateHelper.HatchPreparation,
	TargetModel: Model,
	Nameplate: BillboardGui,
	Mode: EggPetsStateHelper.PetMode,
	OneIn: any
)
	for SavedInstance, OriginalValue in Prepared.hidden :: { [Instance]: number | boolean } do
		if SavedInstance:IsA("BasePart") then
			SavedInstance.LocalTransparencyModifier = OriginalValue :: number
		elseif
			SavedInstance:IsA("ParticleEmitter")
			or SavedInstance:IsA("Beam")
			or SavedInstance:IsA("Trail")
			or SavedInstance:IsA("Highlight")
			or SavedInstance:IsA("BillboardGui")
			or SavedInstance:IsA("SurfaceGui")
		then
			const Toggleable = SavedInstance :: any
			Toggleable.Enabled = OriginalValue :: boolean
		end
	end

	for QueryPart, WasQueryable in Prepared.queryable :: { [BasePart]: boolean } do
		QueryPart.CanQuery = WasQueryable
	end

	Nameplate.Enabled = Mode == "Roaming" or (Mode == "Hatching" and OneIn ~= nil)
	TargetModel:SetAttribute("CosmeticSuspended", false)
	TargetModel:SetAttribute("HatchStaged", false)
end

--[=[
	Asynchronously pre-clones, rigs, preloads, and GPU-warms a hatching egg's revealed pet model.

	@param Egg Target hatching `EggVisual` record.
	@param ServerNow Current synchronized server timestamp.
]=]
function EggPetsWarmupHelper.TryPrepareHatch(Egg: EggPetsStateHelper.EggVisual, ServerNow: number)
	if
		Egg.preparation
		or Egg.preparationConsumed
		or EggPetsStateHelper.PreparationBudget <= 0
		or (Egg.nextPreparationAt and ServerNow < Egg.nextPreparationAt)
	then
		return
	end

	Egg.nextPreparationAt = ServerNow + 0.25
	const PetName = Egg.model:GetAttribute("HatchPetName")
	const MutationName = Egg.model:GetAttribute("Mutation")
	const SizeScale = Egg.model:GetAttribute("PetSizeMultiplier")
	const Definition = if type(PetName) == "string" then EggPetPools.pets[PetName] else nil
	const PetsFolder = ReplicatedStorage:FindFirstChild("Pets")
	const RarityFolder = PetsFolder and Definition and PetsFolder:FindFirstChild(Definition.rarity)
	const TemplateModel = RarityFolder and Definition and RarityFolder:FindFirstChild(Definition.model)
	const SourcesFolder = ReplicatedStorage:FindFirstChild("PetAnimationSources")
	const SequenceInstance = SourcesFolder and type(PetName) == "string" and SourcesFolder:FindFirstChild(PetName)
	if
		not TemplateModel
		or not TemplateModel:IsA("Model")
		or not SequenceInstance
		or not Definition
		or type(PetName) ~= "string"
		or type(MutationName) ~= "string"
		or type(SizeScale) ~= "number"
		or #TemplateModel:GetDescendants() ~= SequenceInstance:GetAttribute("RigDescendantCount")
	then
		return
	end

	const Preparation: EggPetsStateHelper.HatchPreparation = {
		name = PetName,
		mutation = MutationName,
		scale = SizeScale,
		ready = false,
		failures = 0,
	}
	EggPetsStateHelper.PreparationBudget -= 1
	Egg.preparation = Preparation

	Preparation.thread = task.defer(function()
		const function IsAborted(): boolean
			return EggPetsStateHelper.Stopped or Egg.preparation ~= Preparation
		end
		if IsAborted() then
			return
		end
		if
			not EggPetsRigHelper.GetFramesOf(PetName, true)
			or (Definition.flightClip and not EggPetsRigHelper.GetFramesOf(`{PetName}_Flight`, true))
		then
			Egg.preparation = nil
			return
		end
		if IsAborted() then
			return
		end

		const ClonedModel = TemplateModel:Clone()
		Preparation.model = ClonedModel
		RunService.Heartbeat:Wait()
		if IsAborted() then
			return
		end

		const PreparedRig = EggPetsRigHelper.PrepareRig(ClonedModel, TemplateModel, MutationName, SizeScale)
		Preparation.rig = PreparedRig
		RunService.Heartbeat:Wait()
		if IsAborted() then
			return
		end

		const IncomeAttr = Egg.model:GetAttribute("IncomePerSecond")
		const IncomeValue = if type(IncomeAttr) == "number" then IncomeAttr else 0
		Preparation.nameplate = EggPetsNameplateHelper.BuildPetNameplate(
			ClonedModel,
			PetName,
			MutationName,
			IncomeValue,
			PreparedRig.maximum.Y,
			EggPetRollHelper.baseHatchOneIn(PetName)
		)
		Preparation.flash = EggPetsStateHelper.CreateHatchFlash(ClonedModel)
		Preparation.revealEffect = HatchRevealEffects.prepare(
			ClonedModel,
			Definition.rarity,
			MutationName,
			PreparedRig.minimum,
			PreparedRig.maximum
		)

		ClonedModel:ScaleTo(PreparedRig.ratio * 0.75)
		ClonedModel:PivotTo(CFrame.new(Egg.foot) * PreparedRig.rotation)
		ClonedModel.Name = `PreparedHatch_{Egg.owner}_{Egg.model.Name}`
		ClonedModel:SetAttribute("PetId", Egg.model.Name)
		ClonedModel:SetAttribute("OwnerUserId", Egg.owner)
		ClonedModel:SetAttribute("VisualMode", "Hatching")
		ClonedModel:SetAttribute("HatchStaged", true)
		ClonedModel:SetAttribute("CosmeticSuspended", true)

		const HiddenState, QueryableState = EggPetsModeHelper.SuspendStagedDescendants(ClonedModel)
		Preparation.hidden = HiddenState
		Preparation.queryable = QueryableState

		if RunService:IsStudio() then
			Egg.model:SetAttribute("HatchPreparedAt", Workspace:GetServerTimeNow())
			ClonedModel:SetAttribute("HatchPrepared", true)
		end

		const WarmupScreen = EggPetsModeHelper.CreateHatchWarmupGui(ClonedModel)
		Preparation.warmup = WarmupScreen
		const PreloadOk = pcall(function()
			ContentProvider:PreloadAsync({ ClonedModel }, function(AssetId: string, FetchStatus: Enum.AssetFetchStatus)
				if AssetId ~= "" and FetchStatus ~= Enum.AssetFetchStatus.Success then
					Preparation.failures += 1
				end
			end)
		end)
		if not PreloadOk then
			Preparation.failures += 1
		end
		if IsAborted() then
			return
		end

		for _ = 1, 3 do
			RunService.RenderStepped:Wait()
			if IsAborted() then
				return
			end
		end

		if RunService:IsStudio() then
			const WarmTimestamp = Workspace:GetServerTimeNow()
			ClonedModel:SetAttribute("HatchRenderWarmAt", WarmTimestamp)
			Egg.model:SetAttribute("HatchRenderWarmAt", WarmTimestamp)
		end

		for QueryPart in QueryableState do
			QueryPart.LocalTransparencyModifier = 1
		end
		ClonedModel.Parent = Egg.patch.Parent
		WarmupScreen:Destroy()
		Preparation.warmup = nil
		RunService.Heartbeat:Wait()
		if IsAborted() then
			return
		end

		Preparation.ready = true
		if RunService:IsStudio() then
			const FinishTimestamp = Workspace:GetServerTimeNow()
			ClonedModel:SetAttribute("HatchStagedAt", FinishTimestamp)
			ClonedModel:SetAttribute("HatchPreloadFinishedAt", FinishTimestamp)
			ClonedModel:SetAttribute("HatchPreloadFailures", Preparation.failures)
			Egg.model:SetAttribute("HatchPreloadFinishedAt", FinishTimestamp)
			Egg.model:SetAttribute("HatchPreloadFailures", Preparation.failures)
		end
	end)
end

return EggPetsWarmupHelper
