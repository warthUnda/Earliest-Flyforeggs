--!strict
--!native
--!optimize 2

-- Services --
const GamepadService = game:GetService("GamepadService") :: GamepadService
const GuiService = game:GetService("GuiService") :: GuiService
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService
const StarterPlayer = game:GetService("StarterPlayer") :: StarterPlayer
const UserInputService = game:GetService("UserInputService") :: UserInputService

-- Static References --
const LocalPlayer = Players.LocalPlayer :: Player
const PlayerGui = LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui
const PlayerModule = StarterPlayer:WaitForChild("PlayerModule")
const CameraContext = PlayerModule:WaitForChild("InputContexts"):WaitForChild("CameraContext") :: InputContext
const CameraRotationAction = CameraContext:WaitForChild("CameraRotationAction") :: InputAction
const RightCameraBinding = CameraRotationAction:WaitForChild("GamepadBinding") :: InputBinding

-- Libraries --
const Janitor = require(ReplicatedStorage.Packages.Janitor)
const RunTrace = require(ReplicatedStorage.Shared.Utilities.Flight.Core.RunTrace)
const FlightAudio = require(script.Parent.FlightAudio)
const GlideCameraViewHelper = require(script.Parent.GlideCameraViewHelper)
const GlideContactHelper = require(script.Parent.GlideContactHelper)
const GlideInputHelper = require(script.Parent.GlideInputHelper)
const GlidePhysicsHelper = require(script.Parent.GlidePhysicsHelper)
const GlideRingHelper = require(script.Parent.GlideRingHelper)
const GlideSessionHelper = require(script.Parent.GlideSessionHelper)
const GlideSlideCameraHelper = require(script.Parent.GlideSlideCameraHelper)
const GlideTypesHelper = require(script.Parent.GlideTypesHelper)
const SpeedLines = require(script.Parent.SpeedLines)

const CameraModule = require(PlayerModule:WaitForChild("CameraModule")) :: GlideTypesHelper.CameraModuleRef
const ControlModule = require(PlayerModule:WaitForChild("ControlModule")) :: GlideTypesHelper.ControlModule

-- Configs --
const SYNCED_BINDING_PROPERTIES = { "Vector2Scale", "Deadzone" }

-- Variables --
local ActiveFlight: GlideTypesHelper.Flight? = nil
local WindowFocused = true

-- Tables --
const Cleanup = Janitor.new()
const RingRewardCleanup = Janitor.new()
const ActiveSpeedLines = SpeedLines.mount(PlayerGui)
const ActiveFlightAudio = FlightAudio.mount()
const RideCameraState: GlideTypesHelper.CameraRideState = {
	slideCamera = nil,
	cameraTypeBeforeRide = nil,
}
const FinishedSessions: { [Instance]: boolean } = setmetatable({}, { __mode = "k" }) :: any
const FinishedReported: { [Instance]: boolean } = setmetatable({}, { __mode = "k" }) :: any

const LeftCameraBinding = RightCameraBinding:Clone()
LeftCameraBinding.Name = "GlideLeftStickCamera"
LeftCameraBinding.KeyCode = Enum.KeyCode.Thumbstick1

local InputEnv: GlideInputHelper.InputEnvironment

-- Local Functions --
const function RestoreTouchMovement()
	if InputEnv.touchMovementSuppressed then
		InputEnv.touchMovementSuppressed = false
		ControlModule:UpdateActiveControlModuleEnabled()
	end
end

const function RestoreCameraInput()
	if InputEnv.cameraContextEnabledBeforeSlide ~= nil then
		CameraContext.Enabled = InputEnv.cameraContextEnabledBeforeSlide
		InputEnv.cameraContextEnabledBeforeSlide = nil
	end
end

const function UnlockPointer()
	if InputEnv.pointerLocked then
		InputEnv.pointerLocked = false
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		UserInputService.MouseIconEnabled = true
	end
end

const function CanSteer(): boolean
	return WindowFocused
		and not GuiService.MenuIsOpen
		and not GamepadService.GamepadCursorEnabled
		and PlayerGui:GetAttribute("ControllerUiActive") ~= true
		and GuiService.SelectedObject == nil
		and UserInputService:GetFocusedTextBox() == nil
end

InputEnv = {
	cameraModule = CameraModule,
	controlModule = ControlModule,
	cameraContext = CameraContext,
	cameraRotationAction = CameraRotationAction,
	leftCameraBinding = LeftCameraBinding,
	rideCameraState = RideCameraState,
	speedLines = ActiveSpeedLines,
	flightAudio = ActiveFlightAudio,
	ringRewardCleanup = RingRewardCleanup,
	finishedSessions = FinishedSessions,
	finishedReported = FinishedReported,
	pointerLocked = false,
	cameraContextEnabledBeforeSlide = nil,
	touchMovementSuppressed = false,
	canSteer = CanSteer,
	unlockPointer = UnlockPointer,
	restoreCameraInput = RestoreCameraInput,
	restoreTouchMovement = RestoreTouchMovement,
}

const function StopCurrentFlight(Reason: string?)
	UnlockPointer()
	if not ActiveFlight then
		return
	end
	const Stopping = ActiveFlight
	ActiveFlight = nil
	GlideSessionHelper.StopFlight(
		Stopping,
		Reason,
		RideCameraState,
		CameraModule,
		ActiveFlightAudio,
		ActiveSpeedLines,
		FinishedSessions
	)
end

-- ============================================================================
-- 1. RENDER STEPS, SIMULATION LOOPS & LIFECYCLE BINDINGS
-- ============================================================================

const UnmountRings = GlideRingHelper.MountWatcher()
const UnmountCameraGround = GlideCameraViewHelper.MountCameraGround()

const FocusLostConn = UserInputService.WindowFocusReleased:Connect(function()
	WindowFocused = false
	if RunTrace.enabled() then
		RunTrace.write(LocalPlayer, "input.focus_lost")
	end
	LeftCameraBinding.Parent = nil
	UnlockPointer()
end)

const FocusGainedConn = UserInputService.WindowFocused:Connect(function()
	WindowFocused = true
	if RunTrace.enabled() then
		RunTrace.write(LocalPlayer, "input.focus_gained")
	end
end)

RunService:BindToRenderStep("GlideCameraHandoff", Enum.RenderPriority.Camera.Value + 1, function(DeltaTime: number)
	GlideCameraViewHelper.StepCameraHandoff(RideCameraState, ActiveFlight, DeltaTime)
end)

RunService:BindToRenderStep("GlideInput", Enum.RenderPriority.Input.Value + 1, function(DeltaTime: number)
	ActiveFlight = GlideInputHelper.StepGlideInput(InputEnv, ActiveFlight, DeltaTime)
end)

RunService:BindToRenderStep("GlideCameraInput", Enum.RenderPriority.Camera.Value - 1, function(DeltaTime: number)
	GlideInputHelper.StepGlideCameraInput(InputEnv, ActiveFlight, DeltaTime)
end)

const PreSimConn = RunService.PreSimulation:Connect(function(DeltaTime: number)
	GlidePhysicsHelper.StepPreSimulation(
		ActiveFlight,
		DeltaTime,
		CanSteer(),
		InputEnv.pointerLocked,
		ActiveSpeedLines,
		StopCurrentFlight
	)
end)

Cleanup:Add(LeftCameraBinding)
for _, PropertyName: string in SYNCED_BINDING_PROPERTIES do
	Cleanup:Add(RightCameraBinding:GetPropertyChangedSignal(PropertyName):Connect(function()
		const LeftRecord = LeftCameraBinding :: { [string]: any }
		const RightRecord = RightCameraBinding :: { [string]: any }
		LeftRecord[PropertyName] = RightRecord[PropertyName]
	end))
end

Cleanup:Add(RunService.PostSimulation:Connect(function(DeltaTime: number)
	const Current = ActiveFlight
	if
		Current
		and Current.root.Parent == Current.character
		and not Current.root.Anchored
		and Current.session.Parent == Current.root
		and Current.humanoid.Health > 0
	then
		GlideContactHelper.PredictSpring(Current, DeltaTime)
		GlideContactHelper.ResolveLanding(Current)
	end
end))

Cleanup:Add(RingRewardCleanup, "Destroy")
Cleanup:Add(function()
	UnmountRings()
	RunService:UnbindFromRenderStep("GlideInput")
	RunService:UnbindFromRenderStep("GlideCameraInput")
	RunService:UnbindFromRenderStep("GlideCameraHandoff")
	UnmountCameraGround()
	FocusLostConn:Disconnect()
	FocusGainedConn:Disconnect()
	PreSimConn:Disconnect()
	StopCurrentFlight("script destroyed")
	ActiveSpeedLines.destroy()
	ActiveFlightAudio.destroy()
	GlideSlideCameraHelper.RestoreRideCamera(RideCameraState)
	RestoreCameraInput()
	RestoreTouchMovement()
end, true)

script.Destroying:Connect(function()
	Cleanup:Destroy()
end)
