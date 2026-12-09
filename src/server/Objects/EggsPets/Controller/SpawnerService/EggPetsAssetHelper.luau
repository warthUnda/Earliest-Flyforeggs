--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const ServerStorage = game:GetService("ServerStorage") :: ServerStorage

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const EggsPetsFolder = SharedFolder:WaitForChild("Utilities"):WaitForChild("EggsPets") :: Folder

-- Libraries --
const EggPetPools = require(EggsPetsFolder:WaitForChild("info"):WaitForChild("EggPetPools"))
const PlacementRules = require(EggsPetsFolder:WaitForChild("InputEntry"):WaitForChild("PlacementValidator"))
const PetTraitFinishHelper = require(EggsPetsFolder:WaitForChild("Changer"):WaitForChild("PetTraitFinishHelper"))

-- Configs --
export type EggDeadline = {
	at: number,
	thread: thread,
}

export type Projection = {
	eggs: Folder,
	pets: Folder,
	inventory: Folder,
	patch: BasePart,
	deadlines: { [string]: EggDeadline },
	connections: { RBXScriptConnection },
}

type OccupiedFootprint = {
	center: Vector2,
	extent: Vector2,
}

-- Tables --
const EggPetsAssetHelper = {}

-- Functions --

-- ============================================================================
-- 1. RIG & KEYFRAME VALIDATION
-- ============================================================================

--[=[
	Validates that a KeyframeSequence contains linear-eased bone motion matching the
	authored Bone hierarchy of a rigged pet model.

	@param TargetModel Model -- Rigged pet model containing Bone descendants.
	@param Sequence KeyframeSequence -- Authored animation clip to validate.
]=]
function EggPetsAssetHelper.ValidateClip(TargetModel: Model, Sequence: KeyframeSequence)
	const Bones = {} :: { [string]: Bone }
	for _, Descendant: Instance in TargetModel:GetDescendants() do
		if Descendant:IsA("Bone") then
			assert(not Bones[Descendant.Name], `Duplicate bone {TargetModel.Name}.{Descendant.Name}`)
			Bones[Descendant.Name] = Descendant
		end
	end

	const Frames = Sequence:GetKeyframes()
	assert(#Frames >= 2, `No authored motion in {Sequence:GetFullName()}`)

	local Duration = 0 :: number
	local BoundPoses = 0 :: number
	for _, Frame: Instance in Frames do
		assert(Frame:IsA("Keyframe"), "Animation sequence returned a non-keyframe")
		Duration = math.max(Duration, Frame.Time)
		for _, PoseDescendant: Instance in Frame:GetDescendants() do
			if not PoseDescendant:IsA("Pose") then
				continue
			end
			assert(
				PoseDescendant.EasingStyle == Enum.PoseEasingStyle.Linear,
				`Unsupported source easing {Sequence:GetFullName()}`
			)
			const MatchingBone = Bones[PoseDescendant.Name]
			if MatchingBone then
				const ParentPose = PoseDescendant.Parent
				if ParentPose and ParentPose:IsA("Pose") and Bones[ParentPose.Name] then
					assert(
						MatchingBone.Parent == Bones[ParentPose.Name],
						`Pose hierarchy differs for {TargetModel.Name}.{PoseDescendant.Name}`
					)
				end
				BoundPoses += 1
			else
				assert(
					PoseDescendant.Parent == Frame and #PoseDescendant:GetSubPoses() > 0,
					`Missing source bone {TargetModel.Name}.{PoseDescendant.Name}`
				)
			end
		end
	end
	assert(Duration > 0 and BoundPoses > 0, `Empty authored animation {Sequence:GetFullName()}`)
end

--[=[
	Validates all pet models and keyframe clips in ServerStorage.RBX_ANIMSAVES and
	publishes ReplicatedStorage.PetAnimationSources.

	@param Templates { [string]: Model } -- Destination map populated with validated pet templates.
	@return Folder -- Published PetAnimationSources folder in ReplicatedStorage.
]=]
function EggPetsAssetHelper.PrepareAssets(Templates: { [string]: Model }): Folder
	const PetsRoot = assert(ReplicatedStorage:FindFirstChild("Pets"), "ReplicatedStorage.Pets is missing")
	const AnimSaves = assert(ServerStorage:FindFirstChild("RBX_ANIMSAVES"), "Authored pet animation saves are missing")
	const Published = Instance.new("Folder")
	Published.Name = "PetAnimationSources"

	for PetName: string, Definition in EggPetPools.pets do
		const RarityFolder = assert(PetsRoot:FindFirstChild(Definition.rarity), `Missing pet rarity {Definition.rarity}`)
		const PetModel = RarityFolder:FindFirstChild(Definition.model)
		assert(PetModel and PetModel:IsA("Model"), `Missing real pet {PetName}/{Definition.model}`)
		const AnimRef = PetModel:FindFirstChild("AnimSaves")
		assert(
			AnimRef and AnimRef:IsA("ObjectValue") and AnimRef.Value and AnimRef.Value:IsDescendantOf(AnimSaves),
			`Missing AnimSaves source for {PetName}`
		)

		const SourceContainer = if Definition.source then AnimSaves:FindFirstChild(Definition.source) else AnimRef.Value
		const ClipSequence = if SourceContainer then SourceContainer:FindFirstChild(Definition.clip or "Scene") else nil
		assert(ClipSequence and ClipSequence:IsA("KeyframeSequence"), `Missing authored clip for {PetName}`)
		EggPetsAssetHelper.ValidateClip(PetModel, ClipSequence)

		const CloneClip = ClipSequence:Clone()
		CloneClip.Name = PetName
		CloneClip:SetAttribute("SourcePath", ClipSequence:GetFullName())
		CloneClip:SetAttribute("Walking", Definition.walk)
		CloneClip:SetAttribute("SourceDescendantCount", #ClipSequence:GetDescendants())
		CloneClip:SetAttribute("FrameCount", #ClipSequence:GetKeyframes())
		CloneClip:SetAttribute("RigDescendantCount", #PetModel:GetDescendants())
		CloneClip.Parent = Published

		if Definition.flightClip then
			const FlightSource = if Definition.flightSource
				then AnimSaves:FindFirstChild(Definition.flightSource)
				else AnimRef.Value
			const FlightSeq = if FlightSource then FlightSource:FindFirstChild(Definition.flightClip) else nil
			assert(FlightSeq and FlightSeq:IsA("KeyframeSequence"), `Missing authored flight clip for {PetName}`)
			EggPetsAssetHelper.ValidateClip(PetModel, FlightSeq)

			const FlightClone = FlightSeq:Clone()
			FlightClone.Name = `{PetName}_Flight`
			FlightClone:SetAttribute("SourcePath", FlightSeq:GetFullName())
			FlightClone:SetAttribute("Walking", false)
			FlightClone:SetAttribute("SourceDescendantCount", #FlightSeq:GetDescendants())
			FlightClone:SetAttribute("FrameCount", #FlightSeq:GetKeyframes())
			FlightClone:SetAttribute("RigDescendantCount", #PetModel:GetDescendants())
			FlightClone.Parent = Published
		end
		Templates[PetName] = PetModel
	end

	Published.Parent = ReplicatedStorage
	return Published
end

-- ============================================================================
-- 2. EGG TEMPLATES, MODELS & PATCH FOOTPRINT PLACEMENT
-- ============================================================================

--[=[
	Looks up the authored egg template asset for a rarity, zone, and optional premium flag.

	@param Rarity EggPetPools.EggRarity -- Base egg rarity.
	@param Zone number -- Course zone index (1..4).
	@param IsPremium boolean? -- Optional premium template flag.
	@return Instance? -- Authored egg Model or BasePart template.
]=]
function EggPetsAssetHelper.EggTemplate(Rarity: EggPetPools.EggRarity, Zone: number, IsPremium: boolean?): Instance?
	if IsPremium then
		const Special = ReplicatedStorage:FindFirstChild("PremiumEggTemplate")
		if Special then
			return Special
		end
	end
	const EggRoot = ReplicatedStorage:FindFirstChild("Eggs")
	const RarityFolder = if EggRoot then EggRoot:FindFirstChild(Rarity .. " Eggs") else nil
	return if RarityFolder then RarityFolder:FindFirstChild(tostring(Zone)) else nil
end

--[=[
	Constructs an atomic, trait-styled visual Model for a saved or newly rolled egg record.

	@param EggRecord EggPetPools.Egg -- Saved or candidate egg state.
	@return Model -- Configured egg visual model.
]=]
function EggPetsAssetHelper.BuildEggModel(EggRecord: EggPetPools.Egg): Model
	const Source = EggPetsAssetHelper.EggTemplate(EggRecord.rarity, EggRecord.zone, EggRecord.premium)
	assert(
		Source and (Source:IsA("Model") or Source:IsA("BasePart")),
		`Missing real egg {EggRecord.rarity}/{EggRecord.zone}`
	)

	const EggModel = Instance.new("Model")
	EggModel.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	const Visual: Instance = Source:Clone()
	Visual.Name = "Visual"
	Visual.Parent = EggModel

	if not EggRecord.premium then
		PetTraitFinishHelper.apply(EggModel, EggRecord.mutation)
	end
	for _, Descendant: Instance in EggModel:GetDescendants() do
		if Descendant:IsA("LuaSourceContainer") then
			Descendant:Destroy()
		elseif Descendant:IsA("BasePart") then
			Descendant.Anchored = true
			Descendant.CanCollide = false
			Descendant.CanTouch = false
			Descendant.CanQuery = false
		end
	end

	const VisualPart = assert(EggModel:FindFirstChildWhichIsA("BasePart", true), "Egg has no real visual part")
	VisualPart.PivotOffset = VisualPart.CFrame:ToObjectSpace(EggModel:GetPivot())
	EggModel.PrimaryPart = VisualPart
	EggModel:ScaleTo(EggRecord.fullScale)
	return EggModel
end

--[=[
	Computes a clamped patch-local center and bounding frame for an egg model, optionally
	searching a 1-stud grid for the nearest unoccupied slot.

	@param EggModel Model -- Scaled egg model positioned on the patch.
	@param TargetProjection Projection -- Player station egg/pet projection.
	@param GroundInset number? -- Optional ground inset offset.
	@param FindFree boolean? -- True to search for a non-overlapping spot on the patch.
	@return Vector3? -- Patch-local grounded center position.
	@return CFrame? -- Patch-local bounding box CFrame.
]=]
function EggPetsAssetHelper.PlacementCenter(
	EggModel: Model,
	TargetProjection: Projection,
	GroundInset: number?,
	FindFree: boolean?
): (Vector3?, CFrame?)
	const Bounds: CFrame, Size: Vector3 = EggModel:GetBoundingBox()
	const LocalBounds = TargetProjection.patch.CFrame:ToObjectSpace(Bounds)
	const Half = TargetProjection.patch.Size / 2
	const Height = math.abs(LocalBounds.RightVector.Y) * Size.X / 2
		+ math.abs(LocalBounds.UpVector.Y) * Size.Y / 2
		+ math.abs(LocalBounds.LookVector.Y) * Size.Z / 2

	local Grounded = Vector3.new(
		math.clamp(LocalBounds.X, -Half.X, Half.X),
		Half.Y + 0.1 + Height - (GroundInset or 0),
		math.clamp(LocalBounds.Z, -Half.Z, Half.Z)
	)

	if FindFree then
		const _: Vector2, Extent: Vector2 = PlacementRules.footprint(LocalBounds, Size)
		const Occupied = {} :: { OccupiedFootprint }
		for _, Existing: Instance in TargetProjection.eggs:GetChildren() do
			const Center = Existing:GetAttribute("PlacementCenter")
			const OtherExtent = Existing:GetAttribute("PlacementExtent")
			if typeof(Center) == "Vector2" and typeof(OtherExtent) == "Vector2" then
				table.insert(Occupied, { center = Center, extent = OtherExtent })
			end
		end

		const function IsFree(CoordX: number, CoordZ: number): boolean
			const Point = Vector2.new(CoordX, CoordZ)
			for _, Other: OccupiedFootprint in Occupied do
				if PlacementRules.overlaps(Point, Extent, Other.center, Other.extent) then
					return false
				end
			end
			return true
		end

		if not IsFree(Grounded.X, Grounded.Z) then
			local Nearest = nil :: Vector3?
			local BestDistance = math.huge
			for CoordX = -Half.X, Half.X, 1 do
				for CoordZ = -Half.Z, Half.Z, 1 do
					const Candidate = Vector3.new(CoordX, Grounded.Y, CoordZ)
					const Delta = (Candidate - Grounded).Magnitude
					if Delta < BestDistance and IsFree(CoordX, CoordZ) then
						Nearest = Candidate
						BestDistance = Delta
					end
				end
			end
			if not Nearest then
				return nil, nil
			end
			Grounded = Nearest
		end
	end

	return Grounded, LocalBounds
end

return EggPetsAssetHelper
