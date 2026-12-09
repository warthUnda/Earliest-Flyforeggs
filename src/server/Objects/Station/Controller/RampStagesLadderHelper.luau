--!strict
--!native
--!optimize 2

-- Services --
const ServerStorage = game:GetService("ServerStorage") :: ServerStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Configs --
const STAGE_FOLDER = "MegaRampStages"
const DEFAULT_STAGE_NAME = "MegaRampDefault"

-- Tables --
const SurfaceProperties = {
	"CFrame",
	"Size",
	"Color",
	"Material",
	"MaterialVariant",
	"Transparency",
	"Reflectance",
	"CastShadow",
	"CanCollide",
	"CanQuery",
	"CanTouch",
	"CollisionGroup",
	"CustomPhysicalProperties",
	"Massless",
	"PivotOffset",
}

const RampStagesLadderHelper = {
	STAGE_FOLDER = STAGE_FOLDER,
	DEFAULT_STAGE_NAME = DEFAULT_STAGE_NAME,
}

-- Functions --
-- ============================================================================
-- 1. STAGE LADDER RESOLUTION & CSG SURFACE SUBSTITUTION
-- ============================================================================

--[=[
	Clears any `ProceduralModel.Generator` reference so runtime attributes and morph tweens never re-trigger rebuilds.
	@param TargetModel Model -- Ramp or stage template model.
]=]
function RampStagesLadderHelper.stripGenerator(TargetModel: Model)
	if TargetModel:IsA("ProceduralModel") then
		TargetModel.Generator = nil
	end
end

--[=[
	Computes the slash-delimited relative hierarchy path of an instance beneath a ramp root.
	@param TargetInstance Instance -- Descendant part or folder.
	@param RootInstance Instance -- Ancestor ramp or clone root.
	@return string -- Relative slash-joined ancestry path.
]=]
function RampStagesLadderHelper.pathBelow(TargetInstance: Instance, RootInstance: Instance): string
	const PathSegments = {} :: { string }
	local CurrentNode: Instance? = TargetInstance
	while CurrentNode and CurrentNode ~= RootInstance do
		table.insert(PathSegments, 1, CurrentNode.Name)
		CurrentNode = CurrentNode.Parent
	end
	return table.concat(PathSegments, "/")
end

--[=[
	Returns the height-sorted ladder of authored ramp stage templates from `ServerStorage.MegaRampStages`.
	@return { Model } -- Stages ordered ascending by extents Y height.
]=]
function RampStagesLadderHelper.ladder(): { Model }
	const StagesFolder = ServerStorage:FindFirstChild(STAGE_FOLDER)
	if not StagesFolder then
		return {}
	end

	const StageModels = {} :: { Model }
	const HeightsByModel = {} :: { [Model]: number }
	for _, Child: Instance in ipairs(StagesFolder:GetChildren()) do
		if Child:IsA("Model") then
			RampStagesLadderHelper.stripGenerator(Child)
			table.insert(StageModels, Child)
			HeightsByModel[Child] = Child:GetExtentsSize().Y
		end
	end

	table.sort(StageModels, function(Left: Model, Right: Model): boolean
		const LeftHeight = HeightsByModel[Left]
		const RightHeight = HeightsByModel[Right]
		if LeftHeight ~= RightHeight then
			return LeftHeight < RightHeight
		end
		return Left.Name < Right.Name
	end)

	for StageIndex = 2, #StageModels do
		if HeightsByModel[StageModels[StageIndex]] == HeightsByModel[StageModels[StageIndex - 1]] then
			warn(
				`[RampStages] {StageModels[StageIndex].Name} and {StageModels[StageIndex - 1].Name} are the same height, so which is next is arbitrary`
			)
		end
	end
	return StageModels
end

--[=[
	Resolves the 1-based ladder index of a recorded stage name (`0` when unbuilt or unknown).
	@param Stages { Model } -- Height-sorted stage ladder.
	@param RecordedName string? -- Currently recorded stage name.
	@return number -- Ladder rung index (`0..#Stages`).
]=]
function RampStagesLadderHelper.rungOf(Stages: { Model }, RecordedName: string?): number
	if not RecordedName then
		return 0
	end
	for StageIndex: number, StageModel: Model in ipairs(Stages) do
		if StageModel.Name == RecordedName then
			return StageIndex
		end
	end
	warn(`[RampStages] no stage named {RecordedName}, treating the ramp as unbuilt`)
	return 0
end

--[=[
	Finds the ladder index of `MegaRampDefault` (`0` when absent).
	@param Stages { Model } -- Height-sorted stage ladder.
	@return number -- Default rung index.
]=]
function RampStagesLadderHelper.defaultRung(Stages: { Model }): number
	for StageIndex: number, StageModel: Model in ipairs(Stages) do
		if StageModel.Name == DEFAULT_STAGE_NAME then
			return StageIndex
		end
	end
	return 0
end

--[=[
	Aligns an incoming stage clone so its `base` deck bottom rests on terrain at the live ramp's footprint.
	@param IncomingClone Model -- Newly cloned stage model.
	@param LiveRamp Model -- Destination station ramp model.
]=]
function RampStagesLadderHelper.alignToBaseOf(IncomingClone: Model, LiveRamp: Model)
	const ClonePivot = IncomingClone:GetPivot()
	const IncomingDeck = IncomingClone:FindFirstChild("base", true)
	const CurrentDeck = LiveRamp:FindFirstChild("base", true)
	if IncomingDeck and IncomingDeck:IsA("BasePart") then
		const IncomingBottom = IncomingDeck.CFrame * CFrame.new(0, -IncomingDeck.Size.Y * 0.5, 0)
		local TargetBottom = if CurrentDeck and CurrentDeck:IsA("BasePart")
			then CurrentDeck.CFrame * CFrame.new(0, -CurrentDeck.Size.Y * 0.5, 0)
			else CFrame.new(LiveRamp:GetPivot().Position) * IncomingBottom.Rotation

		const GroundParams = RaycastParams.new()
		const GroundSurfaces = { Workspace.Terrain } :: { Instance }
		const BaseplatesFolder = Workspace:FindFirstChild("Baseplates")
		const FixedGround = if BaseplatesFolder then BaseplatesFolder:FindFirstChild("Zone1FixedGround") else nil
		if FixedGround then
			table.insert(GroundSurfaces, FixedGround)
		end
		GroundParams.IncludeInstances = GroundSurfaces
		GroundParams.IgnoreWater = true

		const GroundHit = Workspace:Raycast(
			TargetBottom.Position + Vector3.yAxis * 1000,
			-Vector3.yAxis * 2000,
			GroundParams
		)
		if GroundHit then
			TargetBottom += Vector3.yAxis * (GroundHit.Position.Y - TargetBottom.Position.Y)
		end
		IncomingClone:PivotTo(TargetBottom * IncomingBottom:Inverse() * ClonePivot)
		return
	end

	const RampPivot = LiveRamp:GetPivot()
	const CloneSize = IncomingClone:GetExtentsSize()
	const RampSize = LiveRamp:GetExtentsSize()
	const BaseDifference = (RampPivot.Position.Y - RampSize.Y * 0.5) - (ClonePivot.Position.Y - CloneSize.Y * 0.5)
	const PositionOffset = Vector3.new(
		RampPivot.Position.X - ClonePivot.Position.X,
		BaseDifference,
		RampPivot.Position.Z - ClonePivot.Position.Z
	)
	IncomingClone:PivotTo(ClonePivot + PositionOffset)
end

const function CopySurfaceProperties(TargetPart: BasePart, SourcePart: BasePart)
	if TargetPart:IsA("PartOperation") then
		TargetPart:SubstituteGeometry(SourcePart)
		const SourceOperation = SourcePart :: PartOperation
		TargetPart.UsePartColor = SourceOperation.UsePartColor
	end
	const TargetRecord = TargetPart :: any
	const SourceRecord = SourcePart :: any
	for _, PropertyName: string in ipairs(SurfaceProperties) do
		TargetRecord[PropertyName] = SourceRecord[PropertyName]
	end
	TargetPart:ClearAllChildren()
	for _, Child: Instance in ipairs(SourcePart:GetChildren()) do
		Child.Parent = TargetPart
	end
end

--[=[
	Substitutes incoming CSG union geometry into the live ramp's `Generated.MegaRamp` surfaces in place when compatible.
	@param IncomingClone Model -- Aligned incoming stage clone.
	@param LiveRamp Model -- Live ramp model in Workspace.
	@return Instance? -- Retained `Generated` container on `LiveRamp`, or nil when full swap is required.
]=]
function RampStagesLadderHelper.retainSurface(IncomingClone: Model, LiveRamp: Model): Instance?
	const IncomingGenerated = IncomingClone:FindFirstChild("Generated")
	const CurrentGenerated = LiveRamp:FindFirstChild("Generated")
	const IncomingShape = if IncomingGenerated then IncomingGenerated:FindFirstChild("MegaRamp") else nil
	const RetainedShape = if CurrentGenerated then CurrentGenerated:FindFirstChild("MegaRamp") else nil
	if not IncomingShape or not IncomingShape:IsA("Model") then
		return nil
	end

	IncomingShape.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	const PreviousRevision = if RetainedShape then RetainedShape:GetAttribute("RampGeometryRevision") else nil
	const NextRevision = if type(PreviousRevision) == "number" then PreviousRevision + 1 else 1
	IncomingShape:SetAttribute("RampGeometryRevision", NextRevision)

	if not IncomingGenerated or not CurrentGenerated or not RetainedShape or not RetainedShape:IsA("Model") then
		for _, SourceChild: Instance in ipairs(IncomingShape:GetChildren()) do
			if
				SourceChild:IsA("UnionOperation")
				and SourceChild.RenderFidelity == Enum.RenderFidelity.Automatic
			then
				const SubstituteUnion = Instance.new("UnionOperation")
				SubstituteUnion.Name = SourceChild.Name
				CopySurfaceProperties(SubstituteUnion, SourceChild)
				for AttrName: string, AttrValue: any in pairs(SourceChild:GetAttributes()) do
					SubstituteUnion:SetAttribute(AttrName, AttrValue)
				end
				for _, TagName: string in ipairs(SourceChild:GetTags()) do
					SubstituteUnion:AddTag(TagName)
				end
				SubstituteUnion.Parent = IncomingShape
				if IncomingShape.PrimaryPart == SourceChild then
					IncomingShape.PrimaryPart = SubstituteUnion
				end
				SourceChild:Destroy()
			end
		end
		return nil
	end

	for _, RequiredName: string in ipairs({ "base", "slope", "lip" }) do
		const SourcePart = IncomingShape:FindFirstChild(RequiredName)
		const TargetPart = RetainedShape:FindFirstChild(RequiredName)
		if
			not SourcePart
			or not SourcePart:IsA("BasePart")
			or not TargetPart
			or SourcePart.ClassName ~= TargetPart.ClassName
		then
			return nil
		end
	end

	RetainedShape.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	for _, ExistingChild: Instance in ipairs(RetainedShape:GetChildren()) do
		if not IncomingShape:FindFirstChild(ExistingChild.Name) then
			ExistingChild:Destroy()
		end
	end
	for _, SourceChild: Instance in ipairs(IncomingShape:GetChildren()) do
		const TargetChild = RetainedShape:FindFirstChild(SourceChild.Name)
		if SourceChild:IsA("BasePart") and TargetChild and TargetChild:IsA("BasePart") then
			CopySurfaceProperties(TargetChild, SourceChild)
		else
			if TargetChild then
				TargetChild:Destroy()
			end
			SourceChild.Parent = RetainedShape
		end
	end
	RetainedShape:SetAttribute("RampGeometryRevision", NextRevision)
	IncomingGenerated:Destroy()
	return CurrentGenerated
end

return table.freeze(RampStagesLadderHelper)
