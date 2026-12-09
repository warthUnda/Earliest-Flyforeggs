--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const Workspace = game:GetService("Workspace") :: Workspace

-- Libraries --
const HatchAudio = require(script.Parent.HatchAudio)

-- Configs --
const GREETING_INTERVAL = 90

export type BoneEffectAttachment = {
	part: BasePart,
	bone: Bone,
	offset: CFrame,
	ratio: number,
}

export type PreparedRig = {
	bones: { [string]: Bone },
	effects: { BoneEffectAttachment },
	ratio: number,
	rotation: CFrame,
	minimum: Vector3,
	maximum: Vector3,
	boxOffset: Vector3,
	radius: number,
	bottom: number,
}

export type HatchPreparation = {
	name: string,
	mutation: string,
	scale: number,
	model: Model?,
	rig: PreparedRig?,
	nameplate: BillboardGui?,
	flash: Highlight?,
	hidden: { [Instance]: number | boolean }?,
	revealEffect: Attachment?,
	queryable: { [BasePart]: boolean }?,
	warmup: ScreenGui?,
	thread: thread?,
	ready: boolean,
	failures: number,
}

export type EggVisual = {
	model: Model,
	countdown: BillboardGui,
	countdownLabel: TextLabel,
	glow: BillboardGui?,
	baseScale: number,
	frame: CFrame,
	bottom: Vector3,
	foot: Vector3,
	placedAt: number,
	readyAt: number,
	flash: Highlight?,
	patch: BasePart,
	folder: Instance,
	owner: number,
	sourceScale: number,
	sourceFrame: CFrame,
	hiddenParts: { [BasePart]: number },
	hatchStartedAt: number?,
	audio: HatchAudio.Shake?,
	shell: Model?,
	lastVisualAt: number?,
	preparation: HatchPreparation?,
	preparationConsumed: boolean?,
	nextPreparationAt: number?,
}

export type PoseFrame = {
	time: number,
	poses: { [string]: CFrame },
}

export type PetMode = "Hatching" | "Held" | "Roaming" | "Returning"
export type GreetingPhase = "Turn" | "Surprise" | "Approach" | "Orbit" | "Settle"

export type Greeting = {
	phase: GreetingPhase,
	started: number,
	from: Vector3,
	yaw: number,
	center: Vector3,
	entryAngle: number,
	radius: number,
	approachSeconds: number,
	vfx: BillboardGui?,
	heartVfx: BillboardGui?,
	hearts: { TextLabel }?,
}

export type PetVisual<Home = BasePart?> = {
	model: Model,
	gleam: ParticleEmitter?,
	nameplate: BillboardGui,
	income: number,
	record: Instance,
	plate: Home,
	patch: Home,
	penned: boolean,
	roamGoal: Vector3?,
	roamGoalUntil: number?,
	moveQuery: RaycastParams,
	obstacleQuery: OverlapParams,
	bones: { [string]: Bone },
	frames: { PoseFrame },
	flightFrames: { PoseFrame }?,
	ratio: number,
	radius: number,
	bottom: number,
	height: number,
	minimum: Vector3,
	maximum: Vector3,
	companion: boolean?,
	boxSize: Vector3,
	boxOffset: Vector3,
	escapeParts: { [Instance]: boolean },
	escapeTarget: Vector3?,
	escapeQuery: RaycastParams?,
	nextEscapeAt: number?,
	detourUntil: number,
	detourSide: number,
	detourYaw: number?,
	retreatUntil: number,
	avoidance: Vector3,
	greeting: Greeting?,
	flightLift: number,
	rotation: CFrame,
	position: Vector3,
	target: Vector3,
	from: Vector3,
	stepTime: number,
	updateTime: number,
	yaw: number,
	targetYaw: number,
	revealUntil: number,
	revealStartedAt: number?,
	mode: PetMode,
	revealFinishedAt: number?,
	absorbStartedAt: number?,
	absorbFrom: Vector3?,
	heldCharacter: Model?,
	heldRig: { Instance },
	flash: Highlight?,
	effects: { BoneEffectAttachment },
}

export type StationPetVisual = PetVisual<BasePart>

export type TouchWeightState = {
	position: Vector2,
	expires: number,
}

-- Tables --
const EggPetsStateHelper = {
	GREETING_INTERVAL = GREETING_INTERVAL,
	Eggs = {} :: { [Model]: EggVisual },
	Pets = {} :: { [string]: PetVisual },
	Companions = {} :: { [number]: PetVisual },
	PenConnections = {} :: { [BasePart]: RBXScriptConnection },
	Affectionate = {} :: { [number]: PetVisual },
	NextAffection = {} :: { [number]: number },
	CompletedHatches = {} :: { [string]: boolean },
	Compiled = {} :: { [string]: { PoseFrame } },
	Compiling = {} :: { [string]: thread },
	FailedCompilations = {} :: { [string]: KeyframeSequence },
	Started = false,
	Stopped = false,
	StopCallback = nil :: (() -> ())?,
	Elapsed = 0,
	PreparationBudget = 0,
	SessionStartedAt = Workspace:GetServerTimeNow(),
	WeightLabel = Instance.new("TextLabel"),
	HoverQuery = RaycastParams.new(),
	TouchWeight = nil :: TouchWeightState?,
	PetLabelScale = 1,
	HatchAudioController = HatchAudio.mount(),
}

-- Functions --
-- ============================================================================
-- 1. SHARED PET IDENTITY & GEOMETRY QUERIES
-- ============================================================================

--[=[
	Formats the canonical `<OwnerUserId>_<PetId>` lookup key for a replicated pet record.

	@param Record Replicated `PetInventory` child record.
	@return Unique pet visual key string.
]=]
function EggPetsStateHelper.PetKey(Record: Instance): string
	return `{Record:GetAttribute("OwnerUserId")}_{Record.Name}`
end

--[=[
	Checks whether an active world pet is currently playing its absorb-return animation back into inventory.

	@param Record Replicated `PetInventory` child record.
	@return True while returning to inventory.
]=]
function EggPetsStateHelper.IsReturningToInventory(Record: Instance): boolean
	const ExistingPet = EggPetsStateHelper.Pets[EggPetsStateHelper.PetKey(Record)]
	return ExistingPet ~= nil
		and (ExistingPet.mode == "Roaming" or ExistingPet.mode == "Returning")
		and Record:GetAttribute("Active") == false
		and Record.Parent ~= nil
		and Record.Parent:GetAttribute("SelectedPetId") ~= Record.Name
end

--[=[
	Determines whether a pet record has finished hatching/absorbing and is ready for inventory UI interactions.

	@param Record Replicated `PetInventory` child record.
	@return True when the pet is visually settled in inventory or roaming.
]=]
function EggPetsStateHelper.IsInventoryReady(Record: Instance): boolean
	const Key = EggPetsStateHelper.PetKey(Record)
	if EggPetsStateHelper.IsReturningToInventory(Record) then
		return false
	end

	const ExistingPet = EggPetsStateHelper.Pets[Key]
	if ExistingPet and ExistingPet.mode == "Hatching" and not EggPetsStateHelper.CompletedHatches[Key] then
		return false
	end

	const ReadyAt = Record:GetAttribute("HatchReadyAt")
	const HatchedAt = Record:GetAttribute("HatchedAt")
	if
		type(ReadyAt) ~= "number"
		or type(Record:GetAttribute("StationName")) ~= "string"
		or typeof(Record:GetAttribute("SpawnPosition")) ~= "Vector3"
		or type(Record:GetAttribute("OwnerUserId")) ~= "number"
		or Workspace:GetServerTimeNow() < ReadyAt
	then
		return false
	end

	return type(HatchedAt) ~= "number"
		or HatchedAt < EggPetsStateHelper.SessionStartedAt
		or EggPetsStateHelper.CompletedHatches[Key] == true
end

--[=[
	Returns the active roam bounds part (`GrowPatch` when penned, otherwise `PlayerPlate`).

	@param Pet Station-bound pet visual state.
	@return Bounding `BasePart` for roaming.
]=]
function EggPetsStateHelper.RoamArea(Pet: StationPetVisual): BasePart
	return if Pet.penned then Pet.patch else Pet.plate
end

--[=[
	Computes the horizontal turning clearance radius required for a pet's oriented navigation box.

	@param Pet Pet visual state.
	@return Turning clearance radius in studs.
]=]
function EggPetsStateHelper.TurnClearance(Pet: PetVisual): number
	const HalfDiagonal = Vector2.new(Pet.boxSize.X, Pet.boxSize.Z).Magnitude * 0.5
	const OffsetRadius = Vector2.new(Pet.boxOffset.X, Pet.boxOffset.Z).Magnitude
	return HalfDiagonal + OffsetRadius + 0.25
end

--[=[
	Computes the plate-local yaw facing the pet's owner during a hatch reveal.

	@param Plate Station `PlayerPlate` part.
	@param LocalPosition Pet position in plate object space.
	@param OwnerId Owner's Roblox `UserId`.
	@param FallbackYaw Fallback yaw angle when owner root is unavailable.
	@return Plate-local yaw angle in radians.
]=]
function EggPetsStateHelper.ComputeHatchYaw(
	Plate: BasePart,
	LocalPosition: Vector3,
	OwnerId: number,
	FallbackYaw: number
): number
	const OwnerPlayer = Players:GetPlayerByUserId(OwnerId)
	const Character = OwnerPlayer and OwnerPlayer.Character
	const RootPart = Character and Character:FindFirstChild("HumanoidRootPart")
	if RootPart and RootPart:IsA("BasePart") then
		const Direction = Plate.CFrame:PointToObjectSpace(RootPart.Position) - LocalPosition
		if Direction.X * Direction.X + Direction.Z * Direction.Z > 0.000001 then
			return math.atan2(-Direction.X, -Direction.Z)
		end
	end
	return FallbackYaw
end

--[=[
	Attaches a white occluded `HatchFlash` `Highlight` instance to an egg or pet model.

	@param TargetModel The `Model` receiving the flash highlight.
	@return Created `Highlight` instance.
]=]
function EggPetsStateHelper.CreateHatchFlash(TargetModel: Model): Highlight
	const FlashHighlight = Instance.new("Highlight")
	FlashHighlight.Name = "HatchFlash"
	FlashHighlight.Adornee = TargetModel
	FlashHighlight.DepthMode = Enum.HighlightDepthMode.Occluded
	FlashHighlight.FillColor = Color3.new(1, 1, 1)
	FlashHighlight.FillTransparency = 1
	FlashHighlight.OutlineTransparency = 1
	FlashHighlight.Parent = TargetModel
	return FlashHighlight
end

return EggPetsStateHelper
