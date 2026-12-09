--!strict
--!native
--!optimize 2

-- Services --
const HttpService = game:GetService("HttpService") :: HttpService
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const UtilitiesFolder = SharedFolder:WaitForChild("Utilities") :: Folder
const CoreFolder = script.Parent.Parent:WaitForChild("Core") :: Folder

-- Libraries --
const SystemsConfigs = require(SharedFolder:WaitForChild("SystemsConfigs"))
const RingCrossingMath = require(UtilitiesFolder.Flight.Core.RingCrossingMath)
const RingSpawnMath = require(CoreFolder:WaitForChild("RingSpawnMath"))
const FlightPropVisibility = require(CoreFolder:WaitForChild("FlightPropVisibility"))

-- Configs --
const COURSE_LAYOUT = SystemsConfigs.CourseLayout
const COURSE_START_X = -1000 + COURSE_LAYOUT.StartOffsetX
const COURSE_FINISH_X = COURSE_LAYOUT.Finish.X
const BOSSES_ENABLED = COURSE_LAYOUT.BossesEnabled
const ENTRY_HEIGHT = 25
const ENTRY_SECONDS = 1
const BOSS_CLEARANCE = 100
const RIM_SEGMENTS = 24

export type StreamBounds = FlightPropVisibility.Bounds
export type PlateFootprint = { minX: number, maxX: number, minZ: number, maxZ: number }

export type Chain = {
	id: string,
	zone: number,
	slot: number,
	progress: { [Folder]: number },
}

export type Entry = {
	ringId: string,
	point: RingSpawnMath.Spawn,
	model: Model?,
	root: BasePart?,
	yellowBase: BasePart?,
	crossings: { [Folder]: RingCrossingMath.State },
	entranceTween: Tween?,
	entranceConnection: RBXScriptConnection?,
	nextSpawnAttempt: number,
	chain: Chain?,
	chainIndex: number?,
}

export type CellState = {
	geometry: RingSpawnMath.Cell,
	entries: { Entry },
}

export type Rider = {
	player: Player,
	root: BasePart,
	session: Folder,
}

-- Tables --
const ProbeCornerOffsets = { { 0, 0 }, { -1, -1 }, { -1, 1 }, { 1, -1 }, { 1, 1 } }

const RingPlatformsCourseHelper = {
	ENTRY_HEIGHT = ENTRY_HEIGHT,
	ENTRY_SECONDS = ENTRY_SECONDS,
	BOSS_CLEARANCE = BOSS_CLEARANCE,
	RIM_SEGMENTS = RIM_SEGMENTS,
}

-- Functions --
-- ============================================================================
-- 1. RING GEOMETRY BOUNDS, COURSE CLEARANCE & ENTRY LIFECYCLE
-- ============================================================================

--[=[
	Extracts the inner `Generated.ring` geometry container (or root model) from a ring template.
	@param RingModel Model -- Ring template or cloned model.
	@return Model | BasePart -- Inner ring geometry object.
]=]
function RingPlatformsCourseHelper.ringGeometry(RingModel: Model): Model | BasePart
	const GeneratedFolder = RingModel:FindFirstChild("Generated")
	const InnerGeometry = if GeneratedFolder then GeneratedFolder:FindFirstChild("ring") else RingModel
	assert(InnerGeometry, "Ring template is missing ring geometry")
	if InnerGeometry:IsA("Model") then
		return InnerGeometry
	end
	assert(InnerGeometry:IsA("BasePart"), "Ring geometry must be a Model or BasePart")
	return InnerGeometry
end

const function GetGeometryBounds(RingModel: Model): (CFrame, Vector3)
	const InnerGeometry = RingPlatformsCourseHelper.ringGeometry(RingModel)
	if InnerGeometry:IsA("Model") then
		return InnerGeometry:GetBoundingBox()
	end
	return InnerGeometry.CFrame, InnerGeometry.Size
end

--[=[
	Computes the outer bounding radius of a ring template model around its geometry center.
	@param TemplateModel Model -- Ring template model.
	@return number -- Outer bounding radius in studs.
]=]
function RingPlatformsCourseHelper.maxModelRadius(TemplateModel: Model): number
	const CenterFrame: CFrame = GetGeometryBounds(TemplateModel)
	local Farthest = 0
	for _, Descendant: Instance in ipairs(TemplateModel:GetDescendants()) do
		if Descendant:IsA("BasePart") then
			const PartRadius = (Descendant.Position - CenterFrame.Position).Magnitude + Descendant.Size.Magnitude * 0.5
			Farthest = math.max(Farthest, PartRadius)
		end
	end
	return Farthest
end

--[=[
	Scans `Workspace.Baseplates` to compute inset course bounds and individual tile footprints.
	@param ModelRadius number -- Ring outer radius inset from course borders.
	@return (RingSpawnMath.Bounds?, { PlateFootprint }) -- Aggregate bounds and tile list.
]=]
function RingPlatformsCourseHelper.courseBounds(
	ModelRadius: number
): (RingSpawnMath.Bounds?, { PlateFootprint })
	const Footprints = {} :: { PlateFootprint }
	local MinX = math.huge
	local MinZ = math.huge
	local MaxZ = -math.huge
	local MaxCourseX = -math.huge

	const BaseplatesContainer = Workspace:FindFirstChild("Baseplates")
	const SourceChildren = if BaseplatesContainer then BaseplatesContainer:GetChildren() else Workspace:GetChildren()
	for _, Child: Instance in ipairs(SourceChildren) do
		if Child:IsA("BasePart") and Child.Name:match("^Baseplate%d+$") then
			const SpawnMinZ = Child:GetAttribute("SpawnMinZ")
			const SpawnMaxZ = Child:GetAttribute("SpawnMaxZ")
			const Footprint: PlateFootprint = {
				minX = Child.Position.X - Child.Size.X * 0.5,
				maxX = Child.Position.X + Child.Size.X * 0.5,
				minZ = if type(SpawnMinZ) == "number" then SpawnMinZ else Child.Position.Z - Child.Size.Z * 0.5,
				maxZ = if type(SpawnMaxZ) == "number" then SpawnMaxZ else Child.Position.Z + Child.Size.Z * 0.5,
			}
			table.insert(Footprints, Footprint)
			if Footprint.minX < COURSE_START_X then
				MaxCourseX = math.max(MaxCourseX, math.min(Footprint.maxX, COURSE_START_X))
			end
			MinX = math.min(MinX, Footprint.minX)
			MinZ = math.min(MinZ, Footprint.minZ)
			MaxZ = math.max(MaxZ, Footprint.maxZ)
		end
	end

	if #Footprints == 0 then
		return nil, Footprints
	end
	return {
		minX = math.max(MinX, COURSE_FINISH_X) + ModelRadius,
		maxX = MaxCourseX - ModelRadius,
		minZ = MinZ + ModelRadius,
		maxZ = MaxZ - ModelRadius,
	},
		Footprints
end

--[=[
	Tests whether the ring center and all four outer radius corners are supported by course baseplates.
	@param SpawnPoint RingSpawnMath.Spawn -- Candidate ring spawn coordinate.
	@param Plates { PlateFootprint } -- Course tile footprints.
	@param ModelRadius number -- Ring outer radius in studs.
	@return boolean -- True when fully supported above the course.
]=]
function RingPlatformsCourseHelper.aboveCourse(
	SpawnPoint: RingSpawnMath.Spawn,
	Plates: { PlateFootprint },
	ModelRadius: number
): boolean
	for _, Offset in ipairs(ProbeCornerOffsets) do
		const ProbeX = SpawnPoint.x + Offset[1] * ModelRadius
		const ProbeZ = SpawnPoint.z + Offset[2] * ModelRadius
		local IsSupported = false
		for _, Plate: PlateFootprint in ipairs(Plates) do
			if ProbeX >= Plate.minX and ProbeX <= Plate.maxX and ProbeZ >= Plate.minZ and ProbeZ <= Plate.maxZ then
				IsSupported = true
				break
			end
		end
		if not IsSupported then
			return false
		end
	end
	return true
end

--[=[
	Collects active `BossCourse` hitbox parts when bosses are enabled.
	@return { BasePart } -- List of boss hitbox parts.
]=]
function RingPlatformsCourseHelper.collectBossHitboxes(): { BasePart }
	const Hitboxes = {} :: { BasePart }
	const BossCourse = if BOSSES_ENABLED then Workspace:FindFirstChild("BossCourse") else nil
	if BossCourse then
		for _, BossChild: Instance in ipairs(BossCourse:GetChildren()) do
			if BossChild:IsA("Model") and BossChild.Name:match("^Boss%d+$") then
				const Hitbox = BossChild:FindFirstChild("Hitbox")
				if Hitbox and Hitbox:IsA("BasePart") then
					table.insert(Hitboxes, Hitbox)
				end
			end
		end
	end
	return Hitboxes
end

--[=[
	Checks that a candidate ring coordinate maintains `Clearance` distance outside all boss hitboxes.
	@param SpawnPoint RingSpawnMath.Spawn -- Candidate ring coordinate.
	@param Hitboxes { BasePart } -- Active boss hitbox parts.
	@param Clearance number -- Required clearance distance in studs.
	@return boolean -- True when clear of all boss hitboxes.
]=]
function RingPlatformsCourseHelper.clearOfBosses(
	SpawnPoint: RingSpawnMath.Spawn,
	Hitboxes: { BasePart },
	Clearance: number
): boolean
	if not BOSSES_ENABLED then
		return true
	end
	const WorldPos = Vector3.new(SpawnPoint.x, SpawnPoint.y, SpawnPoint.z)
	const ClearanceSq = Clearance * Clearance
	for _, Hitbox: BasePart in ipairs(Hitboxes) do
		const LocalPos = Hitbox.CFrame:PointToObjectSpace(WorldPos)
		const HalfSize = Hitbox.Size * 0.5
		const Dx = math.max(math.abs(LocalPos.X) - HalfSize.X, 0)
		const Dy = math.max(math.abs(LocalPos.Y) - HalfSize.Y, 0)
		const Dz = math.max(math.abs(LocalPos.Z) - HalfSize.Z, 0)
		if Dx * Dx + Dy * Dy + Dz * Dz < ClearanceSq then
			return false
		end
	end
	return true
end

--[=[
	Samples live player root positions as both a flat array and a player-keyed map.
	@return ({ Vector3 }, { [Player]: Vector3 }) -- Position array and player map.
]=]
function RingPlatformsCourseHelper.playerPositions(): ({ Vector3 }, { [Player]: Vector3 })
	const MemberMap = FlightPropVisibility.playerPositions()
	const PositionList = {} :: { Vector3 }
	for _, Pos: Vector3 in pairs(MemberMap) do
		table.insert(PositionList, Pos)
	end
	return PositionList, MemberMap
end

--[=[
	Tests whether any player is within `MaxDistance` studs of a ring spawn coordinate.
	@param SpawnPoint RingSpawnMath.Spawn -- Ring spawn coordinate.
	@param Positions { Vector3 } -- Live player root positions.
	@param MaxDistance number -- Exclusion radius in studs.
	@return boolean -- True when a player is within `MaxDistance`.
]=]
function RingPlatformsCourseHelper.withinPlayerDistance(
	SpawnPoint: RingSpawnMath.Spawn,
	Positions: { Vector3 },
	MaxDistance: number
): boolean
	const TargetPos = Vector3.new(SpawnPoint.x, SpawnPoint.y, SpawnPoint.z)
	for _, PlayerPos: Vector3 in ipairs(Positions) do
		if (TargetPos - PlayerPos).Magnitude <= MaxDistance then
			return true
		end
	end
	return false
end

--[=[
	Creates a new dormant ring runtime entry with a unique GUID and weak-keyed session crossing cache.
	@param SpawnPoint RingSpawnMath.Spawn -- Allocated 3D ring coordinate.
	@return Entry -- Initialized dormant ring entry.
]=]
function RingPlatformsCourseHelper.newEntry(SpawnPoint: RingSpawnMath.Spawn): Entry
	return {
		ringId = HttpService:GenerateGUID(false),
		point = SpawnPoint,
		model = nil,
		root = nil,
		yellowBase = nil,
		crossings = setmetatable({}, { __mode = "k" }) :: any,
		entranceTween = nil,
		entranceConnection = nil,
		nextSpawnAttempt = 0,
	}
end

--[=[
	Resets crossing states, cancels entrance tweens, unregisters from `ActiveEntries`, and optionally destroys the model.
	@param TargetEntry Entry -- Ring runtime entry to release.
	@param ActiveEntries { [Entry]: boolean } -- Set of currently streamed-in active ring entries.
	@param ShouldDestroyModel boolean -- True to destroy `TargetEntry.model`.
]=]
function RingPlatformsCourseHelper.releaseVisual(
	TargetEntry: Entry,
	ActiveEntries: { [Entry]: boolean },
	ShouldDestroyModel: boolean
)
	ActiveEntries[TargetEntry] = nil
	TargetEntry.yellowBase = nil
	for _, CrossingState in pairs(TargetEntry.crossings) do
		RingCrossingMath.reset(CrossingState)
	end
	if TargetEntry.entranceConnection then
		TargetEntry.entranceConnection:Disconnect()
		TargetEntry.entranceConnection = nil
	end
	if TargetEntry.entranceTween then
		TargetEntry.entranceTween:Cancel()
		TargetEntry.entranceTween = nil
	end
	if ShouldDestroyModel and TargetEntry.model then
		TargetEntry.model:Destroy()
	end
	TargetEntry.model = nil
	TargetEntry.root = nil
end

--[=[
	Creates a fresh `Random`-backed `RingSpawnMath.RandomSource`.
	@return RingSpawnMath.RandomSource -- Wrapped random generator.
]=]
function RingPlatformsCourseHelper.randomSource(): RingSpawnMath.RandomSource
	const Rng = Random.new()
	return {
		NextNumber = function(): number
			return Rng:NextNumber()
		end,
	}
end

return table.freeze(RingPlatformsCourseHelper)
