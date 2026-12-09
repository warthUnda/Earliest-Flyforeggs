--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Libraries --
const Janitor = require(ReplicatedStorage.Packages.Janitor)
const Ripple = require(ReplicatedStorage.Packages.Ripple)
const NumberFormat = require(ReplicatedStorage.Shared.Utilities.Economy.Core.NumberFormat)
const ButtonOutline = require(script.Parent.ButtonOutline)
const ButtonEffectsHelper = require(script.Parent.ButtonEffectsHelper)
const ButtonStepProbeHelper = require(script.Parent.ButtonStepProbeHelper)

-- Configs --
const INPUT_COOLDOWN_SECONDS = 0.35

export type Config = {
	onActivate: (() -> ())?,
	onCounted: ((value: number) -> ())?,
}

type SelfData = {
	_model: Model,
	_config: Config,
	_janitor: any,
	_enabled: boolean,
	_counter: number,
	_created: { Instance },
	_destroyed: boolean,
	_button: BasePart,
	_root: CFrame,
	_buttonOffset: CFrame,
	_layers: { ButtonEffectsHelper.Layer },
	_dipScale: number,
	_counterLabels: { TextLabel },
	_emitters: { ParticleEmitter },
	_sound: Sound?,
	_spring: any,
	_lastInput: number,
}

-- Tables --
const ButtonEffects = {}
ButtonEffects.__index = ButtonEffects
ButtonEffects.CONFETTI_COLORS = ButtonEffectsHelper.CONFETTI_COLORS

export type ButtonEffects = typeof(setmetatable({} :: SelfData, ButtonEffects))

-- Functions --
-- ============================================================================
-- 1. CONSTRUCTOR & INTERNAL WIRING
-- ============================================================================

--[=[
	Constructs a 3D spring press animation, outline, sound, and confetti controller for a world button.

	@param ModelInstance The button `Model` containing a `Button` `BasePart`.
	@param ProvidedConfig Optional activation and counter callbacks.
	@return A mounted `ButtonEffects` controller instance.
]=]
function ButtonEffects.new(ModelInstance: Model, ProvidedConfig: Config?): ButtonEffects
	const ButtonPart = ModelInstance:FindFirstChild("Button")
	if not ButtonPart or not ButtonPart:IsA("BasePart") then
		error(`ButtonEffects: {ModelInstance:GetFullName()} has no Button BasePart`, 0)
	end

	const RootFrame = ModelInstance:GetPivot()
	const ButtonOffset = RootFrame:ToObjectSpace(ButtonPart.CFrame)
	const Layers = ButtonEffectsHelper.CollectLayers(ModelInstance)
	const DipScale = ButtonEffectsHelper.ComputeDipScale(ModelInstance, RootFrame, ButtonPart)

	const SpringInstance = Ripple.createSpring(0, {
		dampingRatio = ButtonEffectsHelper.SPRING_DAMPING_RATIO,
		frequency = ButtonEffectsHelper.SPRING_FREQUENCY,
		start = true,
	})

	const Self: ButtonEffects = setmetatable({
		_model = ModelInstance,
		_config = (ProvidedConfig or {}) :: Config,
		_janitor = Janitor.new() :: any,
		_enabled = true,
		_counter = 0,
		_created = {} :: { Instance },
		_destroyed = false,
		_button = ButtonPart,
		_root = RootFrame,
		_buttonOffset = ButtonOffset,
		_layers = Layers,
		_dipScale = DipScale,
		_counterLabels = {} :: { TextLabel },
		_emitters = {} :: { ParticleEmitter },
		_sound = nil :: Sound?,
		_spring = SpringInstance :: any,
		_lastInput = -math.huge,
	}, ButtonEffects)

	Self._janitor:Add(ButtonOutline.mount(ModelInstance), true)
	Self:_resolveCounter()
	Self:_resolveEmitters()
	Self:_resolveSound()

	Self._janitor:Add(Self._spring, "destroy")
	Self._janitor:Add(
		Self._spring:onChange(function(SpringValue: number)
			Self:_applyGeometry(SpringValue)
		end),
		true
	)

	Self:_bindInput()
	return Self
end

--[=[
	Applies spring displacement to the button surface and decorative layers.

	@param SpringValue Current spring compression offset.
]=]
function ButtonEffects._applyGeometry(self: ButtonEffects, SpringValue: number)
	ButtonEffectsHelper.ApplyGeometry(
		self._button,
		self._root,
		self._buttonOffset,
		self._layers,
		SpringValue,
		self._dipScale or ButtonEffectsHelper.DEFAULT_DIP_SCALE
	)
end

--[=[
	Resolves counter TextLabels under the button model.
]=]
function ButtonEffects._resolveCounter(self: ButtonEffects)
	ButtonEffectsHelper.ResolveCounterLabels(self._model, self._counterLabels)
end

--[=[
	Builds confetti particle emitters attached to the button surface.
]=]
function ButtonEffects._resolveEmitters(self: ButtonEffects)
	ButtonEffectsHelper.BuildConfettiEmitters(self._button, self._created, self._emitters)
end

--[=[
	Resolves or synthesizes the click Sound instance for the button.
]=]
function ButtonEffects._resolveSound(self: ButtonEffects)
	self._sound = ButtonEffectsHelper.ResolveClickSound(self._model, self._created)
end

--[=[
	Connects local player clicks on a ClickDetector to input feedback.

	@param Detector ClickDetector attached to the button.
]=]
function ButtonEffects._listenTo(self: ButtonEffects, Detector: ClickDetector)
	if self._destroyed then
		return
	end
	self._janitor:Add(
		Detector.MouseClick:Connect(function(ClickingPlayer: Player)
			if ClickingPlayer == Players.LocalPlayer then
				self:_inputFeedback()
			end
		end),
		"Disconnect",
		"Detector"
	)
end

--[=[
	Wires step probes, ClickDetectors, and ProximityPrompts for the button.
]=]
function ButtonEffects._bindInput(self: ButtonEffects)
	local IsWatchingSteps = false
	const function BindStepProbe()
		if IsWatchingSteps or self._button:GetAttribute("StationButton") ~= true then
			return
		end
		IsWatchingSteps = true
		ButtonStepProbeHelper.WatchSteps(self :: any)
	end

	self._janitor:Add(self._button:GetAttributeChangedSignal("StationButton"):Connect(BindStepProbe))
	BindStepProbe()

	const function BindChildInput(ChildInstance: Instance)
		if ChildInstance:IsA("ClickDetector") then
			self:_listenTo(ChildInstance)
			return
		end
		if ChildInstance:IsA("ProximityPrompt") and ChildInstance.Name == "StationButtonPrompt" then
			self._janitor:Add(
				ChildInstance.Triggered:Connect(function(TriggeringPlayer: Player)
					if TriggeringPlayer == Players.LocalPlayer then
						self:_inputFeedback()
					end
				end),
				"Disconnect",
				"StationPrompt"
			)
		end
	end

	self._janitor:Add(self._button.ChildAdded:Connect(BindChildInput))
	for _, ChildInstance: Instance in ipairs(self._button:GetChildren()) do
		BindChildInput(ChildInstance)
	end
end

--[=[
	Rate-limits local activation input and triggers feedback.

	@param WasStepped True when triggered by standing on the button.
]=]
function ButtonEffects._inputFeedback(self: ButtonEffects, WasStepped: boolean?)
	const NowClock = os.clock()
	if NowClock - self._lastInput < INPUT_COOLDOWN_SECONDS then
		return
	end
	self._lastInput = NowClock
	self:PlayFeedback(WasStepped)
end

-- ============================================================================
-- 2. PUBLIC FEEDBACK & LIFECYCLE METHODS
-- ============================================================================

--[=[
	Triggers one button activation impulse, confetti burst, click sound, and activation callback.

	@param WasStepped True when triggered by standing on the button rather than clicking/prompting.
]=]
function ButtonEffects.PlayFeedback(self: ButtonEffects, WasStepped: boolean?)
	if not self._enabled then
		return
	end

	const ImpulseAmount = if WasStepped then ButtonEffectsHelper.STEP_IMPULSE else ButtonEffectsHelper.IMPULSE
	self._spring:impulse(ImpulseAmount)

	for _, Emitter: ParticleEmitter in ipairs(self._emitters) do
		Emitter:Emit(ButtonEffectsHelper.CONFETTI_PER_COLOR)
	end

	if self._sound then
		self._sound:Play()
	end

	self:SetCounter(self._counter + 1)

	const OnActivate = self._config.onActivate
	if OnActivate then
		OnActivate()
	end
end

--[=[
	Sets whether the button responds to local feedback activations.

	@param Enabled Whether press feedback is enabled.
]=]
function ButtonEffects.SetEnabled(self: ButtonEffects, Enabled: boolean)
	self._enabled = Enabled
end

--[=[
	Returns whether press feedback is currently enabled.

	@return True when enabled.
]=]
function ButtonEffects.IsEnabled(self: ButtonEffects): boolean
	return self._enabled
end

--[=[
	Updates the formatted counter text and shadow labels together and invokes `onCounted`.

	@param CounterValue New integer press count.
]=]
function ButtonEffects.SetCounter(self: ButtonEffects, CounterValue: number)
	self._counter = CounterValue
	const FormattedText = NumberFormat(CounterValue)
	for _, CounterLabel: TextLabel in ipairs(self._counterLabels) do
		CounterLabel.Text = FormattedText
	end

	const OnCounted = self._config.onCounted
	if OnCounted then
		OnCounted(CounterValue)
	end
end

--[=[
	Releases all input connections, destroys created instances, and restores resting geometry.
]=]
function ButtonEffects.Destroy(self: ButtonEffects)
	self._destroyed = true
	self._janitor:Destroy()

	for _, CreatedInstance: Instance in ipairs(self._created) do
		if CreatedInstance.Parent then
			CreatedInstance:Destroy()
		end
	end

	ButtonEffectsHelper.RestoreGeometry(self._button, self._root, self._buttonOffset, self._layers)
end

return ButtonEffects
