--!strict
--!native
--!optimize 2

-- Configs --
const GLOW_IMAGE = "rbxasset://textures/ui/AvatarExperience/glowLight.png"
const GLOW_LAYERS = table.freeze({ "Aura", "Core" })
const MONEY_COLOR = Color3.fromRGB(85, 255, 70)
const WHITE_COLOR = Color3.new(1, 1, 1)
const BLACK_COLOR = Color3.new(0, 0, 0)
const LEGENDARY_END_COLOR = Color3.fromRGB(225, 105, 0)
const LABEL_FONT = Font.fromName("BuilderSans", Enum.FontWeight.ExtraBold)

-- Tables --
const RarityColors: { [string]: Color3 } = table.freeze({
	Common = Color3.fromRGB(35, 215, 70),
	Rare = Color3.fromRGB(35, 110, 255),
	Epic = Color3.fromRGB(155, 45, 255),
	Legendary = Color3.fromRGB(255, 180, 20),
	Mythic = Color3.fromRGB(255, 65, 65),
	Divine = Color3.fromRGB(176, 75, 255),
})

const MutationAccentColors: { [string]: Color3 } = table.freeze({
	Silver = Color3.fromRGB(155, 170, 190),
	Golden = Color3.fromRGB(255, 185, 35),
	Diamond = Color3.fromRGB(90, 210, 255),
})

const RainbowKeypoints = {} :: { ColorSequenceKeypoint }
for Index = 0, 6 do
	table.insert(RainbowKeypoints, ColorSequenceKeypoint.new(Index / 6, Color3.fromHSV(Index / 7, 0.85, 1)))
end
const RainbowSequence = ColorSequence.new(RainbowKeypoints)

const DivineSequence = ColorSequence.new({
	ColorSequenceKeypoint.new(0, WHITE_COLOR),
	ColorSequenceKeypoint.new(0.3, Color3.fromRGB(174, 121, 206)),
	ColorSequenceKeypoint.new(0.65, Color3.fromRGB(251, 224, 164)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 180, 73)),
})

const PetLabelStyle = {
	Money = MONEY_COLOR,
	Font = LABEL_FONT,
	RarityColors = RarityColors,
}

-- Local Functions --
const function ApplyBoldOutline(Label: TextLabel)
	Label.FontFace = LABEL_FONT
	Label.TextStrokeTransparency = 1
	const Stroke = Label:FindFirstChildWhichIsA("UIStroke") or Instance.new("UIStroke")
	Stroke.Color = BLACK_COLOR
	Stroke.Thickness = 2
	Stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	Stroke.Parent = Label
end

-- Functions --

-- ============================================================================
-- 1. TEXT LABEL & BILLBOARD RARITY STYLING
-- ============================================================================

--[=[
	Styles a `TextLabel` with white extra-bold BuilderSans typography and a 2px black contextual stroke.
	@param label TextLabel -- Target text label.
]=]
function PetLabelStyle.name(label: TextLabel)
	label.TextColor3 = WHITE_COLOR
	ApplyBoldOutline(label)
end

--[=[
	Applies mutation gradient coloring (`Silver`, `Golden`, `Diamond`, `Rainbow`) onto `label`.
	@param label TextLabel -- Target mutation text label.
	@param mutation string -- Mutation tier identifier.
]=]
function PetLabelStyle.mutation(label: TextLabel, mutation: string)
	PetLabelStyle.name(label)
	const Gradient = Instance.new("UIGradient")
	Gradient.Rotation = if mutation == "Rainbow" then 0 else 90
	if mutation == "Rainbow" then
		Gradient.Color = RainbowSequence
	else
		Gradient.Color = ColorSequence.new(WHITE_COLOR, MutationAccentColors[mutation] or WHITE_COLOR)
	end
	Gradient.Parent = label
end

--[=[
	Applies rarity gradient coloring and bold outline styling onto `label`.
	@param label TextLabel -- Target rarity text label.
	@param tier string? -- Rarity tier name.
]=]
function PetLabelStyle.rarity(label: TextLabel, tier: string?)
	label.TextColor3 = WHITE_COLOR
	const BaseColor = RarityColors[tier or ""] or WHITE_COLOR
	const EndColor = if tier == "Legendary" then LEGENDARY_END_COLOR else BaseColor
	const Gradient = label:FindFirstChildWhichIsA("UIGradient") or Instance.new("UIGradient")
	Gradient.Rotation = 90
	Gradient.Color = if tier == "Divine"
		then DivineSequence
		else ColorSequence.new({
			ColorSequenceKeypoint.new(0, WHITE_COLOR),
			ColorSequenceKeypoint.new(0.55, BaseColor),
			ColorSequenceKeypoint.new(1, EndColor),
		})
	Gradient.Parent = label
	ApplyBoldOutline(label)
end

--[=[
	Styles a currency/income `TextLabel` with bright money green and bold outline.
	@param label TextLabel -- Target money text label.
]=]
function PetLabelStyle.money(label: TextLabel)
	label.TextColor3 = MONEY_COLOR
	ApplyBoldOutline(label)
end

--[=[
	Creates a two-layer radial aura `BillboardGui` glow around rare/mythic world eggs.
	@param parent Instance -- Host parent container.
	@param adornee Instance -- World adornee part/attachment.
	@param diameter number -- World-space stud diameter.
	@param tier string -- Rarity tier name.
	@return BillboardGui -- Created `"RarityGlow"` billboard.
]=]
function PetLabelStyle.eggGlow(parent: Instance, adornee: Instance, diameter: number, tier: string): BillboardGui
	const GlowGui = Instance.new("BillboardGui")
	GlowGui.Name = "RarityGlow"
	GlowGui.Adornee = adornee
	GlowGui.Size = UDim2.new(diameter, 24, diameter, 24)
	GlowGui.MaxDistance = 0
	GlowGui.AlwaysOnTop = false
	GlowGui.LightInfluence = 0
	GlowGui.Brightness = 2.5
	GlowGui.Active = false

	for _, LayerName: string in ipairs(GLOW_LAYERS) do
		const LayerImage = Instance.new("ImageLabel")
		LayerImage.Name = LayerName
		LayerImage.AnchorPoint = Vector2.new(0.5, 0.5)
		LayerImage.Position = UDim2.fromScale(0.5, 0.5)
		const LayerScale = if LayerName == "Aura" then 1 else 0.5
		LayerImage.Size = UDim2.fromScale(LayerScale, LayerScale)
		LayerImage.BackgroundTransparency = 1
		LayerImage.Image = GLOW_IMAGE
		LayerImage.ImageColor3 = if tier == "Mythic" then WHITE_COLOR else RarityColors[tier] or WHITE_COLOR
		LayerImage.ImageTransparency = if LayerName == "Aura" then 0.18 else 0.12
		LayerImage.Active = false
		if tier == "Mythic" then
			const Gradient = Instance.new("UIGradient")
			Gradient.Color = RainbowSequence
			Gradient.Rotation = 25
			Gradient.Parent = LayerImage
		end
		LayerImage.Parent = GlowGui
	end

	GlowGui.Parent = parent
	return GlowGui
end

--[=[
	Creates a world-space `"EggRarityLabel"` `BillboardGui` (plus an automatic mythic aura glow).
	@param parent Instance -- Host model/part parent.
	@param adornee Instance -- Adornee part/attachment.
	@param tier string -- Rarity tier name.
	@param offset Vector3 -- World-space stud offset above adornee.
	@return BillboardGui -- Created `"EggRarityLabel"` billboard.
]=]
function PetLabelStyle.eggLabel(parent: Instance, adornee: Instance, tier: string, offset: Vector3): BillboardGui
	const Billboard = Instance.new("BillboardGui")
	Billboard.Name = "EggRarityLabel"
	Billboard.Adornee = adornee
	Billboard.Size = UDim2.fromOffset(288, 36)
	Billboard.SizeOffset = Vector2.new(0, 0.5)
	Billboard.StudsOffsetWorldSpace = offset
	Billboard.MaxDistance = 90
	Billboard.LightInfluence = 0
	Billboard.AlwaysOnTop = false

	const RarityText = Instance.new("TextLabel")
	RarityText.Name = "Rarity"
	RarityText.Text = tier
	RarityText.Position = UDim2.fromOffset(5, 0)
	RarityText.Size = UDim2.new(1, -10, 1, 0)
	RarityText.BackgroundTransparency = 1
	RarityText.TextSize = 29
	RarityText.TextScaled = true

	const SizeConstraint = Instance.new("UITextSizeConstraint")
	SizeConstraint.MinTextSize = 13
	SizeConstraint.MaxTextSize = 29
	SizeConstraint.Parent = RarityText

	PetLabelStyle.rarity(RarityText, tier)
	RarityText.Parent = Billboard
	Billboard.Parent = parent

	if tier == "Mythic" and parent:IsA("Model") then
		const BoundsFrame: CFrame, Extent: Vector3 = parent:GetBoundingBox()
		const Diameter = math.max(Extent.X, Extent.Y, Extent.Z) * 2.4
		const Glow = PetLabelStyle.eggGlow(parent, adornee, Diameter, tier)
		Glow.MaxDistance = 200
		if adornee:IsA("BasePart") then
			Glow.StudsOffsetWorldSpace = BoundsFrame.Position - adornee.Position
		end
	end

	return Billboard
end

return table.freeze(PetLabelStyle)
