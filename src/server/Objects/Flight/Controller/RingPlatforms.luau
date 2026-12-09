--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService
const ServerStorage = game:GetService("ServerStorage") :: ServerStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const CoreFolder = script.Parent.Parent:WaitForChild("Core") :: Folder

-- Libraries --
const SystemsConfigs = require(SharedFolder:WaitForChild("SystemsConfigs"))
const RingSpawnMath = require(CoreFolder:WaitForChild("RingSpawnMath"))
const SpawnOccupancy = require(CoreFolder:WaitForChild("SpawnOccupancy"))
const MountainSpawnClearance = require(CoreFolder:WaitForChild("MountainSpawnClearance"))
const FlightPropVisibility = require(CoreFolder:WaitForChild("FlightPropVisibility"))
const RingPlatformsCourseHelper = require(script.Parent:WaitForChild("RingPlatformsCourseHelper"))
const RingPlatformsModelHelper = require(script.Parent:WaitForChild("RingPlatformsModelHelper"))
const RingPlatformsChainHelper = require(script.Parent:WaitForChild("RingPlatformsChainHelper"))

-- Configs --
const MOUNTAIN_MAX_X = SystemsConfigs.CourseLayout.MountainMaxX
const REFRESH_SECONDS = 1
const REPLENISH_SECONDS = 30
const ENTRY_HEIGHT = RingPlatformsCourseHelper.ENTRY_HEIGHT
const BOSS_CLEARANCE = RingPlatformsCourseHelper.BOSS_CLEARANCE

type StreamBounds = RingPlatformsCourseHelper.StreamBounds
type Entry = RingPlatformsCourseHelper.Entry
type CellState = RingPlatformsCourseHelper.CellState

-- Variables --
local IsStarted = false

-- Tables --
const ActiveEntries = {} :: { [Entry]: boolean }
const RingPlatforms = {}

-- Functions --
-- ============================================================================
-- 1. COURSE BOOST RING GENERATION, CHAIN EXTENSION & STREAMING LOOP
-- ============================================================================

--[=[
	Generates boost rings and 3-ring luck chains across the course and starts Heartbeat crossing and streaming loops.
	@param Occupancy SpawnOccupancy.Occupancy -- Shared course prop spacing occupancy registry.
	@param StreamBounds StreamBounds -- Directional streaming hysteresis bounds shared with `SpringPlatforms`.
]=]
function RingPlatforms.start(Occupancy: SpawnOccupancy.Occupancy, StreamBounds: StreamBounds)
	if IsStarted then
		return
	end
	IsStarted = true

	const RingsStorage = ServerStorage:WaitForChild("Rings")
	const FoundTemplate = RingsStorage:WaitForChild("ring")
	assert(FoundTemplate:IsA("Model"), "ServerStorage.Rings.ring must be a Model")
	const RingTemplate = FoundTemplate :: Model

	const ModelRadius = RingPlatformsCourseHelper.maxModelRadius(RingTemplate)
	const Bounds, CoursePlates = RingPlatformsCourseHelper.courseBounds(ModelRadius)
	if not Bounds then
		warn("[RingPlatforms] no course baseplates found")
		return
	end
	Bounds.earlyMinX = MOUNTAIN_MAX_X

	const BossHitboxes = RingPlatformsCourseHelper.collectBossHitboxes()
	const ClearanceRadius = ModelRadius + ENTRY_HEIGHT + 12
	const function IsAllowedSpawn(Candidate: RingSpawnMath.Spawn): boolean
		Candidate.y += MountainSpawnClearance.heightOffset(Candidate.x)
		return RingPlatformsCourseHelper.aboveCourse(Candidate, CoursePlates, ModelRadius)
			and RingPlatformsCourseHelper.clearOfBosses(Candidate, BossHitboxes, BOSS_CLEARANCE + ClearanceRadius)
			and MountainSpawnClearance.clear(Vector3.new(Candidate.x, Candidate.y, Candidate.z), ClearanceRadius)
			and Occupancy:claim(Candidate)
	end

	const InitialCandidates, GeneratedCells = RingSpawnMath.generate(
		Bounds,
		RingPlatformsCourseHelper.randomSource(),
		IsAllowedSpawn
	)

	const SpawnedFolder = Instance.new("Folder")
	SpawnedFolder.Name = "SpawnedRings"
	SpawnedFolder.Parent = Workspace

	local HeartbeatConnection: RBXScriptConnection? = nil
	HeartbeatConnection = RunService.Heartbeat:Connect(function()
		if not SpawnedFolder.Parent then
			if HeartbeatConnection then
				HeartbeatConnection:Disconnect()
			end
			table.clear(ActiveEntries)
			return
		end
		RingPlatformsModelHelper.updateRingCrossings(SpawnedFolder, ActiveEntries)
	end)

	const CellStates = {} :: { CellState }
	local PlannedCount = 0
	for _, GeneratedCell: RingSpawnMath.Cell in ipairs(GeneratedCells) do
		const State: CellState = { geometry = GeneratedCell, entries = {} }
		for _, Point: RingSpawnMath.Spawn in ipairs(GeneratedCell.spawns) do
			table.insert(State.entries, RingPlatformsCourseHelper.newEntry(Point))
			PlannedCount += 1
		end
		table.insert(CellStates, State)
	end
	SpawnedFolder:SetAttribute("PlannedCount", PlannedCount)
	SpawnedFolder:SetAttribute("NaturalCount", PlannedCount)

	local LatestChainCounts = { 0, 0, 0, 0 }
	const function UpdatePlannedCount(Delta: number, ChainCountsOverride: { number }?)
		if ChainCountsOverride then
			LatestChainCounts = ChainCountsOverride
		end
		PlannedCount += Delta
		SpawnedFolder:SetAttribute("PlannedCount", PlannedCount)
		const ExtraChainRings = 2 * (LatestChainCounts[2] + LatestChainCounts[3] + LatestChainCounts[4])
		SpawnedFolder:SetAttribute("NaturalCount", PlannedCount - ExtraChainRings)
	end

	const ExtendChains = RingPlatformsChainHelper.createExtender({
		cells = CellStates,
		bounds = Bounds,
		plates = CoursePlates,
		bossHitboxes = BossHitboxes,
		modelRadius = ModelRadius,
		occupancy = Occupancy,
		folder = SpawnedFolder,
		activeEntries = ActiveEntries,
		allowedSpawn = IsAllowedSpawn,
		onUpdatePlanned = UpdatePlannedCount,
	})
	ExtendChains()

	local NextReplenishAt = os.clock() + REPLENISH_SECONDS
	const function RefreshRings()
		const Now = os.clock()
		local Positions: { Vector3 }, MemberMap: { [Player]: Vector3 } = RingPlatformsCourseHelper.playerPositions()

		if Now >= NextReplenishAt then
			local AddedCount = 0
			const ReplenishRng = RingPlatformsCourseHelper.randomSource()
			for _, State: CellState in ipairs(CellStates) do
				for _, AddedPoint: RingSpawnMath.Spawn in ipairs(
					RingSpawnMath.replenish(State.geometry, ReplenishRng, IsAllowedSpawn)
				) do
					table.insert(State.entries, RingPlatformsCourseHelper.newEntry(AddedPoint))
					AddedCount += 1
				end
			end
			UpdatePlannedCount(AddedCount, nil)
			ExtendChains()
			NextReplenishAt = Now + REPLENISH_SECONDS
		end

		for _, State: CellState in ipairs(CellStates) do
			for _, TargetEntry: Entry in ipairs(State.entries) do
				const CurrentModel = TargetEntry.model
				if CurrentModel then
					if CurrentModel.Parent ~= SpawnedFolder then
						RingPlatformsCourseHelper.releaseVisual(TargetEntry, ActiveEntries, false)
					elseif
						not FlightPropVisibility.near(
							TargetEntry.point,
							Positions,
							StreamBounds.despawnAhead,
							StreamBounds.despawnBehind,
							StreamBounds.despawnSideways
						)
					then
						RingPlatformsCourseHelper.releaseVisual(TargetEntry, ActiveEntries, true)
					else
						FlightPropVisibility.sync(CurrentModel, TargetEntry.point, StreamBounds, MemberMap)
					end
				elseif
					FlightPropVisibility.near(
						TargetEntry.point,
						Positions,
						StreamBounds.spawnAhead,
						StreamBounds.spawnBehind,
						StreamBounds.spawnSideways
					)
				then
					if Now < TargetEntry.nextSpawnAttempt then
						continue
					end
					if RingPlatformsCourseHelper.withinPlayerDistance(TargetEntry.point, Positions, 50) then
						TargetEntry.nextSpawnAttempt = Now + REFRESH_SECONDS
					else
						TargetEntry.nextSpawnAttempt = 0
						RingPlatformsModelHelper.makeModel(
							TargetEntry,
							RingTemplate,
							SpawnedFolder,
							ActiveEntries,
							StreamBounds,
							MemberMap
						)
						task.wait()
						Positions, MemberMap = RingPlatformsCourseHelper.playerPositions()
					end
				end
			end
		end
	end

	task.spawn(function()
		while SpawnedFolder.Parent do
			RefreshRings()
			task.wait(REFRESH_SECONDS)
		end
	end)
	print(`[RingPlatforms] planned {#InitialCandidates} rings across the course`)
end

return table.freeze(RingPlatforms)
