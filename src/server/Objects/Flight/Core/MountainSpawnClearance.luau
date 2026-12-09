--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const PropsFolder = Workspace:WaitForChild("Props") :: Folder
const Zone3Folder = PropsFolder:WaitForChild("Zone3") :: Folder
const MountainsModel = Zone3Folder:WaitForChild("MountainLandscape")

-- Libraries --
const SystemsConfigs = require(SharedFolder:WaitForChild("SystemsConfigs"))

-- Configs --
const COURSE_LAYOUT = SystemsConfigs.CourseLayout
const MOUNTAIN_MIN_X = COURSE_LAYOUT.MountainMinX
const MOUNTAIN_MAX_X = COURSE_LAYOUT.MountainMaxX
const FINISH_X = COURSE_LAYOUT.Finish.X
const INV_SQRT_2 = 1 / math.sqrt(2)

-- Variables --
const ClearanceParams = RaycastParams.new()
ClearanceParams.FilterType = Enum.RaycastFilterType.Include
ClearanceParams.FilterDescendantsInstances = {
	MountainsModel,
	PropsFolder:WaitForChild("Zone1"),
	PropsFolder:WaitForChild("Zone2"),
	PropsFolder:WaitForChild("Zone4"),
	Workspace.Terrain,
	Workspace:WaitForChild("CourseBoundary"),
}
ClearanceParams.RespectCanCollide = true

local HighestMountainTopY = -math.huge
for _, Descendant: Instance in ipairs(MountainsModel:GetDescendants()) do
	if Descendant:IsA("BasePart") then
		HighestMountainTopY = math.max(HighestMountainTopY, Descendant.Position.Y + Descendant.Size.Magnitude * 0.5)
	end
end

-- Tables --
const MountainSpawnClearance = {}

-- Functions --
-- ============================================================================
-- 1. MOUNTAIN ELEVATION OFFSET & RAYCAST VOLUME CLEARANCE
-- ============================================================================

--[=[
	Returns the extra vertical spawn elevation applied within the Zone 3 mountain X corridor.
	@param WorldX number -- Course X coordinate.
	@return number -- Vertical offset in studs (`100` inside mountains, `0` elsewhere).
]=]
function MountainSpawnClearance.heightOffset(WorldX: number): number
	return if WorldX < MOUNTAIN_MAX_X and WorldX > MOUNTAIN_MIN_X then 100 else 0
end

--[=[
	Tests whether a sphere around `WorldPosition` is free of mountain interiors, props, terrain, and boundaries.
	@param WorldPosition Vector3 -- Candidate prop center in world space.
	@param ClearanceRadius number -- Required obstacle-free radius in studs.
	@return boolean -- True when all top-down and radial clearance probes miss obstacles.
]=]
function MountainSpawnClearance.clear(WorldPosition: Vector3, ClearanceRadius: number): boolean
	if WorldPosition.X >= 1000 or WorldPosition.X <= FINISH_X then
		return true
	end

	const CastStartY = math.max(HighestMountainTopY, WorldPosition.Y + ClearanceRadius) + 1
	const DiagonalOffset = ClearanceRadius * INV_SQRT_2
	const DownVector = Vector3.new(0, WorldPosition.Y - ClearanceRadius - CastStartY, 0)

	for _, PlanarOffset: Vector3 in ipairs({
		Vector3.zero,
		Vector3.new(DiagonalOffset, 0, DiagonalOffset),
		Vector3.new(DiagonalOffset, 0, -DiagonalOffset),
		Vector3.new(-DiagonalOffset, 0, DiagonalOffset),
		Vector3.new(-DiagonalOffset, 0, -DiagonalOffset),
	}) do
		const RayOrigin = Vector3.new(WorldPosition.X + PlanarOffset.X, CastStartY, WorldPosition.Z + PlanarOffset.Z)
		if Workspace:Raycast(RayOrigin, DownVector, ClearanceParams) then
			return false
		end
	end

	for SpokesIndex = 0, 7 do
		const SpokeAngle = SpokesIndex * (math.pi * 0.25)
		const RadialDir = Vector3.new(math.cos(SpokeAngle), 0, math.sin(SpokeAngle)) * ClearanceRadius
		if Workspace:Raycast(WorldPosition, RadialDir, ClearanceParams) then
			return false
		end
	end
	return true
end

return table.freeze(MountainSpawnClearance)
