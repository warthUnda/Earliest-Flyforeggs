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
const GlideMath = require(ReplicatedStorage.Shared.Utilities.Flight.Core.GlideMath)
const RunTrace = require(ReplicatedStorage.Shared.Utilities.Flight.Core.RunTrace)
const GlideSlideCameraBeginHelper = require(script.Parent.GlideSlideCameraBeginHelper)
const GlideSlideCameraHandoffHelper = require(script.Parent.GlideSlideCameraHandoffHelper)
const GlideTypesHelper = require(script.Parent.GlideTypesHelper)
const SlidePresentation = require(script.Parent.SlidePresentation)

-- Configs --
const MAX_FRAME_DT = GlideMath.Tuning.MaxFrame
const GLIDE_VIEW_PITCH = GlideTypesHelper.GLIDE_VIEW_PITCH

-- Tables --
const GlideSlideCameraHelper = {
	RestoreRideCamera = GlideSlideCameraHandoffHelper.RestoreRideCamera,
}

-- Functions --
-- ============================================================================
-- 1. SLIDE CAMERA SLOPE FRAMING & SPATIAL HANDOFF
-- ============================================================================

--[=[
	Updates the scripted ramp slide camera, lip-to-glide spatial handoff, and post-detach transition.
	@param RideState GlideTypesHelper.CameraRideState -- Shared ride camera state container.
	@param CameraMod GlideTypesHelper.CameraModuleRef -- Roblox PlayerModule CameraModule reference.
	@param ActiveFlight GlideTypesHelper.Flight? -- Active client flight state, if started.
	@param Character Model? -- Local player's character model.
	@param Root BasePart? -- Rider HumanoidRootPart.
	@param HumanoidObj Humanoid? -- Rider Humanoid.
	@param Sled BasePart? -- Active unanchored sled root part.
	@param WeldPresent boolean -- Whether SledRiderWeld exists.
	@param Sliding boolean -- Whether the player is in the sliding phase.
	@param GlideSession Instance? -- Active GlideSession folder, if present.
	@param Gliding boolean -- Whether UiRunPhase is "gliding".
	@param DeltaTime number -- Render frame delta time in seconds.
]=]
function GlideSlideCameraHelper.UpdateSlideCamera(
	RideState: GlideTypesHelper.CameraRideState,
	CameraMod: GlideTypesHelper.CameraModuleRef,
	ActiveFlight: GlideTypesHelper.Flight?,
	Character: Model?,
	Root: BasePart?,
	HumanoidObj: Humanoid?,
	Sled: BasePart?,
	WeldPresent: boolean,
	Sliding: boolean,
	GlideSession: Instance?,
	Gliding: boolean,
	DeltaTime: number
)
	local State = RideState.slideCamera
	if State then
		const RunPhase = LocalPlayer:GetAttribute("UiRunPhase")
		const InvalidSession = Character ~= State.character
			or Root ~= State.root
			or not HumanoidObj
			or HumanoidObj.Health <= 0
			or (WeldPresent and not Sliding)
			or (not WeldPresent and not GlideSession and RunPhase ~= "sliding" and RunPhase ~= "gliding")
		if InvalidSession then
			GlideSlideCameraHandoffHelper.RestoreRideCamera(RideState)
			State = nil
		end
	end
	if State and State.phase == "slope" and WeldPresent and Sled and State.sled ~= Sled then
		GlideSlideCameraHandoffHelper.RestoreRideCamera(RideState)
		State = nil
	end
	if not State and Sliding and Character and Root and Sled then
		State = GlideSlideCameraBeginHelper.BeginSlideCamera(Character, Root, Sled, CameraMod)
		if State then
			RideState.slideCamera = State
		end
	end
	if not State then
		return
	end

	SlidePresentation.update(State.root, State.sled, WeldPresent, DeltaTime, State.ray, State.downhill)
	const PreviousTraceId = State.traceId
	State.traceId = State.traceId or GlideTypesHelper.NumberAttribute(State.sled, "RunTraceId")
	State.runId = State.runId or GlideTypesHelper.NumberAttribute(State.sled, "RunTraceRunId")
	if PreviousTraceId == nil and State.traceId ~= nil and RunTrace.enabled() then
		RunTrace.write(
			LocalPlayer,
			"camera.identity_observed",
			{ traceId = State.traceId, runId = State.runId, sled = State.sled }
		)
	end

	const Dt = math.clamp(DeltaTime, 0, MAX_FRAME_DT)
	const CurrentCamera = Workspace.CurrentCamera
	GlideSlideCameraBeginHelper.AdoptCurrentCamera(State, RideState, CurrentCamera)

	if State.phase == "glide" then
		if not GlideSession then
			GlideSlideCameraHandoffHelper.RestoreRideCamera(RideState)
		elseif CurrentCamera then
			const Heading = State.handoffHeading or State.downhill
			const Pitch = GLIDE_VIEW_PITCH + State.handoffPitchOffset
			const Look = Heading * math.cos(Pitch) + Vector3.yAxis * math.sin(Pitch)
			CurrentCamera.CFrame = CFrame.lookAt(CurrentCamera.CFrame.Position, CurrentCamera.CFrame.Position + Look, Vector3.yAxis)
			CurrentCamera.Focus = CFrame.new(State.root.Position + Look * 24)
		end
		return
	end

	if not State.ramp:IsDescendantOf(Workspace) or not State.start:IsDescendantOf(Workspace) then
		GlideSlideCameraHandoffHelper.RestoreRideCamera(RideState)
		return
	end
	if not WeldPresent then
		GlideSlideCameraHandoffHelper.StepDetachedHandoff(
			State,
			RideState,
			ActiveFlight,
			GlideSession,
			WeldPresent,
			CurrentCamera,
			Dt
		)
		return
	end

	if State.phase == "handoff" then
		State.phase, State.phaseTime = "slope", 0
		if RunTrace.enabled() then
			RunTrace.write(
				LocalPlayer,
				"camera.handoff.returned_to_slope",
				{ traceId = State.traceId or false, runId = State.runId }
			)
		end
		State.handoffCameraOffset, State.handoffFocusOffset = nil, nil
	end

	const Downhill = State.downhill
	const StartAlong = State.start.Position:Dot(Downhill)
	const BaseAlong = State.base:Dot(Downhill)
	const LipAlong = State.lip:Dot(Downhill)
	if BaseAlong <= StartAlong or LipAlong <= BaseAlong then
		GlideSlideCameraHandoffHelper.RestoreRideCamera(RideState)
		return
	end

	const DisplayOffset = SlidePresentation.offset(State.root)
	const SledPosition = State.sled.Position + DisplayOffset
	const Along = SledPosition:Dot(Downhill)
	const BaseProgress = math.clamp((Along - StartAlong) / (BaseAlong - StartAlong), 0, 1)
	const ShortSlope = BaseAlong - StartAlong < 80

	State.sledLift = State.sledLift or GlideTypesHelper.NumberAttribute(State.sled, "SlideCameraLift")
	const SledLift = State.sledLift or 0
	const BottomEase = GlideTypesHelper.SmoothStep(if ShortSlope then BaseProgress else (BaseProgress - 0.46) / 0.54)
	const TotalRun = LipAlong - StartAlong
	const SubjectPosition = if ShortSlope then State.root.Position + DisplayOffset else SledPosition

	local Back = (if ShortSlope then 9 else math.clamp(TotalRun * 0.02, 7, 10))
		+ (if ShortSlope then 4 else math.clamp(TotalRun * 0.055, 6, 24)) * BottomEase
	Back += SledLift * 0.5
	const StartHeight = if ShortSlope then 9 else math.clamp(TotalRun * 0.025, 6, 14)
	const Height = StartHeight + (3 - StartHeight) * BottomEase
	local CameraPosition = SubjectPosition - Downhill * Back + Vector3.yAxis * Height

	const Remaining = math.max(LipAlong - Along, 0)
	const LookAhead = math.clamp(Remaining * 0.58, 24, 112)
	local Focus = SubjectPosition + Downhill * LookAhead
	const FocusFraction = math.clamp(LookAhead / math.max(Remaining, 0.001), 0, 1)
	Focus = Vector3.new(Focus.X, SubjectPosition.Y + (State.lip.Y - SubjectPosition.Y) * FocusFraction, Focus.Z)

	const Lead = math.min(25, (BaseAlong - StartAlong) * 0.2)
	const AfterBase = GlideTypesHelper.SmoothStep((Along - BaseAlong + Lead) / (LipAlong - BaseAlong + Lead))
	const BaseTop = State.base.Y
	const Rise = math.clamp((State.lip.Y - BaseTop) * 0.15, 6, 16)
	local UpTarget = CameraPosition + Downhill * 48 + Vector3.yAxis * 2
	UpTarget = Vector3.new(
		UpTarget.X,
		math.min(math.max(BaseTop + Rise, CameraPosition.Y + 8), BaseTop + 20),
		UpTarget.Z
	)
	Focus = Focus:Lerp(UpTarget, AfterBase)

	const Lift = Vector3.yAxis * (SledLift * 2)
	CameraPosition += Lift
	Focus += Lift
	if Gliding then
		State.glidePhaseTime = (State.glidePhaseTime or 0) + Dt
	end

	local NeutralFrame, NeutralFocus = GlideTypesHelper.NeutralChase(State.root, Downhill, State.glideZoom)
	NeutralFrame += DisplayOffset
	NeutralFocus += DisplayOffset

	const ZoomStart = State.sled:GetAttribute("SlideCameraZoomStart")
	const ZoomEnd = State.sled:GetAttribute("SlideCameraZoomEnd")
	const SpatialHandoff = if type(ZoomStart) == "number" and type(ZoomEnd) == "number" and ZoomEnd > ZoomStart
		then GlideTypesHelper.SmoothStep((Along - ZoomStart) / (ZoomEnd - ZoomStart))
		else 0
	const GlideTimeHandoff = if State.glidePhaseTime then GlideTypesHelper.SmoothStep(State.glidePhaseTime / 0.5) else 0
	const Handoff = math.max(SpatialHandoff, GlideTimeHandoff)

	CameraPosition = CameraPosition:Lerp(NeutralFrame.Position, Handoff)
	Focus = Focus:Lerp(NeutralFocus, Handoff)

	const LowY = math.min(CameraPosition.Y, State.start.Position.Y, State.base.Y, State.lip.Y)
	const HighY = math.max(CameraPosition.Y, State.start.Position.Y, State.base.Y, State.lip.Y)
	CameraPosition = GlideSlideCameraBeginHelper.ClearCameraPosition(
		State,
		CameraPosition,
		LowY,
		HighY,
		if ShortSlope then 8 else 3,
		if ShortSlope then 1.5 else 0
	)

	const Target = CFrame.lookAt(CameraPosition, Focus, Vector3.yAxis)
	if ShortSlope and not State.framed and CurrentCamera then
		const RootPosition = State.root.Position + DisplayOffset
		State.cameraOffset = CFrame.new(RootPosition):ToObjectSpace(Target)
		State.focusOffset = Focus - RootPosition
	end
	State.framed = true
	GlideSlideCameraBeginHelper.SetCameraPose(State, CurrentCamera, Target, Focus, Dt)

	if ShortSlope and CurrentCamera then
		const SafePosition = GlideSlideCameraBeginHelper.ClearCameraPosition(
			State,
			CurrentCamera.CFrame.Position,
			LowY,
			HighY,
			5,
			1.5
		)
		if SafePosition.Y > CurrentCamera.CFrame.Position.Y then
			CurrentCamera.CFrame = CFrame.lookAt(SafePosition, CurrentCamera.Focus.Position, Vector3.yAxis)
			State.cameraOffset = CFrame.new(State.root.Position):ToObjectSpace(CurrentCamera.CFrame)
		end
	end
end

return GlideSlideCameraHelper
