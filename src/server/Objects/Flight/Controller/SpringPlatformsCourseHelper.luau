--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const UtilitiesFolder = SharedFolder:WaitForChild("Utilities") :: Folder
const CoreFolder = script.Parent.Parent:WaitForChild("Core") :: Folder

-- Libraries --
const SystemsConfigs = require(SharedFolder:WaitForChild("SystemsConfigs"))
const GlideMath = require(UtilitiesFolder.Flight.Core.GlideMath)
const GliderCatalog = require(UtilitiesFolder.Flight.Core.GliderCatalog)
const SpringContact = require(UtilitiesFolder.Flight.Core.SpringContact)
const SpringSpawnMath = require(CoreFolder:WaitForChild("SpringSpawnMath"))
const FlightPropVisibility = require(CoreFolder:WaitForChild("FlightPropVisibility"))
const GlideSession = require(script.Parent:WaitForChild("GlideSession"))

-- Configs --
const COURSE_LAYOUT = SystemsConfigs.CourseLayout
const COURSE_START_X = -1000 + COURSE_LAYOUT.StartOffsetX
const COURSE_FINISH_X = COURSE_LAYOUT.Finish.X
const BOSSES_ENABLED = COURSE_LAYOUT.BossesEnabled
const VIEW_DISTANCE = 5265
const RETAIN_DISTANCE = 6318
const MODEL_SCALE = 6.25
const CONTACT_MARGIN = 12
const ENTRY_HEIGHT = 25
const BOSS_CLEARANCE = 100

export type StreamBounds = FlightPropVisibility.Bounds
export type PlateFootprint = { minX: number, maxX: number, minZ: number, maxZ: number }
export type SpringKind = "small" | "large"
export type EntryState = "dormant" | "waiting" | "entering" | "available" | "falling"

export type Entry = {
	cell: SpringSpawnMath.Cell,
	point: SpringSpawnMath.Spawn,
	state: EntryState,
	model: Model?,
	root: BasePart?,
	hitbox: BasePart?,
	entranceTween: Tween?,
	entranceConnection: RBXScriptConnection?,
	bobTween: Tween?,
	touchConnections: { RBXScriptConnection },
	nextSpawnAttempt: number,
	animateArrival: boolean,
	removed: boolean,
}

export type CellState = { geometry: SpringSpawnMath.Cell, entries: { Entry } }

-- Tables --
const StreamBoundsConfig: StreamBounds = table.freeze({
	spawnAhead = VIEW_DISTANCE,
	spawnBehind = 390,
	spawnSideways = VIEW_DISTANCE,
	despawnAhead = RETAIN_DISTANCE,
	despawnBehind = 780,
	despawnSideways = RETAIN_DISTANCE,
})

const SpringPlatformsCourseHelper = {
	STREAM_BOUNDS = StreamBoundsConfig,
	MODEL_SCALE = MODEL_SCALE,
	CONTACT_MARGIN = CONTACT_MARGIN,
	ENTRY_HEIGHT = ENTRY_HEIGHT,
	BOSS_CLEARANCE = BOSS_CLEARANCE,
}

-- Functions --
-- ============================================================================
-- 1. SPRING CONTACT ELIGIBILITY, COURSE BOUNDS & BOSS CLEARANCE
-- ============================================================================

const function IsFiniteNumber(Value: number): boolean
	return Value > -math.huge and Value < math.huge
end

const function BodyRadiusFor(Character: Model, RootPart: BasePart, HitPart: BasePart): number
	local Radius = RootPart.Size.Magnitude * 0.5 + HitPart.Size.Magnitude * 0.5 + CONTACT_MARGIN
	for _, Descendant: Instance in ipairs(Character:GetDescendants()) do
		if Descendant:IsA("JointInstance") and Descendant.Part0 and Descendant.Part1 then
			const FirstPart, SecondPart = Descendant.Part0, Descendant.Part1
			const IsBodyJoint = FirstPart.Parent == Character and SecondPart.Parent == Character
			const IsHitJoint = (FirstPart == HitPart and SecondPart.Parent == Character)
				or (SecondPart == HitPart and FirstPart.Parent == Character)
			if IsBodyJoint or IsHitJoint then
				Radius += Descendant.C0.Position.Magnitude + Descendant.C1.Position.Magnitude
			end
		end
	end
	return Radius
end

--[=[
	Validates latency-bounded reachability between a gliding character limb/root and a spring hitbox.
	@param TargetPlayer Player -- Candidate bouncing player.
	@param RootPart BasePart -- Character `HumanoidRootPart`.
	@param HitPart BasePart -- Touched character limb or root.
	@param HitboxPart BasePart -- Authoritative `SpringHitbox` part.
	@return boolean -- True when contact is physically reachable within latency bounds.
]=]
function SpringPlatformsCourseHelper.contactEligible(
	TargetPlayer: Player,
	RootPart: BasePart,
	HitPart: BasePart,
	HitboxPart: BasePart
): boolean
	const Character = TargetPlayer.Character
	if not Character or RootPart.Parent ~= Character or not HitPart:IsDescendantOf(Character) or not HitPart.CanTouch then
		return false
	end
	const SessionFolder = RootPart:FindFirstChild("GlideSession")
	const GliderId = if SessionFolder then SessionFolder:GetAttribute("GliderId") else nil
	const IndexTrail = if SessionFolder then SessionFolder:GetAttribute("IndexTrail") else nil
	const GliderStats = if type(GliderId) == "string"
		then GliderCatalog.statsFor(GliderId, if type(IndexTrail) == "number" then IndexTrail else nil)
		else nil
	if not GliderStats then
		return false
	end

	const LocalPos = HitboxPart.CFrame:PointToObjectSpace(RootPart.Position)
	const HalfSize = HitboxPart.Size * 0.5
	const OutsideDelta = Vector3.new(
		math.max(math.abs(LocalPos.X) - HalfSize.X, 0),
		math.max(math.abs(LocalPos.Y) - HalfSize.Y, 0),
		math.max(math.abs(LocalPos.Z) - HalfSize.Z, 0)
	)
	const BodyRadius = BodyRadiusFor(Character, RootPart, HitPart)
	const LowerHeight = math.min(RootPart.Position.Y, HitboxPart.Position.Y - HalfSize.Magnitude - BodyRadius)
	const MaxSpeed = GlideSession.speedBound(TargetPlayer, LowerHeight)
	const NetworkPing = TargetPlayer:GetNetworkPing()
	const OutsideDist = OutsideDelta.Magnitude
	if
		not MaxSpeed
		or not IsFiniteNumber(MaxSpeed)
		or MaxSpeed < 0
		or not IsFiniteNumber(NetworkPing)
		or NetworkPing < 0
		or not IsFiniteNumber(BodyRadius)
		or not IsFiniteNumber(OutsideDist)
	then
		return false
	end

	const GraceSeconds = GlideMath.Tuning.MaxFrame + math.min(NetworkPing, SpringContact.Cooldown)
	const MaxAccel = (Workspace.Gravity + GlideMath.Tuning.PitchAcceleration) * GliderStats.Gravity
	const MaxReach = BodyRadius + MaxSpeed * GraceSeconds + MaxAccel * GraceSeconds * GraceSeconds * 0.5
	return IsFiniteNumber(MaxReach) and OutsideDist <= MaxReach
end

--[=[
	Computes the scaled bounding radius of a spring template model around its pivot.
	@param TemplateModel Model -- Unscaled spring template model.
	@return number -- Scaled outer radius in studs.
]=]
function SpringPlatformsCourseHelper.maxModelRadius(TemplateModel: Model): number
	const PivotPos = TemplateModel:GetPivot().Position
	local Farthest = 0
	for _, Descendant: Instance in ipairs(TemplateModel:GetDescendants()) do
		if Descendant:IsA("BasePart") then
			Farthest = math.max(Farthest, (Descendant.Position - PivotPos).Magnitude + Descendant.Size.Magnitude * 0.5)
		end
	end
	return Farthest * MODEL_SCALE
end

--[=[
	Scans `Workspace.Baseplates` to compute overall course bounds and individual tile footprints.
	@return (SpringSpawnMath.Bounds?, { PlateFootprint }) -- Aggregate bounds and tile list.
]=]
function SpringPlatformsCourseHelper.courseBounds(): (SpringSpawnMath.Bounds?, { PlateFootprint })
	const Footprints = {} :: { PlateFootprint }
	local MinX, MinZ, MaxZ, MaxCourseX = math.huge, math.huge, -math.huge, -math.huge

	const BaseplatesContainer = Workspace:FindFirstChild("Baseplates")
	const SourceChildren = if BaseplatesContainer then BaseplatesContainer:GetChildren() else Workspace:GetChildren()
	for _, Child: Instance in ipairs(SourceChildren) do
		if Child:IsA("BasePart") and Child.Name:match("^Baseplate%d+$") then
			const SpawnMinZ, SpawnMaxZ = Child:GetAttribute("SpawnMinZ"), Child:GetAttribute("SpawnMaxZ")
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
			MinX, MinZ, MaxZ = math.min(MinX, Footprint.minX), math.min(MinZ, Footprint.minZ), math.max(MaxZ, Footprint.maxZ)
		end
	end
	if #Footprints == 0 then
		return nil, Footprints
	end
	return { minX = math.max(MinX, COURSE_FINISH_X), maxX = MaxCourseX, minZ = MinZ, maxZ = MaxZ }, Footprints
end

--[=[
	Checks whether a candidate spawn point lies above at least one course baseplate tile.
	@param SpawnPoint SpringSpawnMath.Spawn -- Candidate spawn coordinate.
	@param Plates { PlateFootprint } -- Course tile footprints.
	@return boolean -- True when supported by a course baseplate.
]=]
function SpringPlatformsCourseHelper.aboveCourse(SpawnPoint: SpringSpawnMath.Spawn, Plates: { PlateFootprint }): boolean
	for _, Plate: PlateFootprint in ipairs(Plates) do
		if SpawnPoint.x >= Plate.minX and SpawnPoint.x <= Plate.maxX and SpawnPoint.z >= Plate.minZ and SpawnPoint.z <= Plate.maxZ then
			return true
		end
	end
	return false
end

--[=[
	Collects active `BossCourse` hitbox parts when bosses are enabled.
	@return { BasePart } -- List of boss hitbox parts.
]=]
function SpringPlatformsCourseHelper.collectBossHitboxes(): { BasePart }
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
	Checks that a candidate spawn point maintains `Clearance` distance outside all boss hitboxes.
	@param SpawnPoint SpringSpawnMath.Spawn -- Candidate spawn coordinate.
	@param Hitboxes { BasePart } -- Active boss hitbox parts.
	@param Clearance number -- Required clearance distance in studs.
	@return boolean -- True when clear of all boss hitboxes.
]=]
function SpringPlatformsCourseHelper.clearOfBosses(
	SpawnPoint: SpringSpawnMath.Spawn,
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
function SpringPlatformsCourseHelper.playerPositions(): ({ Vector3 }, { [Player]: Vector3 })
	const MemberMap = FlightPropVisibility.playerPositions()
	const PositionList = {} :: { Vector3 }
	for _, Pos: Vector3 in pairs(MemberMap) do
		table.insert(PositionList, Pos)
	end
	return PositionList, MemberMap
end

--[=[
	Tests whether any player is within `MaxDistance` studs of a spawn coordinate.
	@param SpawnPoint SpringSpawnMath.Spawn -- Spawn coordinate.
	@param Positions { Vector3 } -- Live player root positions.
	@param MaxDistance number -- Exclusion radius in studs.
	@return boolean -- True when a player is within `MaxDistance`.
]=]
function SpringPlatformsCourseHelper.withinPlayerDistance(
	SpawnPoint: SpringSpawnMath.Spawn,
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
	Creates a fresh `Random`-backed `SpringSpawnMath.RandomSource`.
	@return SpringSpawnMath.RandomSource -- Wrapped random generator.
]=]
function SpringPlatformsCourseHelper.randomSource(): SpringSpawnMath.RandomSource
	const Rng = Random.new()
	return {
		NextNumber = function(): number
			return Rng:NextNumber()
		end,
	}
end

return table.freeze(SpringPlatformsCourseHelper)
