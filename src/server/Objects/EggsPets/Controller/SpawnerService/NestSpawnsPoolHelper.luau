--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const EggsPetsCore = SharedFolder:WaitForChild("Utilities"):WaitForChild("EggsPets") :: Folder

-- Libraries --
const EggPetPools = require(EggsPetsCore.info.EggPetPools)
const EggPetRollHelper = require(EggsPetsCore.Rewards.EggPetRollHelper)

-- Configs --
const LOW_CHANCE = 0.8 :: number
const BOWL_FLOOR_OFFSET = 0.9 :: number

export type EggRarity = EggPetPools.EggRarity
export type EggAsset = Model | BasePart
export type SlotState = "Reserved" | "Claimed"

export type EggChoice = {
	number: number,
	template: EggAsset,
}

export type EggPool = {
	rarity: EggRarity,
	weight: number,
	highWeight: number,
	eggs: { EggChoice },
}

export type RarityDefinition = {
	rarity: EggRarity,
	folderName: string,
}

export type EggSizeVariation = {
	name: EggPetPools.WeightTier,
	multiplier: number,
}

export type Slot = {
	frame: CFrame,
	section: number,
	lowChance: number,
	model: Model?,
	record: Folder?,
	generation: number,
	state: SlotState?,
}

export type NestTemplates = {
	Low: Model,
	High: Model,
}

const EGG_RARITIES: { RarityDefinition } = {
	{ rarity = "Common", folderName = "Common Eggs" },
	{ rarity = "Rare", folderName = "Rare Eggs" },
	{ rarity = "Epic", folderName = "Epic Eggs" },
	{ rarity = "Legendary", folderName = "Legendary Eggs" },
}

const LOW_EGG_WEIGHTS = { 62, 27, 9, 2 } :: { number }
const HIGH_EGG_WEIGHTS: { { number } } = {
	{ 38, 25, 30, 7 },
	{ 38, 25, 31, 6 },
	{ 40, 25, 29, 6 },
	{ 36, 25, 32, 7 },
}

const EGG_SIZES: { EggSizeVariation } = {
	{ name = "Normal", multiplier = 1 },
	{ name = "Large", multiplier = 1.25 },
	{ name = "Huge", multiplier = 1.6 },
}

-- Tables --
const NestSpawnsPoolHelper = {}

-- Functions --

-- ============================================================================
-- 1. EGG POOLS & WEIGHTED ROLLING
-- ============================================================================

--[=[
	Builds per-section Low and High egg pools from ReplicatedStorage.Eggs.

	@param EggRoot Instance? -- The ReplicatedStorage.Eggs container folder.
	@return { [number]: { EggPool } }? -- Section-indexed egg pools, or nil if assets are incomplete.
]=]
function NestSpawnsPoolHelper.BuildEggPools(EggRoot: Instance?): { [number]: { EggPool } }?
	if not EggRoot then
		warn("[NestSpawns] ReplicatedStorage.Eggs is missing")
		return nil
	end

	const PoolsBySection = {} :: { [number]: { EggPool } }
	for Section = 1, 4 do
		const Pools = {} :: { EggPool }
		for Tier, Definition: RarityDefinition in ipairs(EGG_RARITIES) do
			const RarityFolder = EggRoot:FindFirstChild(Definition.folderName)
			const Eggs = {} :: { EggChoice }
			const Asset = if RarityFolder then RarityFolder:FindFirstChild(tostring(Section)) else nil
			if Asset and (Asset:IsA("Model") or Asset:IsA("BasePart")) then
				table.insert(Eggs, { number = Section, template = Asset :: EggAsset })
			end
			if #Eggs > 0 then
				table.insert(Pools, {
					rarity = Definition.rarity,
					weight = LOW_EGG_WEIGHTS[Tier],
					highWeight = HIGH_EGG_WEIGHTS[Section][Tier],
					eggs = Eggs,
				})
			end
		end

		if #Pools == 0 then
			warn(`[NestSpawns] No eligible eggs for Section {Section}`)
			return nil
		end

		local HighestHighPool = nil :: EggPool?
		local HighTotal = 0 :: number
		for _, Pool: EggPool in Pools do
			HighTotal += Pool.highWeight
			if Pool.highWeight > 0 then
				HighestHighPool = Pool
			end
		end
		if not HighestHighPool then
			warn(`[NestSpawns] No higher-tier egg assets for High nests in Section {Section}`)
			return nil
		end
		HighestHighPool.highWeight += 100 - HighTotal
		PoolsBySection[Section] = Pools
	end

	return PoolsBySection
end

--[=[
	Rolls a weighted egg rarity, section number, and template asset for a nest spawn.

	@param PoolsBySection { [number]: { EggPool } } -- Section-indexed egg pools.
	@param Rng Random -- Server RNG instance.
	@param Section number -- Course section index (1..4).
	@param IsHigh boolean -- True when rolling for a High nest.
	@return EggRarity -- Rolled egg rarity.
	@return number -- Rolled egg zone/section number.
	@return EggAsset -- Selected egg template instance.
]=]
function NestSpawnsPoolHelper.RollEgg(
	PoolsBySection: { [number]: { EggPool } },
	Rng: Random,
	Section: number,
	IsHigh: boolean
): (EggRarity, number, EggAsset)
	const Pools = assert(PoolsBySection[Section], `[NestSpawns] No egg pool for Section {Section}`)
	local TotalWeight = 0 :: number
	for _, Pool: EggPool in ipairs(Pools) do
		TotalWeight += if IsHigh then Pool.highWeight else Pool.weight
	end
	assert(TotalWeight > 0, `No eligible eggs for {if IsHigh then "High" else "Low"} nest in Section {Section}`)

	local Roll = Rng:NextNumber() * TotalWeight
	local SelectedPool = Pools[#Pools]
	for _, Pool: EggPool in ipairs(Pools) do
		const Weight = if IsHigh then Pool.highWeight else Pool.weight
		if Roll < Weight then
			SelectedPool = Pool
			break
		end
		Roll -= Weight
	end

	const Choice = SelectedPool.eggs[Rng:NextInteger(1, #SelectedPool.eggs)]
	return SelectedPool.rarity, Choice.number, Choice.template
end

--[=[
	Rolls a Normal, Large, or Huge egg size variation according to EggPetRollHelper weight tiers.

	@param Rng Random -- Server RNG instance.
	@return EggSizeVariation -- Selected size tier and scale multiplier.
]=]
function NestSpawnsPoolHelper.RollEggSize(Rng: Random): EggSizeVariation
	const Tier = EggPetRollHelper.rollWeightTier(Rng:NextNumber())
	for _, Variation: EggSizeVariation in ipairs(EGG_SIZES) do
		if Variation.name == Tier then
			return Variation
		end
	end
	return EGG_SIZES[#EGG_SIZES]
end

-- ============================================================================
-- 2. EGG PART PREPARATION & MARKER SLOT DISCOVERY
-- ============================================================================

--[=[
	Configures an egg BasePart as anchored, non-colliding, and touch/query-enabled.

	@param TargetPart BasePart -- Egg mesh or part to configure.
]=]
function NestSpawnsPoolHelper.PrepareEggPart(TargetPart: BasePart)
	TargetPart.Anchored = true
	TargetPart.CanCollide = false
	TargetPart.CanTouch = true
	TargetPart.CanQuery = true
end

--[=[
	Positions an egg model inside a nest bowl relative to the marker frame and ground inset.

	@param EggModel Model -- Egg model to place.
	@param MarkerFrame CFrame -- Nest bowl reference frame.
	@param GroundInset number? -- Optional vertical inset for decorative tips.
]=]
function NestSpawnsPoolHelper.PlaceEgg(EggModel: Model, MarkerFrame: CFrame, GroundInset: number?)
	const Pivot = EggModel:GetPivot()
	const Bounds: CFrame, Size: Vector3 = EggModel:GetBoundingBox()
	const BoundsBottom = Bounds.Position - Bounds.UpVector * (Size.Y / 2)
	const BottomOffset = Pivot:PointToObjectSpace(BoundsBottom)
	const TargetBottom = MarkerFrame.Position + MarkerFrame.UpVector * (BOWL_FLOOR_OFFSET - (GroundInset or 0))
	const TargetPivot = CFrame.new(TargetBottom - Pivot:VectorToWorldSpace(BottomOffset)) * Pivot.Rotation
	EggModel:PivotTo(TargetPivot)
end

--[=[
	Validates and grounds all authored NestSpawnPoints markers into initial spawn slots.

	@param PointsFolder Instance -- Workspace.NestSpawnPoints container.
	@return { Slot }? -- Ordered list of grounded nest spawn slots, or nil on validation error.
]=]
function NestSpawnsPoolHelper.BuildInitialSlots(PointsFolder: Instance): { Slot }?
	const Markers = PointsFolder:GetChildren()
	table.sort(Markers, function(Left: Instance, Right: Instance): boolean
		return Left.Name < Right.Name
	end)
	if #Markers == 0 then
		warn("[NestSpawns] No nest spawn points found")
		return nil
	end

	const GroundQuery = RaycastParams.new()
	GroundQuery.FilterType = Enum.RaycastFilterType.Exclude
	GroundQuery.RespectCanCollide = true

	const Excluded: { Instance } = { PointsFolder }
	for _, FolderName: string in { "SpawnedNests", "SpawnedSprings", "SpawnedRings" } do
		const FoundFolder = Workspace:FindFirstChild(FolderName)
		if FoundFolder then
			table.insert(Excluded, FoundFolder)
		end
	end
	for _, ConnectedPlayer: Player in Players:GetPlayers() do
		if ConnectedPlayer.Character then
			table.insert(Excluded, ConnectedPlayer.Character)
		end
	end
	GroundQuery.FilterDescendantsInstances = Excluded

	const InitialSlots = {} :: { Slot }
	for _, Marker: Instance in ipairs(Markers) do
		if not Marker:IsA("BasePart") then
			warn(`[NestSpawns] {Marker.Name} is not a spawn marker`)
			return nil
		end
		const Section = Marker:GetAttribute("Section")
		if type(Section) ~= "number" or Section % 1 ~= 0 or Section < 1 or Section > 4 then
			warn(`[NestSpawns] {Marker.Name} has an invalid Section attribute`)
			return nil
		end
		const HighChance = Marker:GetAttribute("HighChance")
		if
			HighChance ~= nil
			and (type(HighChance) ~= "number" or HighChance ~= HighChance or HighChance < 0 or HighChance > 1)
		then
			warn(`[NestSpawns] {Marker.Name} has an invalid HighChance attribute`)
			return nil
		end
		const Support = Workspace:Raycast(Marker.Position + Vector3.new(0, 16, 0), Vector3.new(0, -80, 0), GroundQuery)
		if not Support or Support.Normal.Y <= 0.5 then
			warn(`[NestSpawns] {Marker.Name} has no walkable support near its authored position`)
			return nil
		end

		const LowChance = if Section == 3 and typeof(Marker:GetAttribute("MountainPocket")) == "string"
			then 0.2
			elseif type(HighChance) == "number" then 1 - HighChance
			else LOW_CHANCE

		table.insert(InitialSlots, {
			frame = CFrame.new(Marker.Position.X, Support.Position.Y, Marker.Position.Z) * Marker.CFrame.Rotation,
			section = Section,
			lowChance = LowChance,
			model = nil,
			record = nil,
			generation = 0,
			state = nil,
		})
	end

	return InitialSlots
end

return NestSpawnsPoolHelper
