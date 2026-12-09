--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared")

-- Libraries --
const ApexBirdAnimations = require(ReplicatedStorage.Shared.Utilities.ApexBirds.Core.ApexBirdAnimations)
const ApexBirdRoute = require(ReplicatedStorage.Shared.Utilities.ApexBirds.Core.ApexBirdRoute)
const ApexBirdRules = require(ReplicatedStorage.Shared.Utilities.ApexBirds.Core.ApexBirdRules)
const PetTraitVisuals = require(script.Parent.Parent.Parent.EggsPets.Controller.PetTraitVisuals)
const RusticAssets = require(ReplicatedStorage.Shared.Utilities.UI.Core.RusticAssets)
const ApexBirdsPoseHelper = require(script.Parent.ApexBirdsPoseHelper)

-- Configs --
const BIRD_SCALE = 2.1
const VISIBILITY_RANGE = 5000

export type Tutorial = {
	gui: BillboardGui,
	arrow: ImageLabel,
}

export type Visual = {
	model: Model,
	bird: Model,
	egg: Model,
	eggSize: Vector3,
	carrier: BasePart,
	tutorial: Tutorial?,
	bones: { [string]: Bone },
	parts: { BasePart },
	beams: { Beam },
	burst: ParticleEmitter,
	sound: Sound,
	generation: number,
	lastFade: number?,
	lastBeamFade: number?,
	released: boolean,
}

export type Record = {
	source: Instance,
	zone: number,
	slot: number,
	route: ApexBirdRoute.Route,
	dirty: boolean,
	state: string?,
	generation: number,
	startedAt: number,
	routeOffsetSeconds: number,
	caughtAt: number?,
	mutation: string,
	eggRarity: string?,
	visual: Visual?,
	cleanup: any,
}

-- Tables --
const ReadyTemplates: { [Instance]: number? } = setmetatable({}, { __mode = "k" }) :: any
const ApexBirdsVisualHelper = {
	SCALE = BIRD_SCALE,
	RANGE = VISIBILITY_RANGE,
	ApplyPose = ApexBirdsPoseHelper.ApplyPose,
	TriggerEggRelease = ApexBirdsPoseHelper.TriggerEggRelease,
}

-- Local Functions --
const function MakeInert(Part: BasePart)
	Part.Anchored = true
	Part.CanCollide = false
	Part.CanTouch = false
	Part.CanQuery = false
	Part.CastShadow = false
end

const function RemoveBehavior(TargetModel: Model)
	for _, Child: Instance in TargetModel:GetDescendants() do
		if Child:IsA("BasePart") then
			MakeInert(Child)
		elseif
			Child:IsA("LuaSourceContainer")
			or Child:IsA("Constraint")
			or Child:IsA("JointInstance")
			or Child:IsA("BodyMover")
			or Child:IsA("ProximityPrompt")
			or Child:IsA("LayerCollector")
			or Child:IsA("Animator")
		then
			Child:Destroy()
		end
	end
end

-- Functions --
-- ============================================================================
-- 1. APEX BIRD VISUAL ASSEMBLY & TUTORIAL BILLBOARD
-- ============================================================================

--[=[
	Checks whether a replicated bird or egg template has streamed its full descendant count.
	@param Template Instance -- Template model or part.
	@return boolean -- True when ready to clone.
]=]
function ApexBirdsVisualHelper.IsTemplateReady(Template: Instance): boolean
	const Expected = Template:GetAttribute("FlightWarmupDescendantCount")
	if type(Expected) ~= "number" then
		return false
	end
	if ReadyTemplates[Template] ~= Expected then
		if #Template:GetDescendants() < Expected then
			return false
		end
		ReadyTemplates[Template] = Expected
	end
	return true
end

--[=[
	Creates the overhead "Steal the egg!" tutorial BillboardGui above an apex bird carrier part.
	@param Carrier BasePart -- Invisible capture center BasePart.
	@return Tutorial -- Constructed tutorial GUI and animated arrow label.
]=]
function ApexBirdsVisualHelper.CreateTutorial(Carrier: BasePart): Tutorial
	const Gui = Instance.new("BillboardGui")
	Gui.Name, Gui.Adornee = "ApexEggTutorial", Carrier
	Gui.Size, Gui.SizeOffset = UDim2.fromOffset(300, 150), Vector2.new(0, 0.5)
	Gui.StudsOffsetWorldSpace = Vector3.new(0, 42, 0)
	Gui.AlwaysOnTop, Gui.LightInfluence = true, 0

	const Text = Instance.new("TextLabel")
	Text.Name, Text.Text = "Directions", "Steal the egg!"
	Text.BackgroundTransparency, Text.Size = 1, UDim2.fromScale(1, 0.36)
	Text.Font, Text.TextSize, Text.TextScaled = Enum.Font.FredokaOne, 38, true
	Text.TextColor3, Text.TextStrokeColor3 = Color3.fromRGB(255, 231, 118), Color3.fromRGB(47, 31, 20)
	Text.TextStrokeTransparency, Text.Parent = 0, Gui

	const Limit = Instance.new("UITextSizeConstraint")
	Limit.MinTextSize, Limit.MaxTextSize, Limit.Parent = 18, 38, Text

	const Arrow = Instance.new("ImageLabel")
	Arrow.Name, Arrow.BackgroundTransparency = "DownArrow", 1
	Arrow.Image, Arrow.ScaleType = RusticAssets.GuidanceArrow, Enum.ScaleType.Fit
	Arrow.Active, Arrow.Selectable = false, false
	Arrow.AnchorPoint, Arrow.Size = Vector2.new(0.5, 1), UDim2.fromOffset(76, 76)
	Arrow.Position = UDim2.new(0.5, 0, 1, -8)
	Arrow.Parent = Gui
	Gui.Parent = Carrier

	return { gui = Gui, arrow = Arrow }
end

--[=[
	Builds the rigged apex bird model, carried egg visual, capture wind beams, and release particle burst.
	@param BirdRecord Record -- Replicated apex bird record.
	@param BirdsContainer Folder -- Workspace.LocalApexBirds container.
	@param TemplatesBank Instance? -- ReplicatedStorage.Shared.ApexBirdTemplates folder.
	@return Visual? -- Constructed bird visual state, or nil if templates are not yet streamed.
]=]
function ApexBirdsVisualHelper.CreateVisual(
	BirdRecord: Record,
	BirdsContainer: Folder,
	TemplatesBank: Instance?
): Visual?
	if BirdRecord.eggRarity ~= "Epic" and BirdRecord.eggRarity ~= "Legendary" then
		return nil
	end
	const BirdName = ApexBirdRules.Zones[BirdRecord.zone].bird
	const Bank = TemplatesBank or SharedFolder:FindFirstChild("ApexBirdTemplates")
	const Source = if Bank then Bank:FindFirstChild(BirdName) else nil
	const EggBank = ReplicatedStorage:FindFirstChild("Eggs")
	const RarityFolder = if EggBank then EggBank:FindFirstChild(BirdRecord.eggRarity .. " Eggs") else nil
	const EggSource = if RarityFolder then RarityFolder:FindFirstChild(tostring(BirdRecord.zone)) else nil

	if
		not Source
		or not Source:IsA("Model")
		or not EggSource
		or not (EggSource:IsA("Model") or EggSource:IsA("BasePart"))
		or not ApexBirdsVisualHelper.IsTemplateReady(Source)
		or not ApexBirdsVisualHelper.IsTemplateReady(EggSource)
	then
		return nil
	end

	for BoneName: string in ApexBirdAnimations[BirdName].clips.CarryFlight.frames[1].poses do
		const FoundBone = Source:FindFirstChild(BoneName, true)
		if not FoundBone or not FoundBone:IsA("Bone") then
			return nil
		end
	end

	const RootModel = Instance.new("Model")
	RootModel.Name = BirdRecord.source.Name
	RootModel:SetAttribute("Generation", BirdRecord.generation)
	RootModel:SetAttribute("Zone", BirdRecord.zone)
	RootModel:SetAttribute("Slot", BirdRecord.slot)
	RootModel:SetAttribute("Bird", BirdName)
	RootModel:SetAttribute("EggRarity", BirdRecord.eggRarity)

	const BirdClone = Source:Clone()
	BirdClone.Name = "Bird"
	RemoveBehavior(BirdClone)
	BirdClone:ScaleTo(Source:GetScale() * BIRD_SCALE)
	BirdClone.Parent = RootModel

	const Bones = {} :: { [string]: Bone }
	for _, Child: Instance in BirdClone:GetDescendants() do
		if Child:IsA("Bone") then
			Bones[Child.Name] = Child
		end
	end

	const EggModel = Instance.new("Model")
	EggModel.Name = "Egg"
	EggModel:SetAttribute("Mutation", BirdRecord.mutation)
	EggModel:SetAttribute("EggRarity", BirdRecord.eggRarity)
	EggModel:SetAttribute("MutationVisualRange", VISIBILITY_RANGE)
	const EggVisual = EggSource:Clone()
	EggVisual.Parent = EggModel
	RemoveBehavior(EggModel)

	const _InitialFrame: CFrame, InitialSize: Vector3 = EggModel:GetBoundingBox()
	EggModel:ScaleTo(12.5 / math.max(InitialSize.X, InitialSize.Y, InitialSize.Z))
	const BoundsFrame: CFrame, EggSize: Vector3 = EggModel:GetBoundingBox()
	EggModel:PivotTo(BoundsFrame:Inverse() * EggModel:GetPivot())
	PetTraitVisuals.apply(EggModel, BirdRecord.mutation)
	EggModel.Parent = RootModel

	const Carrier = Instance.new("Part")
	Carrier.Name, Carrier.Transparency, Carrier.Size = "CaptureCenter", 1, Vector3.one
	MakeInert(Carrier)
	Carrier.Parent = RootModel

	const Beams = ApexBirdsPoseHelper.BuildCaptureOutline(Carrier)
	const CenterAttachment = Instance.new("Attachment")
	CenterAttachment.Parent = Carrier

	const Burst = Instance.new("ParticleEmitter")
	Burst.Name, Burst.Texture = "ReleaseFlecks", "rbxasset://textures/particles/sparkles_main.dds"
	Burst.Color = ColorSequence.new(Color3.fromRGB(255, 233, 155), Color3.new(1, 1, 1))
	Burst.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.4), NumberSequenceKeypoint.new(1, 0) })
	Burst.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.15), NumberSequenceKeypoint.new(1, 1) })
	Burst.Rate, Burst.Lifetime, Burst.Speed = 0, NumberRange.new(0.35, 0.7), NumberRange.new(12, 25)
	Burst.SpreadAngle, Burst.LightEmission, Burst.Parent = Vector2.new(180, 180), 0.5, CenterAttachment

	const ReleaseSound = Instance.new("Sound")
	ReleaseSound.SoundId = "rbxasset://sounds/volume_slider.ogg"
	ReleaseSound.Volume, ReleaseSound.PlaybackSpeed, ReleaseSound.RollOffMaxDistance = 0.4, 1.25, 300
	ReleaseSound.Parent = Carrier

	const Parts = {} :: { BasePart }
	for _, Child: Instance in BirdClone:GetDescendants() do
		if Child:IsA("BasePart") then
			table.insert(Parts, Child)
		end
	end
	for _, Child: Instance in EggModel:GetDescendants() do
		if Child:IsA("BasePart") then
			table.insert(Parts, Child)
		end
	end

	const CreatedVisual: Visual = {
		model = RootModel,
		bird = BirdClone,
		egg = EggModel,
		eggSize = EggSize,
		carrier = Carrier,
		tutorial = nil,
		bones = Bones,
		parts = Parts,
		beams = Beams,
		burst = Burst,
		sound = ReleaseSound,
		generation = BirdRecord.generation,
		lastFade = nil,
		lastBeamFade = nil,
		released = false,
	}
	BirdRecord.cleanup:Add(RootModel, "Destroy", "Visual")
	RootModel.Parent = BirdsContainer
	return CreatedVisual
end

return ApexBirdsVisualHelper
