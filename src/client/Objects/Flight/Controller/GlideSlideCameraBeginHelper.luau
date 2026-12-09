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
const GlideTypesHelper = require(script.Parent.GlideTypesHelper)
const SlidePresentation = require(script.Parent.SlidePresentation)

-- Configs --
const GLIDE_MIN_ZOOM = GlideTypesHelper.GLIDE_MIN_ZOOM
const SAILPLANE_MIN_ZOOM = GlideTypesHelper.SAILPLANE_MIN_ZOOM

-- Variables --
local CameraRejectedSled: BasePart? = nil
local CameraRejectedReason: string? = nil

-- Local Functions --
const function RejectSlideCamera(Sled: BasePart, Reason: string, Fields: any?)
	if CameraRejectedSled == Sled and CameraRejectedReason == Reason then
		return
	end
	CameraRejectedSled = Sled
	CameraRejectedReason = Reason
	if RunTrace.enabled() then
		RunTrace.write(LocalPlayer, "camera.slide_rejected", {
			traceId = Sled:GetAttribute("RunTraceId") or false,
			runId = Sled:GetAttribute("RunTraceRunId"),
			sled = Sled,
			reason = Reason,
			details = Fields,
		})
	end
end

-- Tables --
const GlideSlideCameraBeginHelper = {}

-- Functions --
-- ============================================================================
-- 1. SLIDE CAMERA INITIALIZATION & SURFACE CLEARANCE
-- ============================================================================

--[=[
	Smoothly interpolates the Scriptable slide camera pose in rider-relative space.
	@param State GlideTypesHelper.SlideCamera -- Active slide camera state.
	@param TargetCamera Camera? -- Current Workspace camera.
	@param TargetFrame CFrame -- Desired world camera CFrame.
	@param Focus Vector3 -- Desired world camera focus point.
	@param Dt number -- Clamped frame delta time.
]=]
function GlideSlideCameraBeginHelper.SetCameraPose(
	State: GlideTypesHelper.SlideCamera,
	TargetCamera: Camera?,
	TargetFrame: CFrame,
	Focus: Vector3,
	Dt: number
)
	if not TargetCamera then
		return
	end
	TargetCamera.CameraType = Enum.CameraType.Scriptable
	const RootPosition = State.root.Position + SlidePresentation.offset(State.root)
	const RootFrame = CFrame.new(RootPosition)
	const Alpha = 1 - math.exp(-22 * Dt)
	const CurrentCamOffset = State.cameraOffset or RootFrame:ToObjectSpace(TargetCamera.CFrame)
	const CameraOffset = CurrentCamOffset:Lerp(RootFrame:ToObjectSpace(TargetFrame), Alpha)
	const CurrentFocusOffset = State.focusOffset or (TargetCamera.Focus.Position - RootPosition)
	const FocusOffset = CurrentFocusOffset:Lerp(Focus - RootPosition, Alpha)

	State.cameraOffset = CameraOffset
	State.focusOffset = FocusOffset
	TargetCamera.CFrame = RootFrame * CameraOffset
	TargetCamera.Focus = CFrame.new(RootPosition + FocusOffset)
end

--[=[
	Lifts a candidate slide camera position above ramp and start-platform surfaces.
	@param State GlideTypesHelper.SlideCamera -- Active slide camera state.
	@param Position Vector3 -- Candidate camera world position.
	@param LowY number -- Minimum ramp bound Y.
	@param HighY number -- Maximum ramp bound Y.
	@param Clearance number -- Required vertical clearance above surface.
	@param SampleSpacing number -- Optional downhill neighbor probe spacing for short union slopes.
	@return Vector3 -- Surface-cleared camera position.
]=]
function GlideSlideCameraBeginHelper.ClearCameraPosition(
	State: GlideTypesHelper.SlideCamera,
	Position: Vector3,
	LowY: number,
	HighY: number,
	Clearance: number,
	SampleSpacing: number
): Vector3
	const Top = math.max(Position.Y, HighY) + 64
	const Origin = Vector3.new(Position.X, Top, Position.Z)
	const Direction = Vector3.new(0, math.min(Position.Y, LowY) - Top - 64, 0)
	const Hit = Workspace:Raycast(Origin, Direction, State.ray)
	local SurfaceY = if Hit then Hit.Position.Y else -math.huge

	if SampleSpacing > 0 then
		for Side = -1, 1, 2 do
			const NeighborHit = Workspace:Raycast(Origin + State.downhill * (SampleSpacing * Side), Direction, State.ray)
			if NeighborHit then
				SurfaceY = math.max(SurfaceY, NeighborHit.Position.Y)
			end
		end
	end

	if SurfaceY > -math.huge then
		return Vector3.new(Position.X, math.max(Position.Y, SurfaceY + Clearance), Position.Z)
	end
	return Position
end

--[=[
	Adopts Workspace.CurrentCamera into the slide camera state when the active camera instance changes.
	@param State GlideTypesHelper.SlideCamera -- Active slide camera state.
	@param RideState GlideTypesHelper.CameraRideState -- Shared ride camera state container.
	@param CurrentCamera Camera? -- Current Workspace camera.
]=]
function GlideSlideCameraBeginHelper.AdoptCurrentCamera(
	State: GlideTypesHelper.SlideCamera,
	RideState: GlideTypesHelper.CameraRideState,
	CurrentCamera: Camera?
)
	if State.camera == CurrentCamera then
		return
	end
	if State.camera and State.cameraType then
		State.camera.CameraType = State.cameraType
	end
	State.camera = CurrentCamera
	State.cameraType = nil
	if not CurrentCamera then
		return
	end

	State.framed = false
	local OriginalType = CurrentCamera.CameraType
	if OriginalType == Enum.CameraType.Scriptable and RideState.cameraTypeBeforeRide then
		OriginalType = RideState.cameraTypeBeforeRide
	end
	State.cameraType = OriginalType
	RideState.cameraTypeBeforeRide = OriginalType

	const RootPosition = State.root.Position + SlidePresentation.offset(State.root)
	const RootFrame = CFrame.new(RootPosition)
	State.cameraOffset = RootFrame:ToObjectSpace(CurrentCamera.CFrame)
	State.focusOffset = CurrentCamera.Focus.Position - RootPosition
	if State.phase == "handoff" or State.phase == "glide" then
		State.handoffCameraOffset = State.cameraOffset
		State.handoffFocusOffset = State.focusOffset
	end
end

--[=[
	Validates ramp geometry and initializes a SlideCamera state for an active sled run.
	@param Character Model -- Local player's character model.
	@param Root BasePart -- Rider HumanoidRootPart.
	@param Sled BasePart -- Mounted sled root part.
	@param CameraMod GlideTypesHelper.CameraModuleRef -- Roblox PlayerModule CameraModule reference.
	@return GlideTypesHelper.SlideCamera? -- Initialized slide camera state or nil when geometry is invalid.
]=]
function GlideSlideCameraBeginHelper.BeginSlideCamera(
	Character: Model,
	Root: BasePart,
	Sled: BasePart,
	CameraMod: GlideTypesHelper.CameraModuleRef
): GlideTypesHelper.SlideCamera?
	const Spawned = Sled.Parent
	const Ramp = if Spawned then Spawned.Parent else nil
	const Generated = if Ramp then Ramp:FindFirstChild("Generated", true) else nil
	const Geometry = if Generated then Generated:FindFirstChild("MegaRamp", true) else nil
	const StartPlatform = if Ramp then GlideTypesHelper.FindPart(Ramp, "StartPlatform") else nil
	const BasePartInst = if Geometry then GlideTypesHelper.FindPart(Geometry, "base") else nil
	const LipPartInst = if Geometry then GlideTypesHelper.FindPart(Geometry, "lip") else nil
	const BasePos = if BasePartInst then BasePartInst.Position else Sled:GetAttribute("SlideCameraBase")
	const LipPos = if LipPartInst then LipPartInst.Position else Sled:GetAttribute("SlideCameraLip")

	if not Ramp or not Geometry or not StartPlatform or typeof(BasePos) ~= "Vector3" or typeof(LipPos) ~= "Vector3" then
		const Reason = `ramp={tostring(Ramp)} geometry={tostring(Geometry)} start={tostring(StartPlatform)} base={typeof(BasePos)} lip={typeof(LipPos)}`
		RejectSlideCamera(Sled, Reason, { base = BasePos, lip = LipPos })
		return nil
	end

	const Downhill = GlideTypesHelper.HorizontalUnit(-Sled.CFrame.LookVector)
	if not Downhill then
		RejectSlideCamera(Sled, "degenerate downhill direction", { frame = Sled.CFrame })
		return nil
	end

	const StartAlong = StartPlatform.Position:Dot(Downhill)
	const BaseAlong = BasePos:Dot(Downhill)
	const LipAlong = LipPos:Dot(Downhill)
	if BaseAlong <= StartAlong or LipAlong <= BaseAlong then
		RejectSlideCamera(
			Sled,
			"invalid projected ramp order",
			{ start = StartAlong, base = BaseAlong, lip = LipAlong }
		)
		return nil
	end

	const RayParams = RaycastParams.new()
	RayParams.FilterType = Enum.RaycastFilterType.Include
	RayParams.FilterDescendantsInstances = { Geometry, StartPlatform }
	RayParams.RespectCanCollide = true

	const ViewRay = RaycastParams.new()
	ViewRay.FilterType = Enum.RaycastFilterType.Exclude
	ViewRay.FilterDescendantsInstances = { Character, Sled }
	ViewRay.RespectCanCollide = true

	const CameraController = CameraMod.activeCameraController
	CameraRejectedSled = nil
	CameraRejectedReason = nil

	if RunTrace.enabled() then
		RunTrace.write(LocalPlayer, "camera.slide_started", {
			sled = Sled,
			downhill = Downhill,
			base = BasePos,
			lip = LipPos,
			traceId = Sled:GetAttribute("RunTraceId") or false,
			runId = Sled:GetAttribute("RunTraceRunId"),
		})
	end

	return {
		traceId = GlideTypesHelper.NumberAttribute(Sled, "RunTraceId"),
		runId = GlideTypesHelper.NumberAttribute(Sled, "RunTraceRunId"),
		character = Character,
		root = Root,
		sled = Sled,
		ramp = Ramp,
		geometry = Geometry,
		framed = false,
		start = StartPlatform,
		base = BasePos,
		lip = LipPos,
		downhill = Downhill,
		phase = "slope",
		phaseTime = 0,
		handoffCameraOffset = nil,
		handoffFocusOffset = nil,
		handoffHeading = nil,
		handoffPitchOffset = 0,
		glidePhaseTime = nil,
		camera = nil,
		cameraType = nil,
		ray = RayParams,
		viewRay = ViewRay,
		cameraOffset = nil,
		focusOffset = nil,
		savedZoom = if CameraController then CameraController:GetCameraToSubjectDistance() else nil,
		savedCameraController = CameraController,
		glideZoom = if Sled:GetAttribute("GliderId") == "SailPlane" then SAILPLANE_MIN_ZOOM else GLIDE_MIN_ZOOM,
		sledLift = GlideTypesHelper.NumberAttribute(Sled, "SlideCameraLift"),
	}
end

return GlideSlideCameraBeginHelper
