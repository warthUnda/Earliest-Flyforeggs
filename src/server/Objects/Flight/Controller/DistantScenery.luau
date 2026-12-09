--!strict
--!native
--!optimize 2

-- Services --
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const CoreFolder = script.Parent.Parent:WaitForChild("Core") :: Folder

-- Libraries --
const FlightPropVisibility = require(CoreFolder:WaitForChild("FlightPropVisibility"))

-- Configs --
type SceneryRecord = {
	model: Model,
	point: FlightPropVisibility.Point,
	bounds: FlightPropVisibility.Bounds,
}

-- Tables --
const DistantScenery = {}

-- Functions --
-- ============================================================================
-- 1. DISTANT HORIZON & COURSE FLOOR PERSISTENT STREAMING
-- ============================================================================

const function RunSceneryLoop()
	const SceneryRecords = {} :: { SceneryRecord }
	const PropsFolder = Workspace:FindFirstChild("Props")
	const Zone3Folder = if PropsFolder then PropsFolder:FindFirstChild("Zone3") else nil
	const MountainLandscape = if Zone3Folder then Zone3Folder:FindFirstChild("MountainLandscape") else nil

	for _, Descendant: Instance in ipairs(Workspace:GetDescendants()) do
		if not Descendant:IsA("Model") or not Descendant:GetAttribute("DistantSceneryVisuals") then
			continue
		end
		const BoxFrame: CFrame, BoxSize: Vector3 = Descendant:GetBoundingBox()
		const PlanarRadius = Vector2.new(BoxSize.X, BoxSize.Z).Magnitude * 0.5
		const IsFrontMountain = Descendant.Name == "DistantVisuals"
			and Descendant.Parent ~= nil
			and Descendant.Parent.Name == "MountainMass_01"
			and MountainLandscape ~= nil
			and Descendant:IsDescendantOf(MountainLandscape)
		const IsMountain = MountainLandscape ~= nil
			and Descendant.Parent ~= nil
			and Descendant.Parent:IsA("Model")
			and Descendant.Parent.Parent == MountainLandscape
		const IsFloor = Descendant:GetAttribute("FixedCourseFloorOwned") == true
		const DistanceScale = if IsMountain and not IsFrontMountain then 1.25 else 1
		const SpawnDistance = if IsFloor then 17000 else 6000 * DistanceScale
		const DespawnDistance = if IsFloor then 17500 else 6500 * DistanceScale

		Descendant:SetAttribute("ForwardSceneryDistance", if IsFrontMountain then 16000 else nil)
		Descendant:SetAttribute(
			"SceneryFadeDistance",
			if IsFloor then 16000 elseif DistanceScale > 1 then 5000 * DistanceScale else nil
		)

		table.insert(SceneryRecords, {
			model = Descendant,
			point = { x = BoxFrame.X, y = BoxFrame.Y, z = BoxFrame.Z },
			bounds = {
				spawnAhead = (if IsFrontMountain then 17000 else SpawnDistance) + PlanarRadius,
				despawnAhead = (if IsFrontMountain then 17500 else DespawnDistance) + PlanarRadius,
				spawnBehind = (if IsFrontMountain then 1600 else SpawnDistance) + PlanarRadius,
				despawnBehind = (if IsFrontMountain then 2000 else DespawnDistance) + PlanarRadius,
				spawnSideways = SpawnDistance + PlanarRadius,
				despawnSideways = DespawnDistance + PlanarRadius,
			},
		})
	end

	while true do
		local ProcessedCount = 0
		local CachedPositions = FlightPropVisibility.playerPositions()
		for _, Record: SceneryRecord in ipairs(SceneryRecords) do
			if Record.model:IsDescendantOf(Workspace) then
				FlightPropVisibility.sync(Record.model, Record.point, Record.bounds, CachedPositions)
			end
			ProcessedCount += 1
			if ProcessedCount % 64 == 0 then
				task.wait(1 / 60)
				CachedPositions = FlightPropVisibility.playerPositions()
			end
		end
		task.wait(0.1)
	end
end

--[=[
	Spawns the background streaming visibility loop for distant mountain silhouettes and course floor models.
]=]
function DistantScenery.start()
	task.spawn(RunSceneryLoop)
end

return table.freeze(DistantScenery)
