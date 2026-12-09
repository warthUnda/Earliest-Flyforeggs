--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const ServerStorage = game:GetService("ServerStorage") :: ServerStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Libraries --
const PoolHelper = require(script.Parent:WaitForChild("NestSpawnsPoolHelper"))
const ModelHelper = require(script.Parent:WaitForChild("NestSpawnsModelHelper"))

-- Configs --
const SPAWN_FRACTION = 0.34 :: number
const REMOVAL_DELAY = 5 :: number
const CAPTURE_RADIUS = 93.4375 :: number
const PREVIEW_RADIUS = 450 :: number
const STARTER_RADIUS = 600 :: number

type SlotState = PoolHelper.SlotState
type Slot = PoolHelper.Slot
type EggPool = PoolHelper.EggPool
type NestTemplates = PoolHelper.NestTemplates
type StarterRecord = ModelHelper.StarterRecord

-- Variables --
const Rng = Random.new()
local Slots = {} :: { Slot }
local Templates = nil :: NestTemplates?
local EggPoolsBySection = nil :: { [number]: { EggPool } }?
local SpawnedFolder = nil :: Folder?
local EggRecordsFolder = nil :: Folder?
local ActiveCount = 0 :: number
local Started = false :: boolean

-- Tables --
const StarterNests = {} :: { [Player]: StarterRecord }
const NestSpawns = {}

-- Local Functions --
const function SetSlotState(SlotIndex: number, State: SlotState?)
	const TargetSlot = Slots[SlotIndex]
	TargetSlot.state = State
	for _, Projection: Instance? in { TargetSlot.model :: Instance?, TargetSlot.record :: Instance? } do
		if Projection then
			Projection:SetAttribute("Claimed", State == "Claimed")
			Projection:SetAttribute("Reserved", State == "Reserved")
		end
	end
end

const function SectionAvailability(Section: number, ExcludedIndex: number?): (number, number, { number })
	local Total = 0 :: number
	local Active = 0 :: number
	const Empty = {} :: { number }
	for Index, CurrentSlot: Slot in ipairs(Slots) do
		if CurrentSlot.section ~= Section then
			continue
		end
		Total += 1
		if CurrentSlot.model then
			Active += 1
		elseif Index ~= ExcludedIndex then
			table.insert(Empty, Index)
		end
	end
	const Fraction = if Section == 3 then 0.4 else SPAWN_FRACTION
	return math.ceil(Total * Fraction), Active, Empty
end

const function SpawnAt(SlotIndex: number): Model
	const TargetSlot = Slots[SlotIndex]
	const LoadedTemplates = assert(Templates, "[NestSpawns] Templates are not initialized")
	const LoadedPools = assert(EggPoolsBySection, "[NestSpawns] Egg pools are not initialized")
	const Container = assert(SpawnedFolder, "[NestSpawns] SpawnedNests folder missing")
	const RecordsContainer = assert(EggRecordsFolder, "[NestSpawns] DistantEggRecords folder missing")

	const NestModel: Model, Record: Folder =
		ModelHelper.CreateNestModel(SlotIndex, TargetSlot, LoadedTemplates, LoadedPools, Rng)
	TargetSlot.model = NestModel
	TargetSlot.record = Record
	SetSlotState(SlotIndex, nil)

	NestModel.Parent = Container
	Record.Parent = RecordsContainer
	NestModel.AncestryChanged:Connect(function()
		if not NestModel:IsDescendantOf(Container) then
			Record:Destroy()
			if TargetSlot.record == Record then
				TargetSlot.record = nil
			end
		end
	end)

	ActiveCount += 1
	Container:SetAttribute("ActiveCount", ActiveCount)
	return NestModel
end

const function Consume(NestModel: Model, ExpectedState: SlotState?): boolean
	for OwnerPlayer: Player, Starter: StarterRecord in StarterNests do
		if Starter.model == NestModel then
			if Starter.state ~= ExpectedState then
				return false
			end
			Starter.state = "Claimed"
			ModelHelper.ClearStarter(StarterNests, OwnerPlayer)
			return true
		end
	end

	const RawIndex = NestModel:GetAttribute("NestLocationId")
	if type(RawIndex) ~= "number" then
		return false
	end
	const TargetSlot = Slots[RawIndex]
	if not TargetSlot or TargetSlot.model ~= NestModel or TargetSlot.state ~= ExpectedState then
		return false
	end

	SetSlotState(RawIndex, "Claimed")
	const EggChild = NestModel:FindFirstChild("Egg")
	if EggChild then
		EggChild:Destroy()
	end

	task.delay(REMOVAL_DELAY, function()
		if TargetSlot.model ~= NestModel then
			return
		end
		TargetSlot.model = nil
		if TargetSlot.record then
			TargetSlot.record:Destroy()
			TargetSlot.record = nil
		end
		NestModel:Destroy()
		SetSlotState(RawIndex, nil)
		ActiveCount -= 1
		if SpawnedFolder then
			SpawnedFolder:SetAttribute("ActiveCount", ActiveCount)
		end

		const Minimum: number, Active: number, Empty: { number } = SectionAvailability(TargetSlot.section, RawIndex)
		if Active < Minimum then
			if #Empty == 0 then
				table.insert(Empty, RawIndex)
			end
			SpawnAt(Empty[Rng:NextInteger(1, #Empty)])
		end
	end)
	return true
end

-- Functions --

-- ============================================================================
-- 1. WORLD NEST INITIALIZATION & STARTER PROVISIONING
-- ============================================================================

--[=[
	Initializes world nest spawn markers, builds rarity pools, and populates
	minimum active nests across all four course sections.
]=]
function NestSpawns.start()
	if Started then
		return
	end
	const Points = Workspace:FindFirstChild("NestSpawnPoints")
	const SourceFolder = ServerStorage:FindFirstChild("Nests")
	const LowTemplate = if SourceFolder then SourceFolder:FindFirstChild("LowNest") else nil
	const HighTemplate = if SourceFolder then SourceFolder:FindFirstChild("HighNest") else nil
	if
		not Points
		or not LowTemplate
		or not HighTemplate
		or not LowTemplate:IsA("Model")
		or not HighTemplate:IsA("Model")
	then
		warn("[NestSpawns] Spawn points or ServerStorage.Nests templates are missing")
		return
	end

	const InitialSlots = PoolHelper.BuildInitialSlots(Points)
	if not InitialSlots then
		return
	end
	const EggPools = PoolHelper.BuildEggPools(ReplicatedStorage:FindFirstChild("Eggs"))
	if not EggPools then
		return
	end

	Slots = InitialSlots
	Templates = { Low = LowTemplate, High = HighTemplate }
	EggPoolsBySection = EggPools
	Started = true

	Players.PlayerRemoving:Connect(function(LeavingPlayer: Player)
		ModelHelper.ClearStarter(StarterNests, LeavingPlayer)
	end)

	const Records = Instance.new("Folder")
	Records.Name = "DistantEggRecords"
	Records.Parent = ReplicatedStorage
	EggRecordsFolder = Records

	const Container = Instance.new("Folder")
	Container.Name = "SpawnedNests"
	Container:SetAttribute("PossibleLocations", #Slots)
	Container:SetAttribute("ActiveCount", 0)
	Container:SetAttribute("CaptureRadius", CAPTURE_RADIUS)
	Container:SetAttribute("CaptureShape", "HorizontalCircle")
	Container:SetAttribute("PreviewRadius", PREVIEW_RADIUS)
	Container.Parent = Workspace
	SpawnedFolder = Container

	for Index = 1, #Slots do
		if Slots[Index].section ~= 3 and Rng:NextNumber() < SPAWN_FRACTION then
			SpawnAt(Index)
		end
	end
	for Section = 1, 4 do
		const Minimum: number, InitialActive: number, Empty: { number } = SectionAvailability(Section)
		local CurrentActive = InitialActive
		while CurrentActive < Minimum do
			const ChosenSlot = assert(table.remove(Empty, Rng:NextInteger(1, #Empty)))
			SpawnAt(ChosenSlot)
			CurrentActive += 1
		end
	end
	print(`[NestSpawns] spawned {ActiveCount} of {#Slots} possible nests`)
end

--[=[
	Ensures a tutorial player has a private starter nest spawned ahead of their launch.

	@param TargetPlayer Player -- Tutorial player launching.
	@param StartFrame CFrame -- Ramp launch origin frame.
	@return Model? -- Starter nest model, or nil if unavailable.
]=]
function NestSpawns.ensureStarter(TargetPlayer: Player, StartFrame: CFrame): Model?
	return ModelHelper.EnsureStarter(StarterNests, Templates, Rng, TargetPlayer, StartFrame)
end

-- ============================================================================
-- 2. RESERVATION & COLLECTION
-- ============================================================================

--[=[
	Immediately consumes an unreserved nest and schedules section replenishment.

	@param NestModel Model -- World or starter nest model.
	@return boolean -- True when consumed.
]=]
function NestSpawns.collect(NestModel: Model): boolean
	return Consume(NestModel, nil)
end

--[=[
	Reserves the closest unreserved nest (or private starter nest) within horizontal capture radius.

	@param TargetPlayer Player -- Player landing near a nest.
	@param Position Vector3 -- Landing world position.
	@param _GroundY number -- Ground elevation at landing.
	@return Model? -- Reserved nest model, or nil if none in range.
]=]
function NestSpawns.reserveNearLanding(TargetPlayer: Player, Position: Vector3, _GroundY: number): Model?
	const Starter = StarterNests[TargetPlayer]
	const TutorialStage = TargetPlayer:GetAttribute("OnboardingStage")
	if not Starter and (TutorialStage == "LaunchFirst" or TutorialStage == "FlyFirst") then
		return nil
	end
	if Starter and Starter.state == nil then
		const Center = Starter.model:GetAttribute("CaptureCenter") :: Vector3
		const Delta = Position - Center
		if Delta.X * Delta.X + Delta.Z * Delta.Z <= STARTER_RADIUS * STARTER_RADIUS then
			Starter.state = "Reserved"
			return Starter.model
		end
		return nil
	end

	local Nearest = nil :: Model?
	local NearestDistSq = CAPTURE_RADIUS * CAPTURE_RADIUS
	for _, CurrentSlot: Slot in ipairs(Slots) do
		const CurrentNest = CurrentSlot.model
		if not CurrentNest or CurrentSlot.state ~= nil then
			continue
		end
		const Offset = CurrentSlot.frame.Position - Position
		const DistSq = Offset.X * Offset.X + Offset.Z * Offset.Z
		if DistSq <= NearestDistSq then
			Nearest = CurrentNest
			NearestDistSq = DistSq
		end
	end
	if Nearest then
		const SlotIndex = Nearest:GetAttribute("NestLocationId") :: number
		SetSlotState(SlotIndex, "Reserved")
	end
	return Nearest
end

--[=[
	Releases an active reservation on a world or starter nest if capture is cancelled.

	@param NestModel Model -- Previously reserved nest model.
]=]
function NestSpawns.releaseReservation(NestModel: Model)
	for _, Starter: StarterRecord in StarterNests do
		if Starter.model == NestModel then
			if Starter.state == "Reserved" then
				Starter.state = nil
			end
			return
		end
	end
	const RawIndex = NestModel:GetAttribute("NestLocationId")
	const TargetSlot = if type(RawIndex) == "number" then Slots[RawIndex] else nil
	if TargetSlot and TargetSlot.model == NestModel and TargetSlot.state == "Reserved" then
		SetSlotState(RawIndex :: number, nil)
	end
end

--[=[
	Consumes a previously reserved nest once the returning player completes station arrival.

	@param NestModel Model -- Reserved nest model.
	@return boolean -- True when consumed.
]=]
function NestSpawns.collectReserved(NestModel: Model): boolean
	return Consume(NestModel, "Reserved")
end

return NestSpawns
