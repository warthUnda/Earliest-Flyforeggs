--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const LocalPlayer = Players.LocalPlayer :: Player

-- Libraries --
const RunTrace = require(ReplicatedStorage.Shared.Utilities.Flight.Core.RunTrace)

-- Configs --
const GRID_STEP = 5
const DEFAULT_CAPTURE_RADIUS = 93.4375
const WATCHED_PROPERTIES = { "CFrame", "Size", "CanCollide", "CollisionGroup" }
const EXCLUDED_FOLDER_NAMES = { "SpawnedNests", "NestSpawnPoints", "SpawnedSprings", "SpawnedRings" }

export type Segment = {
	a: Vector3,
	b: Vector3,
}

export type Guide = {
	ring: Model?,
	center: Vector3,
	builtAt: number,
	revision: number,
	builtRevision: number,
	shown: boolean,
	geometryChangedAt: number,
	invalidationQueued: boolean,
	fadeRing: Model?,
	fade: number?,
}

export type WatchedGeometry = {
	frame: CFrame,
	size: Vector3,
	collidable: boolean,
	connections: { RBXScriptConnection },
}

export type HumanoidClassification = {
	present: boolean,
	connections: { RBXScriptConnection },
}

-- Tables --
const NestGuidanceGeometryHelper = {
	GRID_STEP = GRID_STEP,
	DEFAULT_CAPTURE_RADIUS = DEFAULT_CAPTURE_RADIUS,
}

-- Local Functions --
const function HasHumanoid(
	TargetModel: Model,
	HumanoidModels: { [Model]: HumanoidClassification }
): boolean
	local State = HumanoidModels[TargetModel]
	if not State then
		const Record: HumanoidClassification = {
			present = TargetModel:FindFirstChildOfClass("Humanoid") ~= nil,
			connections = {},
		}
		HumanoidModels[TargetModel] = Record
		Record.connections = {
			TargetModel.ChildAdded:Connect(function(Child: Instance)
				if Child:IsA("Humanoid") then
					Record.present = true
				end
			end),
			TargetModel.ChildRemoved:Connect(function(Child: Instance)
				if Child:IsA("Humanoid") then
					Record.present = TargetModel:FindFirstChildOfClass("Humanoid") ~= nil
				end
			end),
			TargetModel.AncestryChanged:Connect(function()
				if not TargetModel:IsDescendantOf(Workspace) then
					for _, Connection: RBXScriptConnection in Record.connections do
						Connection:Disconnect()
					end
					HumanoidModels[TargetModel] = nil
				end
			end),
		}
		State = Record
	end
	return State.present
end

-- Functions --
-- ============================================================================
-- 1. GEOMETRY OBSERVATION & RAYCAST FILTERING
-- ============================================================================

--[=[
	Computes the speed-scaled contour preparation radius around the player's root part.
	@param Root BasePart -- Local player's HumanoidRootPart.
	@param PreviewRadius number -- Base nest preview visibility radius.
	@return number -- Expanded contour preparation radius in studs.
]=]
function NestGuidanceGeometryHelper.PreparationRadius(Root: BasePart, PreviewRadius: number): number
	return PreviewRadius + math.clamp(Root.AssemblyLinearVelocity.Magnitude * 2, 150, 600)
end

--[=[
	Determines whether a Workspace descendant should be excluded from nest contour raycasts and invalidation.
	@param Target Instance -- Candidate Workspace descendant.
	@param GuidesFolder Folder -- LocalNestCaptureRings container folder.
	@param HumanoidModels { [Model]: HumanoidClassification } -- Cached humanoid model lookup.
	@return boolean -- True when Target is non-terrain gameplay or character geometry.
]=]
function NestGuidanceGeometryHelper.IsIgnored(
	Target: Instance,
	GuidesFolder: Folder,
	HumanoidModels: { [Model]: HumanoidClassification }
): boolean
	local Ancestor: Instance? = Target
	while Ancestor and Ancestor ~= Workspace do
		const ParentInst = Ancestor.Parent
		const IsPlateFence = Ancestor.Name == "Fence"
			and ParentInst ~= nil
			and string.match(ParentInst.Name, "^PlayerPlate%d+$") ~= nil
		if
			Ancestor == GuidesFolder
			or Ancestor.Name == "SpawnedNests"
			or Ancestor.Name == "NestSpawnPoints"
			or Ancestor.Name == "SpawnedSprings"
			or Ancestor.Name == "SpawnedRings"
			or IsPlateFence
			or (Ancestor:IsA("Model") and HasHumanoid(Ancestor, HumanoidModels))
		then
			return true
		end
		Ancestor = ParentInst
	end
	return false
end

--[=[
	Invalidates any visible nest capture guide rings overlapping a mutated or newly streamed collidable part.
	@param PartFrame CFrame -- World CFrame of the changed part.
	@param PartSize Vector3 -- Size of the changed part.
	@param SourceInstance Instance -- Changed BasePart for RunTrace logging.
	@param VisibleGuides { [Model]: Guide } -- Active nest guide map.
]=]
function NestGuidanceGeometryHelper.InvalidateGeometry(
	PartFrame: CFrame,
	PartSize: Vector3,
	SourceInstance: Instance,
	VisibleGuides: { [Model]: Guide }
)
	if next(VisibleGuides) == nil then
		return
	end
	const NestsFolder = Workspace:FindFirstChild("SpawnedNests")
	const RadiusAttr = if NestsFolder then NestsFolder:GetAttribute("CaptureRadius") else nil
	const Radius = if type(RadiusAttr) == "number" then RadiusAttr else DEFAULT_CAPTURE_RADIUS
	const Reach = Radius + 64
	const Half = PartSize / 2
	const Right = PartFrame.RightVector
	const Up = PartFrame.UpVector
	const Look = PartFrame.LookVector
	const Extent = Vector3.new(
		math.abs(Right.X) * Half.X + math.abs(Up.X) * Half.Y + math.abs(Look.X) * Half.Z,
		math.abs(Right.Y) * Half.X + math.abs(Up.Y) * Half.Y + math.abs(Look.Y) * Half.Z,
		math.abs(Right.Z) * Half.X + math.abs(Up.Z) * Half.Y + math.abs(Look.Z) * Half.Z
	)

	for NestModel: Model, GuideEntry: Guide in VisibleGuides do
		const Offset = PartFrame.Position - GuideEntry.center
		const Overlaps = math.abs(Offset.X) <= Radius + GRID_STEP + Extent.X
			and math.abs(Offset.Z) <= Radius + GRID_STEP + Extent.Z
			and Offset.Y + Extent.Y >= -Reach
			and Offset.Y - Extent.Y <= Reach
		if Overlaps then
			GuideEntry.geometryChangedAt = os.clock()
			if not GuideEntry.invalidationQueued then
				GuideEntry.revision += 1
				GuideEntry.invalidationQueued = true
				task.defer(function()
					GuideEntry.invalidationQueued = false
					if VisibleGuides[NestModel] ~= GuideEntry then
						return
					end
					if GuideEntry.ring then
						if RunTrace.enabled() then
							RunTrace.write(
								LocalPlayer,
								"indicator.geometry_invalidated",
								{ center = GuideEntry.center, geometry = SourceInstance }
							)
						end
						GuideEntry.ring:Destroy()
						GuideEntry.ring = nil
					end
				end)
			end
		end
	end
end

--[=[
	Refreshes property-change observers on nearby collidable BaseParts surrounding active guide centers.
	@param NestsFolder Instance? -- Workspace.SpawnedNests container.
	@param GuidesFolder Folder -- LocalNestCaptureRings container.
	@param VisibleGuides { [Model]: Guide } -- Active nest guide map.
	@param WatchedMap { [BasePart]: WatchedGeometry } -- Active watched BasePart map.
	@param HumanoidModels { [Model]: HumanoidClassification } -- Cached humanoid model lookup.
	@param OnGeometryChanged (Target: Instance) -> () -- Immediate invalidation callback for newly observed parts.
]=]
function NestGuidanceGeometryHelper.RefreshObservers(
	NestsFolder: Instance?,
	GuidesFolder: Folder,
	VisibleGuides: { [Model]: Guide },
	WatchedMap: { [BasePart]: WatchedGeometry },
	HumanoidModels: { [Model]: HumanoidClassification },
	OnGeometryChanged: (Target: Instance) -> ()
)
	const Wanted = {} :: { [BasePart]: boolean }
	const RadiusAttr = if NestsFolder then NestsFolder:GetAttribute("CaptureRadius") else nil
	const Radius = if type(RadiusAttr) == "number" then RadiusAttr else DEFAULT_CAPTURE_RADIUS
	const Reach = Radius + 64
	const Query = OverlapParams.new()
	Query.RespectCanCollide = false
	const BoxSize = Vector3.new(Radius * 2 + GRID_STEP * 2, Reach * 2, Radius * 2 + GRID_STEP * 2)

	for _, GuideEntry: Guide in VisibleGuides do
		for _, Part: BasePart in Workspace:GetPartBoundsInBox(CFrame.new(GuideEntry.center), BoxSize, Query) do
			if not NestGuidanceGeometryHelper.IsIgnored(Part, GuidesFolder, HumanoidModels) then
				Wanted[Part] = true
				if not WatchedMap[Part] then
					const State: WatchedGeometry = {
						frame = Part.CFrame,
						size = Part.Size,
						collidable = Part.CanCollide,
						connections = {},
					}
					WatchedMap[Part] = State
					const function HandlePropertyChange()
						if State.collidable then
							NestGuidanceGeometryHelper.InvalidateGeometry(State.frame, State.size, Part, VisibleGuides)
						end
						State.frame = Part.CFrame
						State.size = Part.Size
						State.collidable = Part.CanCollide
						if State.collidable then
							NestGuidanceGeometryHelper.InvalidateGeometry(State.frame, State.size, Part, VisibleGuides)
						end
					end
					for _, PropName: string in WATCHED_PROPERTIES do
						table.insert(State.connections, Part:GetPropertyChangedSignal(PropName):Connect(HandlePropertyChange))
					end
					OnGeometryChanged(Part)
				end
			end
		end
	end

	for Part: BasePart, State: WatchedGeometry in WatchedMap do
		if not Wanted[Part] then
			for _, Connection: RBXScriptConnection in State.connections do
				Connection:Disconnect()
			end
			WatchedMap[Part] = nil
		end
	end
end

--[=[
	Builds RaycastParams excluding gameplay props, player fences, characters, and guide rings.
	@param GuidesFolder Folder -- LocalNestCaptureRings container.
	@return RaycastParams -- Configured ground-contour RaycastParams.
]=]
function NestGuidanceGeometryHelper.BuildGroundParams(GuidesFolder: Folder): RaycastParams
	const Excluded: { Instance } = { GuidesFolder }
	for _, FolderName: string in EXCLUDED_FOLDER_NAMES do
		const Found = Workspace:FindFirstChild(FolderName)
		if Found then
			table.insert(Excluded, Found)
		end
	end
	for _, OtherPlayer: Player in Players:GetPlayers() do
		if OtherPlayer.Character then
			table.insert(Excluded, OtherPlayer.Character)
		end
	end
	for _, Child: Instance in Workspace:GetChildren() do
		if string.match(Child.Name, "^PlayerPlate%d+$") then
			const Fence = Child:FindFirstChild("Fence")
			if Fence then
				table.insert(Excluded, Fence)
			end
		end
	end

	const Params = RaycastParams.new()
	Params.FilterType = Enum.RaycastFilterType.Exclude
	Params.FilterDescendantsInstances = Excluded
	Params.RespectCanCollide = true
	return Params
end

return NestGuidanceGeometryHelper
