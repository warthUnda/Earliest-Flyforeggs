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
const RingChainRules = require(UtilitiesFolder.Flight.Core.RingChainRules)
const RingSpawnMath = require(CoreFolder:WaitForChild("RingSpawnMath"))
const SpawnOccupancy = require(CoreFolder:WaitForChild("SpawnOccupancy"))
const MountainSpawnClearance = require(CoreFolder:WaitForChild("MountainSpawnClearance"))
const RingPlatformsCourseHelper = require(script.Parent:WaitForChild("RingPlatformsCourseHelper"))

-- Configs --
const ENTRY_HEIGHT = RingPlatformsCourseHelper.ENTRY_HEIGHT
const BOSS_CLEARANCE = RingPlatformsCourseHelper.BOSS_CLEARANCE

type Chain = RingPlatformsCourseHelper.Chain
type Entry = RingPlatformsCourseHelper.Entry
type CellState = RingPlatformsCourseHelper.CellState
type PlateFootprint = RingPlatformsCourseHelper.PlateFootprint

type AnchorCandidate = {
	entry: Entry,
	cell: CellState,
}

export type ChainContext = {
	cells: { CellState },
	bounds: RingSpawnMath.Bounds,
	plates: { PlateFootprint },
	bossHitboxes: { BasePart },
	modelRadius: number,
	occupancy: SpawnOccupancy.Occupancy,
	folder: Folder,
	activeEntries: { [Entry]: boolean },
	allowedSpawn: (RingSpawnMath.Spawn) -> boolean,
	onUpdatePlanned: (number, { number }) -> (),
}

-- Tables --
const RingPlatformsChainHelper = {}

-- Functions --
-- ============================================================================
-- 1. MULTI-RING LUCK CHAIN EXTENSION & CORRIDOR SWEEP VALIDATION
-- ============================================================================

--[=[
	Creates a stateful ring-chain extender that upgrades natural or fallback spawns into 3-ring luck chains in Zones 2–4.
	@param Context ChainContext -- Course cells, bounds, occupancy, and count callbacks.
	@return () -> () -- Idempotent `extendChains()` closure.
]=]
function RingPlatformsChainHelper.createExtender(Context: ChainContext): () -> ()
	const ChainCounts = { 0, 0, 0, 0 }
	const ChainSlots = { {}, {}, {}, {} } :: { { [number]: boolean } }
	const Rng = Random.new()
	const ClearanceRadius = Context.modelRadius + ENTRY_HEIGHT + 12

	const ObstacleRoots = { Workspace.Terrain } :: { Instance }
	for _, RootName: string in ipairs({ "Props", "Baseplates", "BossCourse" }) do
		const FoundRoot = Workspace:FindFirstChild(RootName)
		if FoundRoot then
			table.insert(ObstacleRoots, FoundRoot)
		end
	end

	const CorridorOverlap = OverlapParams.new()
	CorridorOverlap.FilterType = Enum.RaycastFilterType.Include
	CorridorOverlap.FilterDescendantsInstances = ObstacleRoots
	CorridorOverlap.RespectCanCollide = true
	CorridorOverlap.MaxParts = 1

	const CorridorSweep = RaycastParams.new()
	CorridorSweep.FilterType = Enum.RaycastFilterType.Include
	CorridorSweep.FilterDescendantsInstances = ObstacleRoots
	CorridorSweep.RespectCanCollide = true

	for Zone = 1, 4 do
		Context.folder:SetAttribute(`RingChainCountZone{Zone}`, 0)
	end

	const function TryExtendAnchor(
		Anchor: AnchorCandidate,
		Zone: number,
		Slot: number,
		Window: RingChainRules.Window
	): boolean
		const AnchorEntry = Anchor.entry
		const AnchorPoint = AnchorEntry.point
		if
			ChainSlots[Zone][Slot]
			or AnchorEntry.chain
			or RingChainRules.zone(AnchorPoint.x) ~= Zone
			or not RingChainRules.contains(Window, AnchorPoint.x)
		then
			return false
		end

		const AddedPoints = {} :: { RingSpawnMath.Spawn }
		const ReservedCenters = {} :: { SpawnOccupancy.Center }
		for ChainIdx = 2, RingChainRules.Length do
			const NextPoint: RingSpawnMath.Spawn = {
				x = AnchorPoint.x - RingChainRules.Spacing * (ChainIdx - 1),
				y = AnchorPoint.y,
				z = AnchorPoint.z,
				slot = AnchorPoint.slot,
			}
			if
				RingChainRules.zone(NextPoint.x) ~= Zone
				or not RingChainRules.contains(Window, NextPoint.x)
				or NextPoint.x < Context.bounds.minX
				or not RingPlatformsCourseHelper.aboveCourse(NextPoint, Context.plates, Context.modelRadius)
				or not MountainSpawnClearance.clear(
					Vector3.new(NextPoint.x, NextPoint.y, NextPoint.z),
					ClearanceRadius
				)
				or not RingPlatformsCourseHelper.clearOfBosses(
					NextPoint,
					Context.bossHitboxes,
					BOSS_CLEARANCE + ClearanceRadius
				)
			then
				return false
			end
			table.insert(AddedPoints, NextPoint)
			table.insert(ReservedCenters, { x = NextPoint.x, y = NextPoint.y, z = NextPoint.z })
		end

		const ChainSpan = RingChainRules.Spacing * (RingChainRules.Length - 1)
		const OriginVec = Vector3.new(AnchorPoint.x, AnchorPoint.y, AnchorPoint.z)
		const TravelVec = Vector3.new(-ChainSpan, 0, 0)
		const BoxHits = Workspace:GetPartBoundsInBox(
			CFrame.new(OriginVec + TravelVec * 0.5),
			Vector3.new(ChainSpan + ClearanceRadius * 2, ClearanceRadius * 2, ClearanceRadius * 2),
			CorridorOverlap
		)
		if
			#BoxHits > 0
			or Workspace:Spherecast(OriginVec, ClearanceRadius, TravelVec, CorridorSweep)
			or not Context.occupancy:extend(AnchorPoint, ReservedCenters)
		then
			return false
		end

		const NewChain: Chain = {
			id = AnchorEntry.ringId,
			zone = Zone,
			slot = Slot,
			progress = setmetatable({}, { __mode = "k" }) :: any,
		}
		AnchorEntry.chain = NewChain
		AnchorEntry.chainIndex = 1
		if AnchorEntry.model then
			RingPlatformsCourseHelper.releaseVisual(AnchorEntry, Context.activeEntries, true)
		end

		for OffsetIdx: number, ExtraPoint: RingSpawnMath.Spawn in ipairs(AddedPoints) do
			const ExtraEntry = RingPlatformsCourseHelper.newEntry(ExtraPoint)
			ExtraEntry.chain = NewChain
			ExtraEntry.chainIndex = OffsetIdx + 1
			table.insert(Anchor.cell.entries, ExtraEntry)
		end

		ChainSlots[Zone][Slot] = true
		ChainCounts[Zone] += 1
		Context.folder:SetAttribute(`RingChainAnchorXZone{Zone}Slot{Slot}`, AnchorPoint.x)
		Context.folder:SetAttribute(`RingChainTargetXZone{Zone}Slot{Slot}`, Window.targetX)
		Context.folder:SetAttribute(`RingChainCountZone{Zone}`, ChainCounts[Zone])
		Context.onUpdatePlanned(#AddedPoints, ChainCounts)
		return true
	end

	return function()
		if
			ChainCounts[2] == RingChainRules.Counts[2]
			and ChainCounts[3] == RingChainRules.Counts[3]
			and ChainCounts[4] == RingChainRules.Counts[4]
		then
			return
		end

		const NaturalAnchors = {} :: { AnchorCandidate }
		for _, State: CellState in ipairs(Context.cells) do
			for _, CandidateEntry: Entry in ipairs(State.entries) do
				if not CandidateEntry.chain then
					table.insert(NaturalAnchors, { entry = CandidateEntry, cell = State })
				end
			end
		end

		for Zone = 2, 4 do
			for Slot = 1, RingChainRules.Counts[Zone] do
				if ChainSlots[Zone][Slot] then
					continue
				end
				const Window = RingChainRules.window(Zone, Slot, Context.bounds.minX, Context.bounds.maxX)
				const MatchingAnchors = {} :: { AnchorCandidate }
				for _, Anchor: AnchorCandidate in ipairs(NaturalAnchors) do
					if not Anchor.entry.chain and RingChainRules.contains(Window, Anchor.entry.point.x) then
						table.insert(MatchingAnchors, Anchor)
					end
				end

				table.sort(MatchingAnchors, function(Left: AnchorCandidate, Right: AnchorCandidate): boolean
					const FirstDist = math.abs(Left.entry.point.x - Window.targetX)
					const SecondDist = math.abs(Right.entry.point.x - Window.targetX)
					if FirstDist == SecondDist then
						return Left.entry.ringId < Right.entry.ringId
					end
					return FirstDist < SecondDist
				end)

				for _, Anchor: AnchorCandidate in ipairs(MatchingAnchors) do
					if TryExtendAnchor(Anchor, Zone, Slot, Window) then
						break
					end
				end
				if ChainSlots[Zone][Slot] then
					continue
				end

				const FallbackCells = table.clone(Context.cells)
				table.sort(FallbackCells, function(Left: CellState, Right: CellState): boolean
					const LeftCenter = Left.geometry.minX + Left.geometry.sizeX * 0.5
					const RightCenter = Right.geometry.minX + Right.geometry.sizeX * 0.5
					return math.abs(LeftCenter - Window.targetX) < math.abs(RightCenter - Window.targetX)
				end)

				const ChainTailMargin = RingChainRules.Spacing * (RingChainRules.Length - 1)
				for CellIdx: number, CandidateCell: CellState in ipairs(FallbackCells) do
					const SourceGeom = CandidateCell.geometry
					const ClippedMinX = math.max(SourceGeom.minX, Window.minX + ChainTailMargin)
					const ClippedMaxX = math.min(SourceGeom.minX + SourceGeom.sizeX, Window.maxX)
					if ClippedMaxX <= ClippedMinX then
						continue
					end

					const ForcedGeometry: RingSpawnMath.Cell = {
						minX = ClippedMinX,
						minZ = SourceGeom.minZ,
						sizeX = ClippedMaxX - ClippedMinX,
						sizeZ = SourceGeom.sizeZ,
						preferredZBand = Rng:NextInteger(1, 3),
						targetCount = 1,
						spawns = {},
					}
					const ForcedState: CellState = { geometry = ForcedGeometry, entries = {} }

					for _ = 1, 9 do
						const ReplenishedPoint = RingSpawnMath.replenish(
							ForcedGeometry,
							RingPlatformsCourseHelper.randomSource(),
							Context.allowedSpawn
						)[1]
						if not ReplenishedPoint then
							continue
						end
						const ForcedEntry = RingPlatformsCourseHelper.newEntry(ReplenishedPoint)
						if TryExtendAnchor({ entry = ForcedEntry, cell = ForcedState }, Zone, Slot, Window) then
							table.insert(ForcedState.entries, ForcedEntry)
							table.insert(Context.cells, ForcedState)
							Context.onUpdatePlanned(1, ChainCounts)
							break
						end
						table.clear(ForcedGeometry.spawns)
						Context.occupancy:release(ReplenishedPoint)
					end

					if ChainSlots[Zone][Slot] then
						break
					end
					if CellIdx % 32 == 0 then
						task.wait()
					end
				end
			end
		end
	end
end

return table.freeze(RingPlatformsChainHelper)
