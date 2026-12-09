--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const UtilitiesFolder = SharedFolder:WaitForChild("Utilities") :: Folder
const CoreFolder = script.Parent.Parent:WaitForChild("Core") :: Folder

-- Libraries --
const SpringContact = require(UtilitiesFolder.Flight.Core.SpringContact)
const SpringSpawnMath = require(CoreFolder:WaitForChild("SpringSpawnMath"))
const GlideSession = require(script.Parent:WaitForChild("GlideSession"))
const SpringPlatformsCourseHelper = require(script.Parent:WaitForChild("SpringPlatformsCourseHelper"))

-- Configs --
type Entry = SpringPlatformsCourseHelper.Entry
type SpringKind = SpringPlatformsCourseHelper.SpringKind
export type ModelBounds = { minimum: Vector3, maximum: Vector3 }

-- Tables --
const CachedTemplateBounds = {} :: { [Model]: ModelBounds }
const SpringPlatformsBoundsHelper = {}

-- Functions --
-- ============================================================================
-- 1. SPRING ENTRY STATE, TRIGGER LOOKUP & CACHED LOCAL AABB BOUNDS
-- ============================================================================

--[=[
	Creates a new dormant spring platform runtime entry for a planned spawn coordinate.
	@param TargetCell SpringSpawnMath.Cell -- Owning coarse spawn cell.
	@param SpawnPoint SpringSpawnMath.Spawn -- Allocated 3D spawn descriptor.
	@param AnimateArrival boolean? -- Whether to drop-in animate on first stream-in.
	@return Entry -- Initialized dormant entry.
]=]
function SpringPlatformsBoundsHelper.newEntry(
	TargetCell: SpringSpawnMath.Cell,
	SpawnPoint: SpringSpawnMath.Spawn,
	AnimateArrival: boolean?
): Entry
	return {
		cell = TargetCell,
		point = SpawnPoint,
		state = "dormant",
		model = nil,
		root = nil,
		hitbox = nil,
		entranceTween = nil,
		entranceConnection = nil,
		bobTween = nil,
		touchConnections = {},
		nextSpawnAttempt = 0,
		animateArrival = AnimateArrival or false,
		removed = false,
	}
end

--[=[
	Removes a consumed spawn point from its backing cell's active spawn list.
	@param TargetCell SpringSpawnMath.Cell -- Owning coarse spawn cell.
	@param SpawnPoint SpringSpawnMath.Spawn -- Consumed spawn descriptor.
]=]
function SpringPlatformsBoundsHelper.removeSpawn(TargetCell: SpringSpawnMath.Cell, SpawnPoint: SpringSpawnMath.Spawn)
	const FoundIndex = table.find(TargetCell.spawns, SpawnPoint)
	if FoundIndex then
		table.remove(TargetCell.spawns, FoundIndex)
	end
end

--[=[
	Disconnects touch/tween listeners, untracks the spring hitbox, and optionally destroys the model.
	@param TargetEntry Entry -- Spring runtime entry to release.
	@param ShouldDestroyModel boolean -- True to destroy `TargetEntry.model`.
]=]
function SpringPlatformsBoundsHelper.releaseVisual(TargetEntry: Entry, ShouldDestroyModel: boolean)
	if TargetEntry.hitbox then
		TargetEntry.hitbox.CanTouch = false
		TargetEntry.hitbox:RemoveTag(SpringContact.Tag)
		GlideSession.trackSpring(TargetEntry.hitbox, nil)
	end
	for _, Connection: RBXScriptConnection in ipairs(TargetEntry.touchConnections) do
		Connection:Disconnect()
	end
	table.clear(TargetEntry.touchConnections)

	if TargetEntry.entranceConnection then
		TargetEntry.entranceConnection:Disconnect()
		TargetEntry.entranceConnection = nil
	end
	if TargetEntry.entranceTween then
		TargetEntry.entranceTween:Cancel()
		TargetEntry.entranceTween = nil
	end
	if TargetEntry.bobTween then
		TargetEntry.bobTween:Cancel()
		TargetEntry.bobTween = nil
	end
	if ShouldDestroyModel and TargetEntry.model then
		TargetEntry.model:Destroy()
	end
	TargetEntry.model, TargetEntry.root, TargetEntry.hitbox = nil, nil, nil
end

--[=[
	Resolves the physical launcher trigger BasePart inside a small or large spring model.
	@param SpringModel Model -- Cloned spring platform model.
	@param Kind SpringKind -- `"small"` or `"large"`.
	@return BasePart -- Launcher trigger part.
]=]
function SpringPlatformsBoundsHelper.findTrigger(SpringModel: Model, Kind: SpringKind): BasePart
	const InnerSpring = SpringModel:FindFirstChild(if Kind == "small" then "Sonic Spring" else "Spring")
	const TriggerPart = if InnerSpring
		then InnerSpring:FindFirstChild(if Kind == "small" then "Launcher" else "BigSpring")
		else nil
	assert(TriggerPart and TriggerPart:IsA("BasePart"), `Missing {Kind} spring trigger`)
	return TriggerPart
end

--[=[
	Computes and memoizes the pivot-local AABB bounds of a scaled spring platform model.
	@param TemplateModel Model -- Unscaled template key.
	@param ScaledClone Model -- Scaled model instance.
	@return ModelBounds -- Pivot-local minimum and maximum corners.
]=]
function SpringPlatformsBoundsHelper.getTemplateBounds(TemplateModel: Model, ScaledClone: Model): ModelBounds
	const Cached = CachedTemplateBounds[TemplateModel]
	if Cached then
		return Cached
	end

	const PivotFrame = ScaledClone:GetPivot()
	local Minimum = Vector3.new(math.huge, math.huge, math.huge)
	local Maximum = Vector3.new(-math.huge, -math.huge, -math.huge)

	for _, Descendant: Instance in ipairs(ScaledClone:GetDescendants()) do
		if not Descendant:IsA("BasePart") then
			continue
		end
		const HalfSize = Descendant.Size * 0.5
		for _, SignX: number in ipairs({ -1, 1 }) do
			for _, SignY: number in ipairs({ -1, 1 }) do
				for _, SignZ: number in ipairs({ -1, 1 }) do
					const WorldCorner = Descendant.CFrame:PointToWorldSpace(HalfSize * Vector3.new(SignX, SignY, SignZ))
					const LocalCorner = PivotFrame:PointToObjectSpace(WorldCorner)
					Minimum = Minimum:Min(LocalCorner)
					Maximum = Maximum:Max(LocalCorner)
				end
			end
		end
	end

	const Computed: ModelBounds = { minimum = Minimum, maximum = Maximum }
	CachedTemplateBounds[TemplateModel] = Computed
	return Computed
end

return table.freeze(SpringPlatformsBoundsHelper)
