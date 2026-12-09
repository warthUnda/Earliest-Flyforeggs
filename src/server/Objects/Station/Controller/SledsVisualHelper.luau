--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const UtilitiesFolder = SharedFolder:WaitForChild("Utilities") :: Folder

-- Libraries --
const SledCatalog = require(UtilitiesFolder.Flight.Core.SledCatalog)

-- Tables --
const SledsVisualHelper = {}

-- Functions --
-- ============================================================================
-- 1. SLED VISUAL GEOMETRY, MOUNTS & CAMERA LIFT
-- ============================================================================

--[=[
	Computes the world-Y half-height extent of an oriented BasePart bounding box.
	@param TargetPart BasePart -- Oriented part to measure.
	@return number -- World-vertical half-extent in studs.
]=]
function SledsVisualHelper.halfHeight(TargetPart: BasePart): number
	const PartFrame = TargetPart.CFrame
	const PartSize = TargetPart.Size
	return (
		math.abs(PartFrame.RightVector.Y) * PartSize.X
		+ math.abs(PartFrame.UpVector.Y) * PartSize.Y
		+ math.abs(PartFrame.LookVector.Y) * PartSize.Z
	) * 0.5
end

--[=[
	Returns the validated `RideSleds` visual template model for a catalog sled ID, or nil.
	@param SledId string -- Catalog sled identifier.
	@return Model? -- Validated source model containing `CollisionMount`, `PilotMount`, and `PilotStyle`.
]=]
function SledsVisualHelper.preparedOf(SledId: string): Model?
	const RideSledsFolder = ReplicatedStorage:FindFirstChild("RideSleds")
	const SourceModel = if RideSledsFolder then RideSledsFolder:FindFirstChild(SledId) else nil
	if not SledCatalog.Entries[SledId] or not SourceModel or not SourceModel:IsA("Model") then
		return nil
	end
	for _, MountName: string in ipairs({ "CollisionMount", "PilotMount" }) do
		const MountAttachment = SourceModel:FindFirstChild(MountName, true)
		if
			not MountAttachment
			or not MountAttachment:IsA("Attachment")
			or not MountAttachment.Parent
			or not MountAttachment.Parent:IsA("BasePart")
		then
			return nil
		end
	end
	const PilotStyle = SourceModel:GetAttribute("PilotStyle")
	if PilotStyle ~= "Prone" and PilotStyle ~= "Seated" and PilotStyle ~= "Standing" then
		return nil
	end
	return SourceModel
end

--[=[
	Returns the mounted `SledVisual` child model attached to a physics sled part.
	@param SledPart BasePart -- Physics sled root part.
	@return Model? -- Mounted visual model or nil.
]=]
function SledsVisualHelper.visualOf(SledPart: BasePart): Model?
	const VisualModel = SledPart:FindFirstChild("SledVisual")
	return if VisualModel and VisualModel:IsA("Model") then VisualModel else nil
end

--[=[
	Computes the world-space rider CFrame from the sled's mounted `RiderFrame` offset attribute.
	@param SledPart BasePart -- Physics sled root part.
	@return CFrame? -- World-space pilot mount frame or nil.
]=]
function SledsVisualHelper.riderFrame(SledPart: BasePart): CFrame?
	const VisualModel = SledsVisualHelper.visualOf(SledPart)
	const RelativeFrame = if VisualModel then VisualModel:GetAttribute("RiderFrame") else nil
	return if typeof(RelativeFrame) == "CFrame" then SledPart.CFrame * RelativeFrame else nil
end

const function HighestVisiblePartTop(Container: Instance, WorldTransform: CFrame): number
	local HighestY = -math.huge
	for _, Descendant: Instance in ipairs(Container:GetDescendants()) do
		if Descendant:IsA("BasePart") and Descendant.Transparency < 1 then
			const TransformedFrame = WorldTransform * Descendant.CFrame
			const PartSize = Descendant.Size
			const HalfExtentY = (
				math.abs(TransformedFrame.RightVector.Y) * PartSize.X
				+ math.abs(TransformedFrame.UpVector.Y) * PartSize.Y
				+ math.abs(TransformedFrame.LookVector.Y) * PartSize.Z
			) * 0.5
			HighestY = math.max(HighestY, TransformedFrame.Position.Y + HalfExtentY)
		end
	end
	return HighestY
end

const function ComputeCameraLift(SledPart: BasePart, VisualModel: Model): number
	const TemplatesFolder = ReplicatedStorage:FindFirstChild("RideSleds")
	const ReferenceModel = if TemplatesFolder then TemplatesFolder:FindFirstChild("OldSled") else nil
	const ReferenceMount = if ReferenceModel then ReferenceModel:FindFirstChild("CollisionMount", true) else nil
	if not ReferenceModel or not ReferenceMount or not ReferenceMount:IsA("Attachment") then
		return 0
	end
	const VisualTop = HighestVisiblePartTop(VisualModel, CFrame.identity)
	const ReferenceTop = HighestVisiblePartTop(ReferenceModel, SledPart.CFrame * ReferenceMount.WorldCFrame:Inverse())
	if VisualTop > -math.huge and ReferenceTop > -math.huge then
		return math.max(0, VisualTop - ReferenceTop - 0.01)
	end
	return 0
end

--[=[
	Mounts a catalog sled visual hierarchy onto a physics sled root part and publishes camera/pose attributes.
	@param SledPart BasePart -- Physics sled root part.
	@param SledId string -- Catalog sled identifier to mount.
	@return Model? -- Newly mounted `SledVisual` model, or nil on invalid template.
]=]
function SledsVisualHelper.mount(SledPart: BasePart, SledId: string): Model?
	const SourceModel = SledsVisualHelper.preparedOf(SledId)
	if not SourceModel then
		warn(`[Sleds] RideSleds.{SledId} requires CollisionMount, PilotMount and PilotStyle`)
		return nil
	end

	const CollisionMount = SourceModel:FindFirstChild("CollisionMount", true) :: Attachment
	const PilotMount = SourceModel:FindFirstChild("PilotMount", true) :: Attachment
	const MountTransform = SledPart.CFrame * CollisionMount.WorldCFrame:Inverse()

	const VisualModel = Instance.new("Model")
	VisualModel.Name = "SledVisual"
	VisualModel:SetAttribute("SledId", SledId)
	VisualModel:SetAttribute("PilotStyle", SourceModel:GetAttribute("PilotStyle"))
	VisualModel:SetAttribute("PilotRecline", SourceModel:GetAttribute("PilotRecline"))
	VisualModel:SetAttribute("PilotArmAngle", SourceModel:GetAttribute("PilotArmAngle"))
	VisualModel:SetAttribute("PilotHeadAngle", SourceModel:GetAttribute("PilotHeadAngle"))
	VisualModel:SetAttribute("PilotKneeAngle", SourceModel:GetAttribute("PilotKneeAngle"))
	VisualModel:SetAttribute(
		"RiderFrame",
		CollisionMount.WorldCFrame:Inverse() * PilotMount.WorldCFrame * CFrame.Angles(-math.pi * 0.5, 0, 0)
	)

	for _, OriginalDescendant: Instance in ipairs(SourceModel:GetDescendants()) do
		if not OriginalDescendant:IsA("BasePart") then
			continue
		end
		const ClonedPart = OriginalDescendant:Clone()
		for _, InnerChild: Instance in ipairs(ClonedPart:GetDescendants()) do
			if
				InnerChild:IsA("LuaSourceContainer")
				or InnerChild:IsA("BasePart")
				or InnerChild:IsA("JointInstance")
				or InnerChild:IsA("Constraint")
				or InnerChild:IsA("BodyMover")
			then
				InnerChild:Destroy()
			end
		end

		ClonedPart.Anchored = false
		ClonedPart.Massless = true
		ClonedPart.CanCollide = false
		ClonedPart.CanTouch = false
		ClonedPart.CanQuery = false
		ClonedPart.EnableFluidForces = false
		ClonedPart.RootPriority = -127
		if ClonedPart:IsA("Seat") then
			ClonedPart.Disabled = true
		end
		if ClonedPart:IsA("VehicleSeat") then
			ClonedPart.Disabled = true
		end

		ClonedPart.CFrame = MountTransform * OriginalDescendant.CFrame
		ClonedPart.Parent = VisualModel

		const VisualWeld = Instance.new("WeldConstraint")
		VisualWeld.Name = "SledVisualWeld"
		VisualWeld.Part0 = SledPart
		VisualWeld.Part1 = ClonedPart
		VisualWeld.Parent = ClonedPart
	end

	const PreviousVisual = SledsVisualHelper.visualOf(SledPart)
	if PreviousVisual then
		PreviousVisual:Destroy()
	end

	SledPart:SetAttribute("SlideCameraLift", ComputeCameraLift(SledPart, VisualModel))
	VisualModel.Parent = SledPart
	SledPart:SetAttribute("SledId", SledId)
	return VisualModel
end

return table.freeze(SledsVisualHelper)
