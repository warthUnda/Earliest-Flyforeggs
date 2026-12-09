--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const LocalPlayer = Players.LocalPlayer :: Player

-- Libraries --
const RunTrace = require(ReplicatedStorage.Shared.Utilities.Flight.Core.RunTrace)
const GlideSlideCameraBeginHelper = require(script.Parent.GlideSlideCameraBeginHelper)
const GlideTypesHelper = require(script.Parent.GlideTypesHelper)
const SlidePresentation = require(script.Parent.SlidePresentation)

-- Tables --
const GlideSlideCameraHandoffHelper = {}

-- Functions --
-- ============================================================================
-- 1. RIDE CAMERA RESTORATION & DETACHED HANDOFF BLENDING
-- ============================================================================

--[=[
	Restores the native Roblox CameraType and clears any active SlideCamera and SlidePresentation state.
	@param RideState GlideTypesHelper.CameraRideState -- Shared ride camera state container.
]=]
function GlideSlideCameraHandoffHelper.RestoreRideCamera(RideState: GlideTypesHelper.CameraRideState)
	SlidePresentation.clear()
	const State = RideState.slideCamera
	if State and RunTrace.enabled() then
		RunTrace.write(LocalPlayer, "camera.ride_restored", {
			traceId = State.traceId or false,
			runId = State.runId,
			phase = State.phase,
			elapsed = State.phaseTime,
			camera = Workspace.CurrentCamera,
		})
	end
	const CurrentCamera = Workspace.CurrentCamera
	if CurrentCamera and RideState.cameraTypeBeforeRide then
		CurrentCamera.CameraType = RideState.cameraTypeBeforeRide
	end
	if State and State.camera and State.camera ~= CurrentCamera and State.cameraType then
		State.camera.CameraType = State.cameraType
	end
	RideState.slideCamera = nil
	RideState.cameraTypeBeforeRide = nil
end

--[=[
	Advances the detached slide-to-glide camera transition once SledRiderWeld releases.
	@param State GlideTypesHelper.SlideCamera -- Active slide camera state.
	@param RideState GlideTypesHelper.CameraRideState -- Shared ride camera state container.
	@param ActiveFlight GlideTypesHelper.Flight? -- Active client flight state, if started.
	@param GlideSession Instance? -- Replicated GlideSession folder, if present.
	@param WeldPresent boolean -- Whether SledRiderWeld is currently mounted.
	@param CurrentCamera Camera? -- Current Workspace camera.
	@param Dt number -- Clamped frame delta time.
]=]
function GlideSlideCameraHandoffHelper.StepDetachedHandoff(
	State: GlideTypesHelper.SlideCamera,
	RideState: GlideTypesHelper.CameraRideState,
	ActiveFlight: GlideTypesHelper.Flight?,
	GlideSession: Instance?,
	WeldPresent: boolean,
	CurrentCamera: Camera?,
	Dt: number
)
	const Downhill = State.downhill
	if GlideSession and CurrentCamera then
		const DisplayOffset = SlidePresentation.offset(State.root)
		const RootPosition = State.root.Position + DisplayOffset
		State.handoffCameraOffset = State.cameraOffset or CFrame.new(RootPosition):ToObjectSpace(CurrentCamera.CFrame)
		State.handoffFocusOffset = State.focusOffset or (CurrentCamera.Focus.Position - RootPosition)

		local NeutralFrame, FocusPos = GlideTypesHelper.NeutralChase(State.root, Downhill, State.glideZoom)
		NeutralFrame += DisplayOffset
		FocusPos += DisplayOffset

		CurrentCamera.CameraType = Enum.CameraType.Custom
		CurrentCamera.CFrame = CFrame.new(CurrentCamera.CFrame.Position) * NeutralFrame.Rotation
		CurrentCamera.Focus = CFrame.new(FocusPos)

		if ActiveFlight and ActiveFlight.root == State.root then
			ActiveFlight.cameraPitchOffset = 0
			ActiveFlight.attitude.targetHeading = math.atan2(-Downhill.X, -Downhill.Z)
			ActiveFlight.pendingCameraTurn = 0
		end
		State.handoffHeading = Downhill
		State.handoffPitchOffset = 0
		State.phase = "glide"
		State.phaseTime = 0

		if RunTrace.enabled() then
			RunTrace.write(LocalPlayer, "camera.handoff.glide", {
				traceId = State.traceId or false,
				runId = State.runId,
				heading = Downhill,
				cameraFrame = CurrentCamera.CFrame,
				targetHeading = if ActiveFlight then ActiveFlight.attitude.targetHeading else nil,
			})
		end
		return
	end

	if State.phase ~= "handoff" then
		State.phase = "handoff"
		State.phaseTime = 0
		if RunTrace.enabled() then
			RunTrace.write(
				LocalPlayer,
				"camera.handoff.waiting_session",
				{ traceId = State.traceId or false, runId = State.runId, weldPresent = WeldPresent }
			)
		end
		const RootPosition = State.root.Position + SlidePresentation.offset(State.root)
		const RootFrame = CFrame.new(RootPosition)
		State.handoffCameraOffset = State.cameraOffset
			or (if CurrentCamera then RootFrame:ToObjectSpace(CurrentCamera.CFrame) else nil)
		State.handoffFocusOffset = State.focusOffset
			or (if CurrentCamera then CurrentCamera.Focus.Position - RootPosition else nil)
	end

	State.phaseTime += Dt
	local NeutralFrame, FocusPos = GlideTypesHelper.NeutralChase(State.root, Downhill, State.glideZoom)
	const DisplayOffset = SlidePresentation.offset(State.root)
	NeutralFrame += DisplayOffset
	FocusPos += DisplayOffset

	const Blend = GlideTypesHelper.SmoothStep(State.phaseTime / 0.5)
	const RootPosition = State.root.Position + DisplayOffset
	const RootFrame = CFrame.new(RootPosition)
	const NeutralOffset = RootFrame:ToObjectSpace(NeutralFrame)
	const NeutralFocusOffset = FocusPos - RootPosition
	const TargetOffset = if State.handoffCameraOffset
		then State.handoffCameraOffset:Lerp(NeutralOffset, Blend)
		else NeutralOffset
	const TargetFocusOffset = if State.handoffFocusOffset
		then State.handoffFocusOffset:Lerp(NeutralFocusOffset, Blend)
		else NeutralFocusOffset

	const TargetPosition = RootPosition + TargetOffset.Position
	const TargetFocus = RootPosition + TargetFocusOffset
	const LowY = math.min(State.start.Position.Y, State.base.Y, State.lip.Y)
	const HighY = math.max(State.start.Position.Y, State.base.Y, State.lip.Y)
	const ClearPosition = GlideSlideCameraBeginHelper.ClearCameraPosition(State, TargetPosition, LowY, HighY, 3, 0)
	GlideSlideCameraBeginHelper.SetCameraPose(
		State,
		CurrentCamera,
		CFrame.lookAt(ClearPosition, TargetFocus, Vector3.yAxis),
		TargetFocus,
		Dt
	)

	if State.phaseTime >= 0.75 then
		if RunTrace.enabled() then
			RunTrace.write(LocalPlayer, "camera.handoff.timeout", {
				traceId = State.traceId or false,
				runId = State.runId,
				elapsed = State.phaseTime,
				session = GlideSession,
			})
		end
		GlideSlideCameraHandoffHelper.RestoreRideCamera(RideState)
	end
end

return GlideSlideCameraHandoffHelper
