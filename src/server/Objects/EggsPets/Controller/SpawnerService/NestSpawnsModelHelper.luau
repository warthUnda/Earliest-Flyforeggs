--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const ServerStorage = game:GetService("ServerStorage") :: ServerStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const EggsPetsFolder = SharedFolder:WaitForChild("Utilities"):WaitForChild("EggsPets") :: Folder

-- Libraries --
const EggPetPools = require(EggsPetsFolder:WaitForChild("info"):WaitForChild("EggPetPools"))
const EggPetIncomeHelper = require(EggsPetsFolder:WaitForChild("Rewards"):WaitForChild("EggPetIncomeHelper"))
const EggPetRollHelper = require(EggsPetsFolder:WaitForChild("Rewards"):WaitForChild("EggPetRollHelper"))
const PetTraitFinishHelper = require(EggsPetsFolder:WaitForChild("Changer"):WaitForChild("PetTraitFinishHelper"))
const PoolHelper = require(script.Parent:WaitForChild("NestSpawnsPoolHelper"))

-- Configs --
const NEST_SIZE_MULTIPLIER = 0.8 :: number
const EGG_RIM_CLEARANCE = 2 :: number
const STARTER_DISTANCE = 430 :: number
const STARTER_RADIUS = 600 :: number

export type StarterRecord = {
	model: Model,
	state: PoolHelper.SlotState?,
}

-- Tables --
const NestSpawnsModelHelper = {}

-- Local Functions --
const function EnsureStarterTemplate(Templates: PoolHelper.NestTemplates): Model?
	const ExistingSource = ReplicatedStorage:FindFirstChild("OnboardingNestTemplate")
	if ExistingSource and ExistingSource:IsA("Model") then
		return ExistingSource
	end
	const EggBank = ReplicatedStorage:FindFirstChild("Eggs")
	const CommonFolder = if EggBank then EggBank:FindFirstChild("Common Eggs") else nil
	const EggSource = if CommonFolder then CommonFolder:FindFirstChild("1") else nil
	if not EggSource then
		return nil
	end

	const Template = Templates.Low:Clone()
	Template.Name = "OnboardingNestTemplate"
	const InitialBounds: CFrame, InitialSize: Vector3 = Template:GetBoundingBox()
	Template:PivotTo(Template:GetPivot() - InitialBounds.Position + Vector3.new(0, InitialSize.Y / 2, 0))

	const EggModel = Instance.new("Model")
	EggModel.Name = "Egg"
	const Visual = EggSource:Clone()
	Visual.Name = "Visual"
	Visual.Parent = EggModel
	EggModel.Parent = Template

	const _: CFrame, LowSize: Vector3 = Templates.Low:GetBoundingBox()
	const _: CFrame, HighSize: Vector3 = Templates.High:GetBoundingBox()
	const _: CFrame, EggSize: Vector3 = EggModel:GetBoundingBox()
	const RimScaleX = (EggSize.X + EGG_RIM_CLEARANCE) / LowSize.X
	const RimScaleZ = (EggSize.Z + EGG_RIM_CLEARANCE) / LowSize.Z
	const Scale = math.max(NEST_SIZE_MULTIPLIER * 0.85 * HighSize.Y / LowSize.Y, RimScaleX, RimScaleZ)
	EggModel:ScaleTo(1 / Scale)
	PoolHelper.PlaceEgg(EggModel, CFrame.new())
	Template:ScaleTo(Template:GetScale() * Scale)

	const FinalBounds: CFrame, FinalSize: Vector3 = Template:GetBoundingBox()
	Template:PivotTo(Template:GetPivot() - FinalBounds.Position + Vector3.new(0, FinalSize.Y / 2, 0))
	for _, Descendant: Instance in Template:GetDescendants() do
		if Descendant:IsA("BasePart") then
			Descendant.Anchored = true
			Descendant.CanCollide = false
			Descendant.CanTouch = false
			Descendant.CanQuery = false
		elseif Descendant:IsA("LuaSourceContainer") then
			Descendant:Destroy()
		end
	end

	Template:SetAttribute("FlightWarmupDescendantCount", #Template:GetDescendants())
	Template.Parent = ReplicatedStorage
	return Template
end

-- Functions --

-- ============================================================================
-- 1. STARTER NEST CREATION & CLEANUP
-- ============================================================================

--[=[
	Destroys a player's private onboarding nest and clears onboarding nest attributes.

	@param StarterNests { [Player]: StarterRecord } -- Active starter nest map.
	@param TargetPlayer Player -- Player whose starter nest should be cleared.
]=]
function NestSpawnsModelHelper.ClearStarter(StarterNests: { [Player]: StarterRecord }, TargetPlayer: Player)
	const Starter = StarterNests[TargetPlayer]
	StarterNests[TargetPlayer] = nil
	if Starter then
		Starter.model:Destroy()
	end
	for _, AttrName: string in { "OnboardingNestPosition", "OnboardingNestRadius", "OnboardingNestFrame" } do
		TargetPlayer:SetAttribute(AttrName, nil)
	end
end

--[=[
	Ensures a private starter nest exists ahead of a player's first tutorial launch.

	@param StarterNests { [Player]: StarterRecord } -- Active starter nest map.
	@param Templates PoolHelper.NestTemplates? -- Loaded Low/High nest templates.
	@param Rng Random -- Server RNG instance.
	@param TargetPlayer Player -- Tutorial player launching.
	@param StartFrame CFrame -- Ramp launch origin frame.
	@return Model? -- The private starter nest model, or nil if unavailable.
]=]
function NestSpawnsModelHelper.EnsureStarter(
	StarterNests: { [Player]: StarterRecord },
	Templates: PoolHelper.NestTemplates?,
	Rng: Random,
	TargetPlayer: Player,
	StartFrame: CFrame
): Model?
	const Previous = StarterNests[TargetPlayer]
	if Previous and Previous.state ~= "Claimed" then
		return Previous.model
	end
	if not Templates then
		return nil
	end
	const Source = EnsureStarterTemplate(Templates)
	if not Source then
		return nil
	end

	const Heading = Vector3.new(-StartFrame.LookVector.X, 0, -StartFrame.LookVector.Z).Unit
	const TargetPos = StartFrame.Position + Heading * STARTER_DISTANCE
	const Query = RaycastParams.new()
	Query.RespectCanCollide = true
	const Characters = {} :: { Instance }
	for _, OtherPlayer: Player in Players:GetPlayers() do
		if OtherPlayer.Character then
			table.insert(Characters, OtherPlayer.Character)
		end
	end
	Query.FilterDescendantsInstances = Characters

	const Ground = Workspace:Raycast(TargetPos + Vector3.new(0, 500, 0), Vector3.new(0, -1500, 0), Query)
	if not Ground then
		return nil
	end

	const SpawnedModel = Source:Clone()
	SpawnedModel.Name = `StarterNest_{TargetPlayer.UserId}`
	SpawnedModel:PivotTo(SpawnedModel:GetPivot() + Ground.Position)
	const Mutation: EggPetPools.Mutation = if Rng:NextNumber() < 0.5 then "Golden" else "Diamond"
	SpawnedModel:SetAttribute("OnboardingOwnerUserId", TargetPlayer.UserId)
	SpawnedModel:SetAttribute("CaptureCenter", Ground.Position)
	SpawnedModel:SetAttribute("CaptureRadius", STARTER_RADIUS)
	SpawnedModel:SetAttribute("EggRarity", "Common")
	SpawnedModel:SetAttribute("EggNumber", 1)
	SpawnedModel:SetAttribute("EggSizeVariant", "Normal")
	SpawnedModel:SetAttribute("EggSizeMultiplier", 1)
	SpawnedModel:SetAttribute("Mutation", Mutation)
	SpawnedModel:SetAttribute("WeightRoll", Rng:NextNumber())

	const EggChild = SpawnedModel:FindFirstChild("Egg") :: Model
	PetTraitFinishHelper.apply(EggChild, Mutation)
	SpawnedModel.Parent = ServerStorage
	StarterNests[TargetPlayer] = { model = SpawnedModel, state = nil }

	TargetPlayer:SetAttribute("OnboardingNestFrame", SpawnedModel:GetPivot())
	TargetPlayer:SetAttribute("OnboardingNestRadius", STARTER_RADIUS)
	for _, Key: string in { "EggRarity", "EggNumber", "EggSizeVariant", "EggSizeMultiplier", "Mutation", "WeightRoll" } do
		TargetPlayer:SetAttribute("OnboardingNest" .. Key, SpawnedModel:GetAttribute(Key))
	end
	TargetPlayer:SetAttribute("OnboardingNestPosition", Ground.Position)
	return SpawnedModel
end

-- ============================================================================
-- 2. WORLD NEST ASSEMBLY & DISTANT RECORD CREATION
-- ============================================================================

--[=[
	Builds a scaled Low/High world nest model with its rolled egg and distant-egg record.

	@param SlotIndex number -- 1-based slot index.
	@param TargetSlot PoolHelper.Slot -- Target spawn slot metadata.
	@param Templates PoolHelper.NestTemplates -- Loaded Low/High nest templates.
	@param PoolsBySection { [number]: { PoolHelper.EggPool } } -- Section egg pools.
	@param Rng Random -- Server RNG instance.
	@return Model -- Assembled nest model.
	@return Folder -- Replicated distant-egg projection record.
]=]
function NestSpawnsModelHelper.CreateNestModel(
	SlotIndex: number,
	TargetSlot: PoolHelper.Slot,
	Templates: PoolHelper.NestTemplates,
	PoolsBySection: { [number]: { PoolHelper.EggPool } },
	Rng: Random
): (Model, Folder)
	const Kind = if Rng:NextNumber() < TargetSlot.lowChance then "Low" else "High"
	const Template = if Kind == "Low" then Templates.Low else Templates.High
	const EggRarity: PoolHelper.EggRarity, EggNumber: number, EggTemplate: PoolHelper.EggAsset =
		PoolHelper.RollEgg(PoolsBySection, Rng, TargetSlot.section, Kind == "High")
	const EggSize = PoolHelper.RollEggSize(Rng)
	const Mutation = EggPetRollHelper.rollMutation(Rng:NextNumber())
	const WeightRoll = Rng:NextNumber()

	const NestModel = Template:Clone()
	const Bounds: CFrame, Size: Vector3 = Template:GetBoundingBox()
	const _: CFrame, HighSize: Vector3 = Templates.High:GetBoundingBox()
	local NestScale = (if EggSize.name == "Huge" then NEST_SIZE_MULTIPLIER else NEST_SIZE_MULTIPLIER * 0.85)
		* HighSize.Y
		/ Size.Y
	const PivotAboveBottom = Template:GetPivot().Position.Y - (Bounds.Position.Y - Size.Y / 2)

	NestModel.Name = `{Kind} Nest`
	NestModel:SetAttribute("NestType", Kind)
	NestModel:SetAttribute("NestLocationId", SlotIndex)
	NestModel:SetAttribute("CaptureCenter", TargetSlot.frame.Position)
	NestModel:SetAttribute("EggRarity", EggRarity)
	NestModel:SetAttribute("EggNumber", EggNumber)
	NestModel:SetAttribute("EggSizeVariant", EggSize.name)
	NestModel:SetAttribute("EggSizeMultiplier", EggSize.multiplier)
	NestModel:SetAttribute("Mutation", Mutation)
	NestModel:SetAttribute("WeightRoll", WeightRoll)

	for _, Descendant: Instance in ipairs(NestModel:GetDescendants()) do
		if Descendant:IsA("BasePart") then
			Descendant.CanCollide = false
		end
	end
	NestModel:PivotTo(TargetSlot.frame + Vector3.new(0, PivotAboveBottom, 0))

	const EggVisual: Instance = EggTemplate:Clone()
	EggVisual.Name = "Visual"
	if EggVisual:IsA("BasePart") then
		PoolHelper.PrepareEggPart(EggVisual)
	end
	for _, Descendant: Instance in ipairs(EggVisual:GetDescendants()) do
		if Descendant:IsA("LuaSourceContainer") then
			Descendant:Destroy()
		elseif Descendant:IsA("BasePart") then
			PoolHelper.PrepareEggPart(Descendant)
		end
	end

	const EggModel = Instance.new("Model")
	EggModel.Name = "Egg"
	EggModel.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	EggVisual.Parent = EggModel

	const _: CFrame, EggBoundsSize: Vector3 = EggModel:GetBoundingBox()
	const EggScaleX = (EggBoundsSize.X * EggSize.multiplier + EGG_RIM_CLEARANCE) / Size.X
	const EggScaleZ = (EggBoundsSize.Z * EggSize.multiplier + EGG_RIM_CLEARANCE) / Size.Z
	NestScale = math.max(NestScale, EggScaleX, EggScaleZ)
	EggModel:ScaleTo(EggSize.multiplier / NestScale)
	PetTraitFinishHelper.apply(EggModel, Mutation)

	const _: CFrame, PlacedSize: Vector3 = EggModel:GetBoundingBox()
	PoolHelper.PlaceEgg(EggModel, TargetSlot.frame, EggPetIncomeHelper.eggGroundInset(EggRarity, EggNumber, PlacedSize.Y))
	EggModel.Parent = NestModel
	NestModel:ScaleTo(NestModel:GetScale() * NestScale)

	-- Ground the nest shell itself so decorative egg tips remain buried cleanly.
	EggModel.Parent = nil
	const ScaledBounds: CFrame, ScaledSize: Vector3 = NestModel:GetBoundingBox()
	EggModel.Parent = NestModel
	const ScaledBottom = ScaledBounds.Position.Y - ScaledSize.Y / 2
	NestModel:PivotTo(NestModel:GetPivot() + Vector3.new(0, TargetSlot.frame.Position.Y - ScaledBottom, 0))

	TargetSlot.generation += 1
	NestModel:SetAttribute("EggGeneration", TargetSlot.generation)

	const Record = Instance.new("Folder")
	Record.Name = tostring(SlotIndex)
	Record:SetAttribute("Generation", TargetSlot.generation)
	Record:SetAttribute("EggFrame", EggModel:GetPivot())
	Record:SetAttribute("EggScale", EggModel:GetScale())
	Record:SetAttribute("EggRarity", EggRarity)
	Record:SetAttribute("EggNumber", EggNumber)
	Record:SetAttribute("Mutation", Mutation)

	local PartCount = 0 :: number
	for _, Descendant: Instance in EggModel:GetDescendants() do
		if Descendant:IsA("BasePart") then
			PartCount += 1
		end
	end
	Record:SetAttribute("PartCount", PartCount)

	return NestModel, Record
end

return NestSpawnsModelHelper
