--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared")
const InvalidSurfaceTemplate = SharedFolder:WaitForChild("PlacementInvalidSurface") :: SurfaceAppearance

-- Configs --
const INVALID_COLOR = Color3.fromRGB(255, 45, 45)
const INVALID_VERTEX_COLOR = Vector3.new(1, 45 / 255, 45 / 255)
const INVALID_MESH_TEXTURE = "rbxassetid://135623534187207"

export type OccupiedFootprint = {
	Center: Vector2?,
	Extent: Vector2?,
}

export type SurfaceRecord = {
	Part: MeshPart,
	Texture: string,
	Original: { SurfaceAppearance },
	Invalid: SurfaceAppearance,
}

export type PlacementPreview = {
	Source: Model,
	Model: Model,
	Bounds: CFrame,
	Size: Vector3,
	Frame: CFrame?,
	Placed: Instance?,
	Occupied: { [Instance]: OccupiedFootprint }?,
	Valid: boolean?,
	Point: Vector3?,
	Visible: boolean,
	Colors: { [BasePart]: Color3 },
	PartColors: { [PartOperation]: boolean },
	Transparencies: { [BasePart]: number },
	SurfaceStorage: Folder,
	Surfaces: { SurfaceRecord },
	Decals: { [Decal | Texture]: number },
	SpecialMeshes: { [SpecialMesh]: { Texture: string, Color: Vector3 } },
}

-- Tables --
const EggPlacementModelHelper = {}

-- Functions --
-- ============================================================================
-- 1. HOLOGRAM MODEL CONSTRUCTION & VALIDITY TINTING
-- ============================================================================

--[=[
	Updates the ghost preview's material/color tinting between valid natural appearance and red invalid state.

	@param CurrentPreview Active `PlacementPreview` state.
	@param IsValid Whether the hovered spot is overlap-free.
]=]
function EggPlacementModelHelper.SetPreviewValid(CurrentPreview: PlacementPreview, IsValid: boolean)
	if CurrentPreview.Valid == IsValid then
		return
	end
	CurrentPreview.Valid = IsValid
	CurrentPreview.Model:SetAttribute("PlacementValid", IsValid)

	for Part, OriginalColor in CurrentPreview.Colors do
		if Part:IsA("PartOperation") then
			Part.UsePartColor = if IsValid then CurrentPreview.PartColors[Part] else true
		end
		Part.Color = if IsValid then OriginalColor else INVALID_COLOR
		const BaseTransparency = CurrentPreview.Transparencies[Part]
		Part.Transparency = if IsValid or BaseTransparency >= 1
			then BaseTransparency
			else math.min(BaseTransparency, 0.35)
	end

	for _, SurfaceEntry: SurfaceRecord in ipairs(CurrentPreview.Surfaces) do
		SurfaceEntry.Part.TextureID = if IsValid then SurfaceEntry.Texture else ""
		const OriginalParent: Instance = if IsValid then SurfaceEntry.Part else CurrentPreview.SurfaceStorage
		for _, OriginalAppearance: SurfaceAppearance in ipairs(SurfaceEntry.Original) do
			OriginalAppearance.Parent = OriginalParent
		end
		SurfaceEntry.Invalid.Parent = if IsValid then CurrentPreview.SurfaceStorage else SurfaceEntry.Part
	end

	for SurfaceDecal, BaseTransparency in CurrentPreview.Decals do
		const TypedDecal: Decal = SurfaceDecal :: any
		TypedDecal.Transparency = if IsValid then BaseTransparency else 1
	end

	for Mesh, OriginalMesh in CurrentPreview.SpecialMeshes do
		Mesh.TextureId = if IsValid then OriginalMesh.Texture else INVALID_MESH_TEXTURE
		Mesh.VertexColor = if IsValid then OriginalMesh.Color else INVALID_VERTEX_COLOR
	end
end

--[=[
	Toggles local transparency visibility across all base parts of a placement preview clone.

	@param CurrentPreview Active `PlacementPreview` state.
	@param IsVisible True when hovering a valid `GrowPatch` ray hit.
]=]
function EggPlacementModelHelper.SetPreviewVisible(CurrentPreview: PlacementPreview, IsVisible: boolean)
	if CurrentPreview.Visible == IsVisible then
		return
	end
	CurrentPreview.Visible = IsVisible
	const Modifier = if IsVisible then 0 else 1
	for Part in CurrentPreview.Colors do
		Part.LocalTransparencyModifier = Modifier
	end
end

--[=[
	Builds a translucent ghost preview clone from the player's currently held `CarriedEgg` model.

	@param SourceModel The character's `CarriedEgg` `Model`.
	@return Prepared `PlacementPreview` parented to `Workspace`.
]=]
function EggPlacementModelHelper.BuildPreview(SourceModel: Model): PlacementPreview
	const PreviewModel = SourceModel:Clone()
	PreviewModel.Name = "EggPlacementPreview"

	const Colors = {} :: { [BasePart]: Color3 }
	const PartColors = {} :: { [PartOperation]: boolean }
	const Transparencies = {} :: { [BasePart]: number }
	const Decals = {} :: { [Decal | Texture]: number }
	const SpecialMeshes = {} :: { [SpecialMesh]: { Texture: string, Color: Vector3 } }
	const Surfaces = {} :: { SurfaceRecord }

	const SurfaceStorage = Instance.new("Folder")
	SurfaceStorage.Name = "InactivePreviewSurfaces"
	SurfaceStorage.Parent = PreviewModel

	for _, Descendant: Instance in ipairs(PreviewModel:GetDescendants()) do
		if
			Descendant:IsA("LuaSourceContainer")
			or Descendant:IsA("JointInstance")
			or Descendant:IsA("Constraint")
			or Descendant:IsA("WeldConstraint")
			or Descendant:IsA("Sound")
			or Descendant.Name == "EggRarityLabel"
		then
			Descendant:Destroy()
		elseif Descendant:IsA("BasePart") then
			Descendant.Anchored = true
			Descendant.CanCollide = false
			Descendant.CanTouch = false
			Descendant.CanQuery = false
			Descendant.CastShadow = false
			Colors[Descendant] = Descendant.Color
			if Descendant:IsA("PartOperation") then
				PartColors[Descendant] = Descendant.UsePartColor
			end
			Descendant.LocalTransparencyModifier = 1
			Descendant.Transparency = 1 - (1 - Descendant.Transparency) * 0.45
			Transparencies[Descendant] = Descendant.Transparency
			if Descendant:IsA("MeshPart") and Descendant.Transparency < 1 then
				const OriginalAppearances = {} :: { SurfaceAppearance }
				for _, Child: Instance in ipairs(Descendant:GetChildren()) do
					if Child:IsA("SurfaceAppearance") then
						table.insert(OriginalAppearances, Child)
					end
				end
				const InvalidClone = InvalidSurfaceTemplate:Clone()
				InvalidClone.Parent = SurfaceStorage
				table.insert(Surfaces, {
					Part = Descendant,
					Texture = Descendant.TextureID,
					Original = OriginalAppearances,
					Invalid = InvalidClone,
				})
			end
		elseif Descendant:IsA("SpecialMesh") then
			SpecialMeshes[Descendant] = { Texture = Descendant.TextureId, Color = Descendant.VertexColor }
		elseif Descendant:IsA("Decal") or Descendant:IsA("Texture") then
			Descendant.Transparency = 1 - (1 - Descendant.Transparency) * 0.45
			Decals[Descendant] = Descendant.Transparency
		elseif
			Descendant:IsA("BillboardGui")
			or Descendant:IsA("SurfaceGui")
			or Descendant:IsA("ParticleEmitter")
			or Descendant:IsA("Beam")
			or Descendant:IsA("Trail")
			or Descendant:IsA("Highlight")
			or Descendant:IsA("Light")
		then
			Descendant.Enabled = false
		end
	end

	const WorldBounds, BoxSize = PreviewModel:GetBoundingBox()
	const BuiltPreview: PlacementPreview = {
		Source = SourceModel,
		Model = PreviewModel,
		Visible = false,
		Bounds = PreviewModel:GetPivot():ToObjectSpace(WorldBounds),
		Size = BoxSize,
		Colors = Colors,
		PartColors = PartColors,
		Transparencies = Transparencies,
		SurfaceStorage = SurfaceStorage,
		Surfaces = Surfaces,
		Decals = Decals,
		SpecialMeshes = SpecialMeshes,
	}
	PreviewModel.Parent = Workspace
	return BuiltPreview
end

return EggPlacementModelHelper
