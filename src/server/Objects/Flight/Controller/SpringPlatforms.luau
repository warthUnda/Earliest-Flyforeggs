--!strict
--!native
--!optimize 2

-- Services --
const Debris = game:GetService("Debris") :: Debris
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const ServerStorage = game:GetService("ServerStorage") :: ServerStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const CoreFolder = script.Parent.Parent:WaitForChild("Core") :: Folder

-- Libraries --
const SystemsConfigs = require(SharedFolder:WaitForChild("SystemsConfigs"))
const SpringSpawnMath = require(CoreFolder:WaitForChild("SpringSpawnMath"))
const SpawnOccupancy = require(CoreFolder:WaitForChild("SpawnOccupancy"))
const MountainSpawnClearance = require(CoreFolder:WaitForChild("MountainSpawnClearance"))
const FlightPropVisibility = require(CoreFolder:WaitForChild("FlightPropVisibility"))
const SpringPlatformsCourseHelper = require(script.Parent:WaitForChild("SpringPlatformsCourseHelper"))
const SpringPlatformsModelHelper = require(script.Parent:WaitForChild("SpringPlatformsModelHelper"))

-- Configs --
const MOUNTAIN_MAX_X = SystemsConfigs.CourseLayout.MountainMaxX
const REFRESH_SECONDS = 1
const REPLENISH_SECONDS = 30
const FALLING_LIFETIME = 6
const STREAM_BOUNDS = SpringPlatformsCourseHelper.STREAM_BOUNDS
const BOSS_CLEARANCE = SpringPlatformsCourseHelper.BOSS_CLEARANCE
const ENTRY_HEIGHT = SpringPlatformsCourseHelper.ENTRY_HEIGHT

export type StreamBounds = SpringPlatformsCourseHelper.StreamBounds
type Entry = SpringPlatformsCourseHelper.Entry
type CellState = SpringPlatformsCourseHelper.CellState

-- Variables --
local IsStarted = false

-- Tables --
const LastBounceByPlayer = {} :: { [Player]: number }
const SpringPlatforms = {
	streamBounds = STREAM_BOUNDS,
}

-- Functions --
-- ============================================================================
-- 1. COURSE SPRING GENERATION, REPLENISHMENT & STREAMING LOOP
-- ============================================================================

--[=[
	Generates stratified spring platform spawns across the course and starts streaming/replenishment loops.
	@param Occupancy SpawnOccupancy.Occupancy -- Shared course prop spacing occupancy registry.
]=]
function SpringPlatforms.start(Occupancy: SpawnOccupancy.Occupancy)
	if IsStarted then
		return
	end
	IsStarted = true

	const SpringsFolder = ServerStorage:WaitForChild("Springs")
	const SmallTemplate = SpringsFolder:WaitForChild("FlyingPlatformSmall")
		:WaitForChild("Generated")
		:WaitForChild("FlyingPlatform")
	const LargeTemplate = SpringsFolder:WaitForChild("FlyingPlatformLarge")
		:WaitForChild("Generated")
		:WaitForChild("FlyingPlatform")
	assert(SmallTemplate:IsA("Model") and LargeTemplate:IsA("Model"), "Spring platforms must be Models")

	const Bounds, CoursePlates = SpringPlatformsCourseHelper.courseBounds()
	if not Bounds then
		warn("[SpringPlatforms] no course baseplates found")
		return
	end

	const MaxRadius = math.max(
		SpringPlatformsCourseHelper.maxModelRadius(SmallTemplate),
		SpringPlatformsCourseHelper.maxModelRadius(LargeTemplate)
	)
	Bounds.maxX -= MaxRadius
	Bounds.earlyMinX = MOUNTAIN_MAX_X

	const BossHitboxes = SpringPlatformsCourseHelper.collectBossHitboxes()
	const function IsAllowedSpawn(Candidate: SpringSpawnMath.Spawn): boolean
		Candidate.y += MountainSpawnClearance.heightOffset(Candidate.x)
		return SpringPlatformsCourseHelper.aboveCourse(Candidate, CoursePlates)
			and SpringPlatformsCourseHelper.clearOfBosses(
				Candidate,
				BossHitboxes,
				BOSS_CLEARANCE + MaxRadius + ENTRY_HEIGHT
			)
			and MountainSpawnClearance.clear(
				Vector3.new(Candidate.x, Candidate.y, Candidate.z),
				MaxRadius + ENTRY_HEIGHT + 12
			)
			and Occupancy:claim(Candidate)
	end

	const InitialCandidates, GeneratedCells = SpringSpawnMath.generate(
		Bounds,
		SpringPlatformsCourseHelper.randomSource(),
		IsAllowedSpawn
	)

	const SpawnedFolder = Instance.new("Folder")
	SpawnedFolder.Name = "SpawnedSprings"
	SpawnedFolder.Parent = Workspace

	const CellStates = {} :: { CellState }
	local PlannedCount = 0
	for _, GeneratedCell: SpringSpawnMath.Cell in ipairs(GeneratedCells) do
		const State: CellState = { geometry = GeneratedCell, entries = {} }
		for _, Point: SpringSpawnMath.Spawn in ipairs(GeneratedCell.spawns) do
			table.insert(State.entries, SpringPlatformsModelHelper.newEntry(GeneratedCell, Point, false))
			PlannedCount += 1
		end
		table.insert(CellStates, State)
	end
	SpawnedFolder:SetAttribute("PlannedCount", PlannedCount)

	Players.PlayerRemoving:Connect(function(LeavingPlayer: Player)
		LastBounceByPlayer[LeavingPlayer] = nil
	end)

	const function UpdatePlannedCount(Delta: number)
		PlannedCount += Delta
		SpawnedFolder:SetAttribute("PlannedCount", PlannedCount)
	end

	const function OnSuccessfulBounce(ConsumedEntry: Entry)
		if ConsumedEntry.removed then
			return
		end
		ConsumedEntry.removed = true
		ConsumedEntry.state = "falling"
		Occupancy:release(ConsumedEntry.point)

		const ActiveModel = ConsumedEntry.model
		const ActiveRoot = ConsumedEntry.root
		SpringPlatformsModelHelper.releaseVisual(ConsumedEntry, false)
		SpringPlatformsModelHelper.removeSpawn(ConsumedEntry.cell, ConsumedEntry.point)
		UpdatePlannedCount(-1)

		if ActiveModel then
			for _, Descendant: Instance in ipairs(ActiveModel:GetDescendants()) do
				if Descendant:IsA("BasePart") then
					Descendant.CanCollide = false
					Descendant.CanTouch = false
					Descendant.CanQuery = false
				end
			end
			if ActiveRoot then
				ActiveRoot.Anchored = false
			end
			Debris:AddItem(ActiveModel, FALLING_LIFETIME)
		end
	end

	local NextReplenishAt = os.clock() + REPLENISH_SECONDS
	const function RefreshSprings()
		const Now = os.clock()
		local Positions: { Vector3 }, MemberMap: { [Player]: Vector3 } = SpringPlatformsCourseHelper.playerPositions()

		if Now >= NextReplenishAt then
			const ReplenishRng = SpringPlatformsCourseHelper.randomSource()
			local AddedCount = 0
			for _, State: CellState in ipairs(CellStates) do
				for _, AddedPoint: SpringSpawnMath.Spawn in ipairs(
					SpringSpawnMath.replenish(State.geometry, ReplenishRng, IsAllowedSpawn)
				) do
					const ShouldAnimate = FlightPropVisibility.near(
						AddedPoint,
						Positions,
						STREAM_BOUNDS.spawnAhead,
						STREAM_BOUNDS.spawnBehind,
						STREAM_BOUNDS.spawnSideways
					)
					table.insert(
						State.entries,
						SpringPlatformsModelHelper.newEntry(State.geometry, AddedPoint, ShouldAnimate)
					)
					AddedCount += 1
				end
			end
			UpdatePlannedCount(AddedCount)
			NextReplenishAt = Now + REPLENISH_SECONDS
		end

		for _, State: CellState in ipairs(CellStates) do
			const Entries = State.entries
			for Index = #Entries, 1, -1 do
				if Entries[Index].removed then
					table.remove(Entries, Index)
				end
			end

			for _, TargetEntry: Entry in ipairs(Entries) do
				if TargetEntry.removed then
					continue
				end
				const CurrentModel = TargetEntry.model
				if CurrentModel then
					if CurrentModel.Parent ~= SpawnedFolder then
						SpringPlatformsModelHelper.releaseVisual(TargetEntry, false)
						TargetEntry.state = "dormant"
					elseif
						not FlightPropVisibility.near(
							TargetEntry.point,
							Positions,
							STREAM_BOUNDS.despawnAhead,
							STREAM_BOUNDS.despawnBehind,
							STREAM_BOUNDS.despawnSideways
						)
					then
						SpringPlatformsModelHelper.releaseVisual(TargetEntry, true)
						TargetEntry.state = "dormant"
					else
						FlightPropVisibility.sync(CurrentModel, TargetEntry.point, STREAM_BOUNDS, MemberMap)
					end
				elseif
					FlightPropVisibility.near(
						TargetEntry.point,
						Positions,
						STREAM_BOUNDS.spawnAhead,
						STREAM_BOUNDS.spawnBehind,
						STREAM_BOUNDS.spawnSideways
					)
				then
					if TargetEntry.state == "waiting" and Now < TargetEntry.nextSpawnAttempt then
						continue
					end
					if SpringPlatformsCourseHelper.withinPlayerDistance(TargetEntry.point, Positions, 50) then
						TargetEntry.state = "waiting"
						TargetEntry.nextSpawnAttempt = Now + REFRESH_SECONDS
					else
						const ChosenTemplate = if TargetEntry.point.kind == "small"
							then SmallTemplate
							else LargeTemplate
						const AnimateArrival = TargetEntry.animateArrival
						TargetEntry.animateArrival = false
						SpringPlatformsModelHelper.makeModel(
							TargetEntry,
							ChosenTemplate,
							SpawnedFolder,
							AnimateArrival,
							LastBounceByPlayer,
							OnSuccessfulBounce,
							MemberMap
						)
						task.wait()
						Positions, MemberMap = SpringPlatformsCourseHelper.playerPositions()
					end
				else
					TargetEntry.state = "dormant"
					TargetEntry.animateArrival = false
				end
			end
		end
	end

	task.spawn(function()
		while SpawnedFolder.Parent do
			RefreshSprings()
			task.wait(REFRESH_SECONDS)
		end
	end)
	print(`[SpringPlatforms] planned {#InitialCandidates} springs across the course`)
end

return table.freeze(SpringPlatforms)
