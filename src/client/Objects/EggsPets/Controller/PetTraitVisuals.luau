--!strict
--!native
--!optimize 2

-- Services --
const CollectionService = game:GetService("CollectionService") :: CollectionService
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const EggsPetsChanger = SharedFolder:WaitForChild("Utilities"):WaitForChild("EggsPets"):WaitForChild("Changer") :: Folder

-- Libraries --
const PetTraitFinishHelper = require(EggsPetsChanger:WaitForChild("PetTraitFinishHelper"))

-- Configs --
const GENERATED_NAME = PetTraitFinishHelper.GENERATED_NAME
const RAINBOW_TAG = PetTraitFinishHelper.RAINBOW_TAG
const ORIGINAL_TRANSPARENCY = PetTraitFinishHelper.ORIGINAL_TRANSPARENCY
const ORIGINAL_IMAGE_COLOR = PetTraitFinishHelper.ORIGINAL_IMAGE_COLOR
const GLEAM_TEXTURE = "rbxassetid://1084975295"
const DEFAULT_RAINBOW_RANGE = 300
const RAINBOW_HUE_RATE = 0.18

type RainbowTargets = {
	parts: { BasePart },
	highlights: { Highlight },
}

-- Tables --
const DiamondSparkleColors = ColorSequence.new(Color3.fromRGB(245, 255, 255), Color3.fromRGB(165, 225, 255))
const DiamondGleamColors = ColorSequence.new(Color3.fromRGB(105, 205, 255), Color3.fromRGB(185, 240, 255))
const RainbowSparkleColors = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 65, 65)),
	ColorSequenceKeypoint.new(0.2, Color3.fromRGB(255, 220, 65)),
	ColorSequenceKeypoint.new(0.4, Color3.fromRGB(75, 255, 110)),
	ColorSequenceKeypoint.new(0.6, Color3.fromRGB(65, 205, 255)),
	ColorSequenceKeypoint.new(0.8, Color3.fromRGB(145, 80, 255)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 75, 205)),
})
const RainbowImageGradientColors = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 65, 65)),
	ColorSequenceKeypoint.new(0.25, Color3.fromRGB(255, 220, 65)),
	ColorSequenceKeypoint.new(0.5, Color3.fromRGB(75, 255, 110)),
	ColorSequenceKeypoint.new(0.75, Color3.fromRGB(65, 160, 255)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(220, 75, 255)),
})
const GleamTransparency = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 1),
	NumberSequenceKeypoint.new(0.2, 0.5),
	NumberSequenceKeypoint.new(0.6, 0.72),
	NumberSequenceKeypoint.new(1, 1),
})

const RainbowTargetCache = {} :: { [Instance]: RainbowTargets }
const RainbowRoots = {} :: { [Instance]: boolean }
const PetTraitVisuals = {}

-- Local Functions --
const function IsRootRenderable(Root: Instance): boolean
	if Root:GetAttribute("CosmeticSuspended") == true or Root:GetAttribute("PetVisualHidden") == true then
		return false
	end
	if Root:IsDescendantOf(Workspace) then
		const Camera = Workspace.CurrentCamera
		if not Camera then
			return false
		end
		const RootPos = if Root:IsA("Model")
			then Root:GetPivot().Position
			elseif Root:IsA("BasePart") then Root.Position
			else nil
		const RawRange = Root:GetAttribute("MutationVisualRange")
		const MaxRange = if type(RawRange) == "number" then RawRange else DEFAULT_RAINBOW_RANGE
		return not (RootPos and (RootPos - Camera.CFrame.Position).Magnitude > MaxRange)
	end

	local Ancestor: Instance? = Root.Parent
	while Ancestor do
		if (Ancestor:IsA("GuiObject") and not Ancestor.Visible) or (Ancestor:IsA("ScreenGui") and not Ancestor.Enabled) then
			return false
		end
		Ancestor = Ancestor.Parent
	end
	return true
end

const function GetOrBuildRainbowTargets(Root: Instance): RainbowTargets
	local Targets = RainbowTargetCache[Root]
	if Targets then
		return Targets
	end

	const Highlights = {} :: { Highlight }
	for _, Descendant: Instance in ipairs(Root:GetDescendants()) do
		if Descendant:IsA("Highlight") and Descendant.Name == GENERATED_NAME then
			table.insert(Highlights, Descendant)
		end
	end
	const Built: RainbowTargets = {
		parts = PetTraitFinishHelper.allParts(Root),
		highlights = Highlights,
	}
	RainbowTargetCache[Root] = Built
	return Built
end

const function UpdateRainbowRoot(Root: Instance, BaseHue: number)
	if not IsRootRenderable(Root) then
		return
	end

	const Targets = GetOrBuildRainbowTargets(Root)
	local HasVisiblePart = false
	for _, Part: BasePart in ipairs(Targets.parts) do
		if Part.Parent and Part.Transparency < 1 and Part.LocalTransparencyModifier < 1 then
			HasVisiblePart = true
			break
		end
	end
	if not HasVisiblePart then
		return
	end

	local PartIndex = 0
	for _, Part: BasePart in ipairs(Targets.parts) do
		if Part.Parent and Part.Transparency < 1 then
			PartIndex += 1
			Part.Color = Color3.fromHSV((BaseHue + PartIndex * 0.11) % 1, 0.82, 1)
		end
	end
	for _, Shell: Highlight in ipairs(Targets.highlights) do
		if Shell.Parent then
			Shell.FillColor = Color3.fromHSV(BaseHue, 0.78, 1)
			Shell.OutlineColor = Color3.fromHSV((BaseHue + 0.33) % 1, 0.9, 1)
		end
	end
end

-- Functions --

-- ============================================================================
-- 1. 3D MODEL & 2D ICON MUTATION VISUALS
-- ============================================================================

--[=[
	Applies (or clears for `"Ordinary"`) 3D metallic, diamond surface, neon shell, and particle visuals for `mutation`.
	@param root Instance -- Pet model or part root.
	@param mutation string -- Mutation tier (`"Ordinary"`, `"Silver"`, `"Golden"`, `"Diamond"`, `"Rainbow"`).
]=]
function PetTraitVisuals.apply(root: Instance, mutation: string)
	PetTraitFinishHelper.apply(root, mutation)
end

--[=[
	Ensures and returns a centered `"DiamondGleamRays"` `ParticleEmitter` attached to `model`.
	@param model Model -- Target pet model.
	@return ParticleEmitter -- Diamond gleam ray emitter.
]=]
function PetTraitVisuals.diamondGleam(model: Model): ParticleEmitter
	const Existing = model:FindFirstChild("DiamondGleamRays", true)
	if Existing and Existing:IsA("ParticleEmitter") then
		return Existing
	end

	const HostPart = assert(model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart", true), "Pet has no body")
	const BoundsFrame: CFrame, BoundsSize: Vector3 = model:GetBoundingBox()
	const Anchor = Instance.new("Attachment")
	Anchor.Name = GENERATED_NAME
	Anchor.Position = HostPart.CFrame:PointToObjectSpace(BoundsFrame.Position)

	const Rays = Instance.new("ParticleEmitter")
	Rays.Name = "DiamondGleamRays"
	Rays.Texture = GLEAM_TEXTURE
	Rays.Color = DiamondGleamColors
	Rays.Enabled = false
	Rays.Rate = 2.5
	Rays.LightEmission = 1
	Rays.LightInfluence = 0
	Rays.LockedToPart = true
	Rays.ZOffset = -1
	Rays.Lifetime = NumberRange.new(1.1, 1.6)
	Rays.Speed = NumberRange.new(0)
	Rays.Rotation = NumberRange.new(0, 360)
	Rays.RotSpeed = NumberRange.new(-24, 24)
	const Diameter = math.clamp(BoundsSize.Y * 1.9, 6, 20)
	Rays.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.2, Diameter * 0.75),
		NumberSequenceKeypoint.new(0.6, Diameter),
		NumberSequenceKeypoint.new(1, 0),
	})
	Rays.Transparency = GleamTransparency
	Rays.Parent = Anchor
	Anchor.Parent = HostPart
	return Rays
end

--[=[
	Applies (or restores) 2D inventory icon tinting and rainbow `UIGradient` styling on an `ImageLabel`.
	@param image ImageLabel -- Target pet icon label.
	@param mutation string -- Mutation tier name.
]=]
function PetTraitVisuals.applyImage(image: ImageLabel, mutation: string)
	const SavedColor = image:GetAttribute(ORIGINAL_IMAGE_COLOR)
	if typeof(SavedColor) == "Color3" then
		image.ImageColor3 = SavedColor
	end
	image:SetAttribute(ORIGINAL_IMAGE_COLOR, nil)

	const PreviousGenerated = image:FindFirstChild(GENERATED_NAME)
	if PreviousGenerated then
		PreviousGenerated:Destroy()
	end

	const Tint = PetTraitFinishHelper.ImageTints[mutation]
	if not Tint then
		return
	end
	image:SetAttribute(ORIGINAL_IMAGE_COLOR, image.ImageColor3)
	image.ImageColor3 = Tint

	if mutation == "Rainbow" then
		const Gradient = Instance.new("UIGradient")
		Gradient.Name = GENERATED_NAME
		Gradient.Color = RainbowImageGradientColors
		Gradient.Rotation = 20
		Gradient.Parent = image
	end
end

-- ============================================================================
-- 2. REACTIVE RAINBOW HUE CYCLING
-- ============================================================================

CollectionService:GetInstanceAddedSignal(RAINBOW_TAG):Connect(function(Root: Instance)
	RainbowRoots[Root] = true
end)
for _, TaggedRoot: Instance in ipairs(CollectionService:GetTagged(RAINBOW_TAG)) do
	RainbowRoots[TaggedRoot] = true
end
CollectionService:GetInstanceRemovedSignal(RAINBOW_TAG):Connect(function(Root: Instance)
	RainbowTargetCache[Root] = nil
	RainbowRoots[Root] = nil
end)

if RunService:IsClient() then
	RunService.RenderStepped:Connect(function()
		const CurrentHue = (time() * RAINBOW_HUE_RATE) % 1
		for Root: Instance in pairs(RainbowRoots) do
			if Root.Parent then
				UpdateRainbowRoot(Root, CurrentHue)
			end
		end
	end)
end

return table.freeze(PetTraitVisuals)
