--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const UserInputService = game:GetService("UserInputService") :: UserInputService
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const LocalPlayer = Players.LocalPlayer :: Player

-- Libraries --
const GlideMath = require(ReplicatedStorage.Shared.Utilities.Flight.Core.GlideMath)
const RunTrace = require(ReplicatedStorage.Shared.Utilities.Flight.Core.RunTrace)
const FlightAudio = require(script.Parent.FlightAudio)
const GlideSessionHelper = require(script.Parent.GlideSessionHelper)
const GlideSlideCameraHelper = require(script.Parent.GlideSlideCameraHelper)
const GlideTypesHelper = require(script.Parent.GlideTypesHelper)
const SpeedLines = require(script.Parent.SpeedLines)

-- Configs --
const MAX_PITCH = GlideMath.Tuning.MaxPitch

export type InputEnvironment = {
	cameraModule: GlideTypesHelper.CameraModuleRef,
	controlModule: GlideTypesHelper.ControlModule,
	cameraContext: InputContext,
	cameraRotationAction: InputAction,
	leftCameraBinding: InputBinding,
	rideCameraState: GlideTypesHelper.CameraRideState,
	speedLines: SpeedLines.Controller,
	flightAudio: FlightAudio.Controller,
	ringRewardCleanup: any,
	finishedSessions: { [Instance]: boolean },
	finishedReported: { [Instance]: boolean },
	pointerLocked: boolean,
	cameraContextEnabledBeforeSlide: boolean?,
	touchMovementSuppressed: boolean,
	canSteer: () -> boolean,
	unlockPointer: () -> (),
	restoreCameraInput: () -> (),
	restoreTouchMovement: () -> (),
}

-- Tables --
const GlideInputHelper = {}

-- Functions --
-- ============================================================================
-- 1. GLIDE INPUT & CAMERA ROTATION RENDER STEPS
-- ============================================================================

--[=[
	Executes the GlideInput render step: manages touch suppression, flight startup, slide camera, VFX/audio, and mouse lock.
	@param Env InputEnvironment -- Shared client glide input environment.
	@param ActiveFlight GlideTypesHelper.Flight? -- Current client flight state, if running.
	@param DeltaTime number -- Render frame delta time in seconds.
	@return GlideTypesHelper.Flight? -- Updated client flight state.
]=]
function GlideInputHelper.StepGlideInput(
	Env: InputEnvironment,
	ActiveFlight: GlideTypesHelper.Flight?,
	DeltaTime: number
): GlideTypesHelper.Flight?
	const Character = LocalPlayer.Character
	const Root = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
	const HumanoidObj = if Character then Character:FindFirstChildOfClass("Humanoid") else nil
	const SledWeld = if Root then Root:FindFirstChild("SledRiderWeld") else nil
	const GlideSession = if Root then Root:FindFirstChild("GlideSession") else nil
	const WeldConstraintObj = if SledWeld and SledWeld:IsA("WeldConstraint") then SledWeld else nil
	const Sled = if WeldConstraintObj then WeldConstraintObj.Part0 else nil
	const ActiveSled = if Sled and not Sled.Anchored then Sled else nil
	const ValidSession = if GlideSession and GlideSession:IsA("Folder") then GlideSession else nil
	const Riding = Root ~= nil
		and HumanoidObj ~= nil
		and HumanoidObj.Health > 0
		and (SledWeld ~= nil or Root:FindFirstChild("GlideSession") ~= nil)

	const Preference = UserInputService.PreferredInput
	if Riding and Preference == Enum.PreferredInput.Touch then
		const MoveController = Env.controlModule:GetActiveController()
		if MoveController then
			MoveController:Enable(false)
			Env.touchMovementSuppressed = true
		end
	else
		Env.restoreTouchMovement()
	end

	const Sliding = Riding
		and (ActiveSled ~= nil or (LocalPlayer:GetAttribute("UiRunPhase") == "sliding" and not ValidSession))
	const RootPart = if Root and Root:IsA("BasePart") then Root else nil

	if ValidSession and Env.finishedSessions[ValidSession] and not Env.finishedReported[ValidSession] then
		Env.finishedReported[ValidSession] = true
		if RunTrace.enabled() then
			RunTrace.write(LocalPlayer, "glide.client.finished_session_ignored", {
				traceId = ValidSession:GetAttribute("RunTraceId") or false,
				runId = ValidSession:GetAttribute("RunId"),
				session = ValidSession,
				state = RunTrace.snapshot(LocalPlayer, RootPart),
			})
		end
	end

	local NextFlight = ActiveFlight
	if
		not NextFlight
		and Character
		and RootPart
		and RootPart:IsDescendantOf(Workspace)
		and HumanoidObj
		and HumanoidObj.Health > 0
		and ValidSession
		and not SledWeld
		and not Env.finishedSessions[ValidSession]
	then
		NextFlight = GlideSessionHelper.StartFlight(
			Character,
			RootPart,
			HumanoidObj,
			ValidSession,
			Env.rideCameraState,
			Env.cameraModule,
			Env.ringRewardCleanup,
			Env.speedLines
		)
	end

	GlideSlideCameraHelper.UpdateSlideCamera(
		Env.rideCameraState,
		Env.cameraModule,
		NextFlight,
		Character,
		RootPart,
		HumanoidObj,
		ActiveSled,
		WeldConstraintObj ~= nil,
		Sliding == true,
		ValidSession,
		LocalPlayer:GetAttribute("UiRunPhase") == "gliding",
		DeltaTime
	)

	const EffectRoot = if Riding and not (ValidSession and Env.finishedSessions[ValidSession]) then RootPart else nil
	const EffectSpeed = if RootPart then RootPart.AssemblyLinearVelocity.Magnitude else 0
	Env.speedLines.update(DeltaTime, EffectRoot, ActiveSled, NextFlight ~= nil, EffectSpeed)
	Env.flightAudio.update(
		DeltaTime,
		EffectRoot,
		if Sliding then ActiveSled else nil,
		if NextFlight and NextFlight.session == ValidSession then ValidSession else nil,
		EffectSpeed
	)

	if Riding and RunTrace.sample(LocalPlayer, "client.ride") and RunTrace.enabled() then
		const CurrentCamera = Workspace.CurrentCamera
		const ActiveSlideCam = Env.rideCameraState.slideCamera
		RunTrace.write(LocalPlayer, "ride.client.sample", {
			traceId = if ValidSession
				then ValidSession:GetAttribute("RunTraceId") or false
				else if Sled then Sled:GetAttribute("RunTraceId") or false else false,
			runId = if ValidSession
				then ValidSession:GetAttribute("RunId")
				else if Sled then Sled:GetAttribute("RunTraceRunId") else nil,
			sliding = Sliding,
			weldPresent = SledWeld ~= nil,
			session = ValidSession,
			cameraPhase = if ActiveSlideCam then ActiveSlideCam.phase else nil,
			cameraFrame = if CurrentCamera then CurrentCamera.CFrame else nil,
			cameraType = if CurrentCamera then CurrentCamera.CameraType else nil,
			cameraContextEnabled = Env.cameraContext.Enabled,
			canSteer = Env.canSteer(),
			pointerLocked = Env.pointerLocked,
			state = RunTrace.snapshot(LocalPlayer, RootPart),
		})
	end

	const ActiveSlideCam = Env.rideCameraState.slideCamera
	const HandoffPending = ActiveSlideCam ~= nil and ActiveSlideCam.phase == "handoff"
	const HoldingRightClick = Riding
		and Env.cameraContextEnabledBeforeSlide ~= nil
		and UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2)

	if Sliding or HandoffPending or HoldingRightClick then
		if Env.cameraContextEnabledBeforeSlide == nil then
			Env.cameraContextEnabledBeforeSlide = Env.cameraContext.Enabled
		end
		Env.cameraContext.Enabled = false
	else
		Env.restoreCameraInput()
	end

	if not Riding or not Root or not HumanoidObj then
		Env.leftCameraBinding.Parent = nil
		Env.unlockPointer()
		return NextFlight
	end

	const SteeringAllowed = Env.canSteer()
	Env.leftCameraBinding.Parent = if SteeringAllowed and NextFlight ~= nil then Env.cameraRotationAction else nil
	if
		SteeringAllowed
		and Preference == Enum.PreferredInput.KeyboardAndMouse
		and NextFlight
		and Root:FindFirstChild("GlideSession") == NextFlight.session
		and not Root:FindFirstChild("SledRiderWeld")
	then
		Env.pointerLocked = true
		UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter
		UserInputService.MouseIconEnabled = false
	else
		Env.unlockPointer()
	end

	HumanoidObj:Move(Vector3.zero)
	HumanoidObj.Jump = false
	return NextFlight
end

--[=[
	Executes the GlideCameraInput render step: accumulates yaw turns and bounded pitch offsets from CameraRotationAction.
	@param Env InputEnvironment -- Shared client glide input environment.
	@param ActiveFlight GlideTypesHelper.Flight? -- Current client flight state, if running.
	@param DeltaTime number -- Render frame delta time in seconds.
]=]
function GlideInputHelper.StepGlideCameraInput(
	Env: InputEnvironment,
	ActiveFlight: GlideTypesHelper.Flight?,
	DeltaTime: number
)
	if not ActiveFlight or ActiveFlight.session.Parent ~= ActiveFlight.root then
		return
	end
	const CurrentCamera = Workspace.CurrentCamera
	const Preference = UserInputService.PreferredInput
	const CameraInput = Env.cameraRotationAction:GetState()
	if
		not Env.canSteer()
		or typeof(CameraInput) ~= "Vector2"
		or CameraInput.X ~= CameraInput.X
		or CameraInput.Y ~= CameraInput.Y
	then
		return
	end

	local Rotation = CameraInput * DeltaTime
	if Preference == Enum.PreferredInput.Touch and CurrentCamera then
		const Pitch = math.asin(math.clamp(CurrentCamera.CFrame.LookVector.Y, -1, 1))
		if Rotation.Y * Pitch < 0 then
			const Damping = (1 - (2 * math.abs(Pitch) / math.pi) ^ 0.75) * 0.75 + 0.25
			Rotation = Vector2.new(Rotation.X, Rotation.Y * Damping)
		end
	end

	const ActiveSlideCam = Env.rideCameraState.slideCamera
	if ActiveSlideCam and ActiveSlideCam.phase == "glide" and ActiveSlideCam.root == ActiveFlight.root then
		const BaseHeading = ActiveSlideCam.handoffHeading or ActiveSlideCam.downhill
		ActiveSlideCam.handoffHeading = CFrame.Angles(0, -Rotation.X, 0):VectorToWorldSpace(BaseHeading)
		ActiveSlideCam.handoffPitchOffset = math.clamp(
			ActiveSlideCam.handoffPitchOffset - Rotation.Y,
			-MAX_PITCH,
			MAX_PITCH
		)
	end

	ActiveFlight.pendingCameraTurn -= Rotation.X
	ActiveFlight.cameraPitchOffset = math.clamp(ActiveFlight.cameraPitchOffset - Rotation.Y, -MAX_PITCH, MAX_PITCH)
end

return GlideInputHelper
