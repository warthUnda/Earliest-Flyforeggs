--!strict
--!native
--!optimize 2

-- Configs --
const SPRING_DAMPING_RATIO = 0.3
const SPRING_FREQUENCY = 3
const IMPULSE = 75
const STEP_IMPULSE = -IMPULSE * math.exp(-math.pi * SPRING_DAMPING_RATIO / math.sqrt(1 - SPRING_DAMPING_RATIO ^ 2))

const MIN_DISPLACEMENT = -8
const MAX_DISPLACEMENT = 6.5
const WIDTH_PER_STUD = 0.08
const MAX_WIDTH = 0.5
const MIN_LAYER_SIZE = 0.05

const RISE_SCALE = 0.335
const SPRING_PEAK_DIP = 0.9948
const TARGET_DIP_FRACTION = 0.95
const DEFAULT_STROKE = 1.8324
const DEFAULT_DIP_SCALE = (DEFAULT_STROKE * TARGET_DIP_FRACTION) / SPRING_PEAK_DIP

const CONFETTI_PER_COLOR = 6
const CLICK_SOUND_NAME = "Click"
const CLICK_SOUND_ID = "rbxassetid://139695696073793"
const WIDENING_LAYERS = { "Button", "Bezel" }
const COUNTER_LABEL_NAMES = { "TextLabel", "DropShadow" }

const CONFETTI_COLORS = table.freeze({
	Color3.fromRGB(255, 204, 83),
	Color3.fromRGB(255, 113, 139),
	Color3.fromRGB(88, 218, 193),
	Color3.fromRGB(109, 184, 255),
})

export type Layer = {
	part: BasePart,
	size: Vector3,
	mesh: SpecialMesh?,
	meshScale: Vector3?,
}

-- Tables --
const ButtonEffectsHelper = {
	CONFETTI_COLORS = CONFETTI_COLORS,
	CONFETTI_PER_COLOR = CONFETTI_PER_COLOR,
	SPRING_DAMPING_RATIO = SPRING_DAMPING_RATIO,
	SPRING_FREQUENCY = SPRING_FREQUENCY,
	IMPULSE = IMPULSE,
	STEP_IMPULSE = STEP_IMPULSE,
	DEFAULT_DIP_SCALE = DEFAULT_DIP_SCALE,
}

-- Functions --
-- ============================================================================
-- 1. GEOMETRY & FEEDBACK ASSET BUILDERS
-- ============================================================================

--[=[
	Collects the resting dimensions and file-mesh scales for widening layers of a button model.

	@param ModelInstance The world button `Model`.
	@return Array of cached `Layer` snapshots.
]=]
function ButtonEffectsHelper.CollectLayers(ModelInstance: Model): { Layer }
	const Layers = {} :: { Layer }
	for _, LayerName: string in ipairs(WIDENING_LAYERS) do
		const LayerPart = ModelInstance:FindFirstChild(LayerName)
		if not LayerPart or not LayerPart:IsA("BasePart") then
			continue
		end
		const SpecialCandidate = LayerPart:FindFirstChildOfClass("SpecialMesh")
		const FileMesh = if SpecialCandidate and SpecialCandidate.MeshType == Enum.MeshType.FileMesh
			then SpecialCandidate
			else nil
		table.insert(Layers, {
			part = LayerPart,
			size = LayerPart.Size,
			mesh = FileMesh,
			meshScale = if FileMesh then FileMesh.Scale / LayerPart.Size else nil,
		})
	end
	return Layers
end

--[=[
	Computes the downward spring travel scale needed to depress 95% of exposed bezel stroke.

	@param ModelInstance The button `Model`.
	@param RootFrame Model pivot frame at rest.
	@param ButtonPart Primary `Button` part.
	@return Downward spring scale factor.
]=]
function ButtonEffectsHelper.ComputeDipScale(ModelInstance: Model, RootFrame: CFrame, ButtonPart: BasePart): number
	const BezelPart = ModelInstance:FindFirstChild("Bezel") or ModelInstance:FindFirstChild("Base")
	local ExposedStroke = DEFAULT_STROKE
	if BezelPart and BezelPart:IsA("BasePart") then
		const ButtonTop = RootFrame:PointToObjectSpace(ButtonPart.Position).Y + ButtonPart.Size.Y * 0.5
		const BezelTop = RootFrame:PointToObjectSpace(BezelPart.Position).Y + BezelPart.Size.Y * 0.5
		ExposedStroke = ButtonTop - BezelTop
	end
	return (math.max(ExposedStroke, 0.1) * TARGET_DIP_FRACTION) / SPRING_PEAK_DIP
end

--[=[
	Applies clamped spring displacement and radial widening relative to cached resting geometry.

	@param ButtonPart Primary `Button` part.
	@param RootFrame Stationary model pivot frame.
	@param ButtonOffset Resting object-space button offset.
	@param Layers Cached widening layer records.
	@param SpringValue Current spring scalar.
	@param DipScale Downward travel multiplier.
]=]
function ButtonEffectsHelper.ApplyGeometry(
	ButtonPart: BasePart,
	RootFrame: CFrame,
	ButtonOffset: CFrame,
	Layers: { Layer },
	SpringValue: number,
	DipScale: number
)
	const ScaledValue = if SpringValue < 0 then SpringValue * DipScale else SpringValue * RISE_SCALE
	const ClampedDisplacement = math.clamp(ScaledValue, MIN_DISPLACEMENT, MAX_DISPLACEMENT)
	const RadialWidening = math.clamp(ClampedDisplacement * WIDTH_PER_STUD, -MAX_WIDTH, MAX_WIDTH)

	ButtonPart.CFrame = RootFrame * ButtonOffset * CFrame.new(0, ClampedDisplacement, 0)
	for _, LayerRecord: Layer in ipairs(Layers) do
		LayerRecord.part.Size = Vector3.new(
			math.max(LayerRecord.size.X + RadialWidening, MIN_LAYER_SIZE),
			LayerRecord.size.Y,
			math.max(LayerRecord.size.Z + RadialWidening, MIN_LAYER_SIZE)
		)
		if LayerRecord.mesh and LayerRecord.meshScale then
			LayerRecord.mesh.Scale = LayerRecord.part.Size * LayerRecord.meshScale
		end
	end
end

--[=[
	Restores button CFrame and layer sizes back to their resting construction state.

	@param ButtonPart Primary `Button` part.
	@param RootFrame Stationary model pivot frame.
	@param ButtonOffset Resting object-space button offset.
	@param Layers Cached widening layer records.
]=]
function ButtonEffectsHelper.RestoreGeometry(
	ButtonPart: BasePart,
	RootFrame: CFrame,
	ButtonOffset: CFrame,
	Layers: { Layer }
)
	if ButtonPart.Parent then
		ButtonPart.CFrame = RootFrame * ButtonOffset
	end
	for _, LayerRecord: Layer in ipairs(Layers) do
		if LayerRecord.part.Parent then
			LayerRecord.part.Size = LayerRecord.size
		end
		if LayerRecord.mesh and LayerRecord.mesh.Parent and LayerRecord.meshScale then
			LayerRecord.mesh.Scale = LayerRecord.size * LayerRecord.meshScale
		end
	end
end

--[=[
	Populates optional `ClickCounter` text and shadow labels when authored on the model.

	@param ModelInstance The button `Model`.
	@param OutLabels Destination array populated with counter `TextLabel`s.
]=]
function ButtonEffectsHelper.ResolveCounterLabels(ModelInstance: Model, OutLabels: { TextLabel })
	table.clear(OutLabels)
	const CounterPart = ModelInstance:FindFirstChild("ClickCounter")
	const CounterGui = CounterPart and CounterPart:FindFirstChildOfClass("SurfaceGui")
	if not CounterGui then
		return
	end
	for _, LabelName: string in ipairs(COUNTER_LABEL_NAMES) do
		const FoundLabel = CounterGui:FindFirstChild(LabelName)
		if FoundLabel and FoundLabel:IsA("TextLabel") then
			table.insert(OutLabels, FoundLabel)
		end
	end
end

--[=[
	Creates confetti `ParticleEmitter`s under a `PressConfetti` attachment on the button surface.

	@param ButtonPart Primary `Button` part.
	@param CreatedInstances Tracking list for destructor cleanup.
	@param OutEmitters Destination array populated with created `ParticleEmitter`s.
]=]
function ButtonEffectsHelper.BuildConfettiEmitters(
	ButtonPart: BasePart,
	CreatedInstances: { Instance },
	OutEmitters: { ParticleEmitter }
)
	const ConfettiAttachment = Instance.new("Attachment")
	ConfettiAttachment.Name = "PressConfetti"
	ConfettiAttachment.Position = Vector3.new(0, ButtonPart.Size.Y * 0.5 + 0.12, 0)
	ConfettiAttachment.Parent = ButtonPart
	table.insert(CreatedInstances, ConfettiAttachment)

	for ColorIndex, ConfettiColor: Color3 in ipairs(CONFETTI_COLORS) do
		const Emitter = Instance.new("ParticleEmitter")
		Emitter.Name = `Confetti{ColorIndex}`
		Emitter.Texture = "rbxasset://textures/sky/white.png"
		Emitter.Color = ColorSequence.new(ConfettiColor)
		Emitter.Enabled = false
		Emitter.Rate = 0
		Emitter.Lifetime = NumberRange.new(0.7, 1)
		Emitter.Speed = NumberRange.new(18, 26)
		Emitter.EmissionDirection = Enum.NormalId.Top
		Emitter.SpreadAngle = Vector2.new(70, 70)
		Emitter.Acceleration = Vector3.new(0, -38, 0)
		Emitter.Drag = 1.3
		Emitter.Rotation = NumberRange.new(-180, 180)
		Emitter.RotSpeed = NumberRange.new(-240, 240)
		Emitter.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.3, 0.08),
			NumberSequenceKeypoint.new(0.75, 0.25, 0.06),
			NumberSequenceKeypoint.new(1, 0.12, 0.03),
		})
		Emitter.Squash = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.25, 0.15),
			NumberSequenceKeypoint.new(0.3, -0.35, 0.2),
			NumberSequenceKeypoint.new(0.6, 0.8, 0.25),
			NumberSequenceKeypoint.new(1, -0.2, 0.15),
		})
		Emitter.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(0.65, 0),
			NumberSequenceKeypoint.new(1, 1),
		})
		Emitter.LightEmission = 0
		Emitter.LightInfluence = 0.2
		Emitter.LockedToPart = false
		Emitter.VelocityInheritance = 0
		Emitter.Parent = ConfettiAttachment
		table.insert(OutEmitters, Emitter)
	end
end

--[=[
	Finds or creates the button click `Sound` instance on the button model.

	@param ModelInstance The button `Model`.
	@param CreatedInstances Tracking list for destructor cleanup.
	@return The resolved or newly created `Sound`.
]=]
function ButtonEffectsHelper.ResolveClickSound(ModelInstance: Model, CreatedInstances: { Instance }): Sound
	const ExistingSound = ModelInstance:FindFirstChild(CLICK_SOUND_NAME)
	if ExistingSound and ExistingSound:IsA("Sound") then
		return ExistingSound
	end

	const CreatedSound = Instance.new("Sound")
	CreatedSound.Name = CLICK_SOUND_NAME
	CreatedSound.SoundId = CLICK_SOUND_ID
	CreatedSound.Volume = 1
	CreatedSound.Parent = ModelInstance
	table.insert(CreatedInstances, CreatedSound)
	return CreatedSound
end

return ButtonEffectsHelper
