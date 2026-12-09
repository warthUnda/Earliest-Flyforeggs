--!strict
--!native
--!optimize 2

-- Services --
const CollectionService = game:GetService("CollectionService") :: CollectionService
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const DiamondSurfaceTemplate = SharedFolder:WaitForChild("DiamondPetSurface") :: SurfaceAppearance

-- Configs --
const GENERATED_NAME = "__PetTraitVisuals"
const RAINBOW_TAG = "PetTraitVisualsRainbow"
const ORIGINAL_MATERIAL = "__PetTraitVisualsMaterial"
const ORIGINAL_COLOR = "__PetTraitVisualsColor"
const ORIGINAL_REFLECTANCE = "__PetTraitVisualsReflectance"
const ORIGINAL_TRANSPARENCY = "__PetTraitVisualsTransparency"
const ORIGINAL_TEXTURE = "__PetTraitVisualsTexture"
const ORIGINAL_VERTEX_COLOR = "__PetTraitVisualsVertexColor"
const ORIGINAL_IMAGE_COLOR = "__PetTraitVisualsImageColor"
const SPARKLE_TEXTURE = "rbxasset://textures/particles/sparkles_main.dds"
const MAX_EMITTERS = 6

export type Finish = {
	material: Enum.Material,
	palette: { Color3 },
	reflectance: number,
	highlight: Color3,
}

-- Tables --
const Finishes: { [string]: Finish } = table.freeze({
	Silver = table.freeze({
		material = Enum.Material.Metal,
		palette = table.freeze({ Color3.fromRGB(205, 220, 235) }),
		reflectance = 0.25,
		highlight = Color3.fromRGB(220, 235, 255),
	}),
	Golden = table.freeze({
		material = Enum.Material.Metal,
		palette = table.freeze({ Color3.fromRGB(255, 185, 35) }),
		reflectance = 0.25,
		highlight = Color3.fromRGB(255, 205, 60),
	}),
	Diamond = table.freeze({
		material = Enum.Material.Metal,
		palette = table.freeze({
			Color3.fromRGB(175, 225, 255),
			Color3.fromRGB(195, 237, 255),
			Color3.fromRGB(215, 245, 255),
		}),
		reflectance = 0.25,
		highlight = Color3.fromRGB(155, 240, 255),
	}),
	Rainbow = table.freeze({
		material = Enum.Material.Neon,
		palette = table.freeze({
			Color3.fromRGB(255, 80, 80),
			Color3.fromRGB(255, 205, 65),
			Color3.fromRGB(80, 235, 120),
			Color3.fromRGB(70, 190, 255),
			Color3.fromRGB(170, 90, 255),
		}),
		reflectance = 0.1,
		highlight = Color3.fromRGB(255, 105, 220),
	}),
})

const ImageTints: { [string]: Color3 } = table.freeze({
	Silver = Color3.fromRGB(205, 220, 235),
	Golden = Color3.fromRGB(255, 190, 45),
	Diamond = Color3.fromRGB(125, 225, 255),
	Rainbow = Color3.new(1, 1, 1),
})

const DefaultParticleSize = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0.6),
	NumberSequenceKeypoint.new(1, 0),
})

const CrystalParticleSize = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0),
	NumberSequenceKeypoint.new(0.2, 0.5),
	NumberSequenceKeypoint.new(0.55, 0.16),
	NumberSequenceKeypoint.new(1, 0),
})

const CrystalParticleTransparency = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 1),
	NumberSequenceKeypoint.new(0.15, 0),
	NumberSequenceKeypoint.new(0.5, 0.1),
	NumberSequenceKeypoint.new(1, 1),
})

const PetTraitFinishHelper = {
	GENERATED_NAME = GENERATED_NAME,
	RAINBOW_TAG = RAINBOW_TAG,
	ORIGINAL_TRANSPARENCY = ORIGINAL_TRANSPARENCY,
	ORIGINAL_IMAGE_COLOR = ORIGINAL_IMAGE_COLOR,
	Finishes = Finishes,
	ImageTints = ImageTints,
}

-- Local Functions --
const function RestoreOriginalFinish(Part: BasePart)
	const MaterialName = Part:GetAttribute(ORIGINAL_MATERIAL)
	const SavedColor = Part:GetAttribute(ORIGINAL_COLOR)
	const SavedReflectance = Part:GetAttribute(ORIGINAL_REFLECTANCE)
	if typeof(MaterialName) == "string" and typeof(SavedColor) == "Color3" and typeof(SavedReflectance) == "number" then
		Part.Material = assert(Enum.Material:FromName(MaterialName), "Unknown original pet material")
		Part.Color = SavedColor
		Part.Reflectance = SavedReflectance
	end
	Part:SetAttribute(ORIGINAL_MATERIAL, nil)
	Part:SetAttribute(ORIGINAL_COLOR, nil)
	Part:SetAttribute(ORIGINAL_REFLECTANCE, nil)

	const SavedTransparency = Part:GetAttribute(ORIGINAL_TRANSPARENCY)
	if typeof(SavedTransparency) == "number" then
		Part.Transparency = SavedTransparency
	end
	Part:SetAttribute(ORIGINAL_TRANSPARENCY, nil)

	const SavedTexture = Part:GetAttribute(ORIGINAL_TEXTURE)
	if Part:IsA("MeshPart") and typeof(SavedTexture) == "string" then
		Part.TextureID = SavedTexture
	end
	Part:SetAttribute(ORIGINAL_TEXTURE, nil)
end

-- Functions --

-- ============================================================================
-- 1. PART COLLECTION, RESTORATION & MUTATION FINISHES
-- ============================================================================

--[=[
	Collects `root` (if a `BasePart`) and all descendant `BasePart`s.
	@param root Instance -- Pet model or part root.
	@return { BasePart } -- Flat array of base parts.
]=]
function PetTraitFinishHelper.allParts(root: Instance): { BasePart }
	const Parts = {} :: { BasePart }
	if root:IsA("BasePart") then
		table.insert(Parts, root)
	end
	for _, Descendant: Instance in ipairs(root:GetDescendants()) do
		if Descendant:IsA("BasePart") then
			table.insert(Parts, Descendant)
		end
	end
	return Parts
end

--[=[
	Filters a part list down to visible parts (`Transparency < 1`).
	@param parts { BasePart } -- Candidate parts.
	@return { BasePart } -- Visible parts.
]=]
function PetTraitFinishHelper.visibleParts(parts: { BasePart }): { BasePart }
	const Visible = {} :: { BasePart }
	for _, Part: BasePart in ipairs(parts) do
		if Part.Transparency < 1 then
			table.insert(Visible, Part)
		end
	end
	return Visible
end

--[=[
	Destroys generated mutation instances and restores backed-up material/texture attributes on `root`.
	@param root Instance -- Pet model or part root.
	@param parts { BasePart } -- Parts belonging to `root`.
]=]
function PetTraitFinishHelper.clear(root: Instance, parts: { BasePart })
	for _, Descendant: Instance in ipairs(root:GetDescendants()) do
		if Descendant.Name == GENERATED_NAME then
			Descendant:Destroy()
		elseif Descendant:IsA("SpecialMesh") then
			const SavedTexture = Descendant:GetAttribute(ORIGINAL_TEXTURE)
			const SavedVertexColor = Descendant:GetAttribute(ORIGINAL_VERTEX_COLOR)
			if typeof(SavedTexture) == "string" then
				Descendant.TextureId = SavedTexture
			end
			if typeof(SavedVertexColor) == "Vector3" then
				Descendant.VertexColor = SavedVertexColor
			end
			Descendant:SetAttribute(ORIGINAL_TEXTURE, nil)
			Descendant:SetAttribute(ORIGINAL_VERTEX_COLOR, nil)
		end
	end
	for _, Part: BasePart in ipairs(parts) do
		RestoreOriginalFinish(Part)
	end
end

--[=[
	Snapshots original appearance attributes and applies metallic/neon finish palette colors across `parts`.
	@param parts { BasePart } -- Visible pet parts.
	@param finish Finish -- Target mutation finish descriptor.
]=]
function PetTraitFinishHelper.applyFinish(parts: { BasePart }, finish: Finish)
	for Index: number, Part: BasePart in ipairs(parts) do
		Part:SetAttribute(ORIGINAL_MATERIAL, Part.Material.Name)
		Part:SetAttribute(ORIGINAL_COLOR, Part.Color)
		Part:SetAttribute(ORIGINAL_REFLECTANCE, Part.Reflectance)
		if Part:IsA("MeshPart") then
			Part:SetAttribute(ORIGINAL_TEXTURE, Part.TextureID)
			Part.TextureID = ""
		end
		for _, Child: Instance in ipairs(Part:GetChildren()) do
			if Child:IsA("SpecialMesh") then
				Child:SetAttribute(ORIGINAL_TEXTURE, Child.TextureId)
				Child:SetAttribute(ORIGINAL_VERTEX_COLOR, Child.VertexColor)
				Child.TextureId = ""
				Child.VertexColor = Vector3.one
			end
		end
		Part.Material = finish.material
		Part.Color = finish.palette[(Index - 1) % #finish.palette + 1]
		Part.Reflectance = finish.reflectance
	end
end

--[=[
	Attaches an occluded white-outlined `Highlight` shell onto `root`.
	@param root Instance -- Pet root instance.
	@param finish Finish -- Mutation finish descriptor.
]=]
function PetTraitFinishHelper.addShell(root: Instance, finish: Finish)
	const HighlightShell = Instance.new("Highlight")
	HighlightShell.Name = GENERATED_NAME
	HighlightShell.Adornee = root
	HighlightShell.DepthMode = Enum.HighlightDepthMode.Occluded
	HighlightShell.FillColor = finish.highlight
	HighlightShell.FillTransparency = 0.58
	HighlightShell.OutlineColor = Color3.new(1, 1, 1)
	HighlightShell.OutlineTransparency = 0.08
	HighlightShell.Parent = root
end

--[=[
	Distributes up to `MAX_EMITTERS` surface sparkle `ParticleEmitter`s across `parts`.
	@param parts { BasePart } -- Visible pet parts.
	@param color ColorSequence -- Particle color sequence.
	@param rate number -- Total combined emission rate.
	@param crystal boolean? -- Use locked short crystal surface glint settings when true.
]=]
function PetTraitFinishHelper.addParticles(parts: { BasePart }, color: ColorSequence, rate: number, crystal: boolean?)
	const EmitterCount = math.min(#parts, MAX_EMITTERS)
	for Index = 1, EmitterCount do
		const Particles = Instance.new("ParticleEmitter")
		Particles.Name = GENERATED_NAME
		Particles.Texture = SPARKLE_TEXTURE
		Particles.Color = color
		Particles.LightEmission = 0.9
		Particles.Lifetime = NumberRange.new(0.5, 0.9)
		Particles.Rate = rate / EmitterCount
		Particles.Shape = Enum.ParticleEmitterShape.Box
		Particles.ShapeInOut = Enum.ParticleEmitterShapeInOut.Outward
		Particles.ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface
		Particles.Size = DefaultParticleSize
		Particles.Speed = NumberRange.new(0.4, 1)
		Particles.SpreadAngle = Vector2.new(180, 180)
		if crystal then
			Particles.LockedToPart = true
			Particles.LightInfluence = 0
			Particles.Lifetime = NumberRange.new(0.35, 0.6)
			Particles.Speed = NumberRange.new(0, 0.1)
			Particles.Rotation = NumberRange.new(-180, 180)
			Particles.RotSpeed = NumberRange.new(-35, 35)
			Particles.Size = CrystalParticleSize
			Particles.Transparency = CrystalParticleTransparency
		end
		Particles.Parent = parts[Index]
	end
end

const DiamondSparkleColors = ColorSequence.new(Color3.fromRGB(245, 255, 255), Color3.fromRGB(165, 225, 255))
const RainbowSparkleColors = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 65, 65)),
	ColorSequenceKeypoint.new(0.2, Color3.fromRGB(255, 220, 65)),
	ColorSequenceKeypoint.new(0.4, Color3.fromRGB(75, 255, 110)),
	ColorSequenceKeypoint.new(0.6, Color3.fromRGB(65, 205, 255)),
	ColorSequenceKeypoint.new(0.8, Color3.fromRGB(145, 80, 255)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 75, 205)),
})

--[=[
	Applies (or clears for `"Ordinary"`) 3D metallic, diamond surface, neon shell, and particle visuals for `mutation`.
	@param root Instance -- Pet or egg model/part root.
	@param mutation string -- Mutation tier (`"Ordinary"`, `"Silver"`, `"Golden"`, `"Diamond"`, `"Rainbow"`).
]=]
function PetTraitFinishHelper.apply(root: Instance, mutation: string)
	CollectionService:RemoveTag(root, RAINBOW_TAG)
	const AllParts = PetTraitFinishHelper.allParts(root)
	PetTraitFinishHelper.clear(root, AllParts)

	const Finish = PetTraitFinishHelper.Finishes[mutation]
	const VisibleParts = PetTraitFinishHelper.visibleParts(AllParts)
	if not Finish or not VisibleParts[1] then
		return
	end

	PetTraitFinishHelper.applyFinish(VisibleParts, Finish)
	if mutation == "Rainbow" then
		PetTraitFinishHelper.addShell(root, Finish)
		CollectionService:AddTag(root, RAINBOW_TAG)
		PetTraitFinishHelper.addParticles(VisibleParts, RainbowSparkleColors, 12)
		return
	end

	if mutation == "Diamond" then
		for _, Part: BasePart in ipairs(VisibleParts) do
			Part:SetAttribute(ORIGINAL_TRANSPARENCY, Part.Transparency)
			Part.Transparency = 0
			if Part:IsA("MeshPart") then
				const ClonedSurface = DiamondSurfaceTemplate:Clone()
				ClonedSurface.Name = GENERATED_NAME
				ClonedSurface.Color = Part.Color
				ClonedSurface.Parent = Part
			end
		end
		PetTraitFinishHelper.addParticles(VisibleParts, DiamondSparkleColors, 8, true)
	end
end

return table.freeze(PetTraitFinishHelper)
