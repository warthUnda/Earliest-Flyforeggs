--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService
const UserInputService = game:GetService("UserInputService") :: UserInputService
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const LocalPlayer = Players.LocalPlayer :: Player

-- Libraries --
const GlideMath = require(ReplicatedStorage.Shared.Utilities.Flight.Core.GlideMath)
const RunTrace = require(ReplicatedStorage.Shared.Utilities.Flight.Core.RunTrace)
const CameraGround = require(script.Parent.Parent.Core.CameraGround)
const GlideSlideCameraHelper = require(script.Parent.GlideSlideCameraHelper)
const GlideTypesHelper = require(script.Parent.GlideTypesHelper)
const SlidePresentation = require(script.Parent.SlidePresentation)

-- Configs --
const GLIDE_VIEW_PITCH = GlideTypesHelper.GLIDE_VIEW_PITCH
const MAX_FRAME_DT = GlideMath.Tuning.MaxFrame

-- Local Functions --
const function AlignGlideView(
	TargetCamera: Camera,
	Heading: Vector3,
	Pitch: number,
	Parameters: RaycastParams
)
	const Look = Heading * math.cos(Pitch) + Vector3.yAxis * math.sin(Pitch)
	if TargetCamera.CFrame.LookVector:Dot(Look) >= 1 - 0.000001 then
		return
	end
	const Focus = TargetCamera.Focus.Position
	const Distance = (TargetCamera.CFrame.Position - Focus).Magnitude
	local Position = Focus - Look * Distance
	const Hit = Workspace:Raycast(Focus, Position - Focus, Parameters)
	if Hit then
		Position = Focus - Look * math.max(Hit.Distance - 0.5, 0)
	end
	TargetCamera.CFrame = CFrame.lookAt(Position, Position + Look, Vector3.yAxis)
end

const function SteeringView(CurrentFlight: GlideTypesHelper.Flight, Heading: Vector3, Pitch: number): (Vector3, number)
	local ResolvedHeading = Heading
	if UserInputService.PreferredInput == Enum.PreferredInput.Touch then
		const Angle = CurrentFlight.attitude.targetHeading + CurrentFlight.pendingCameraTurn
		ResolvedHeading = Vector3.new(-math.sin(Angle), 0, -math.cos(Angle))
	end
	return ResolvedHeading, GLIDE_VIEW_PITCH + Pitch
end

-- Tables --
const GlideCameraViewHelper = {}

-- Functions --
-- ============================================================================
-- 1. POST-CAMERA GLIDE ALIGNMENT & GROUND FLOOR RECOVERY
-- ============================================================================

--[=[
	Executes the post-Camera render step blending slide handoff poses into bounded glide steering views.
	@param RideState GlideTypesHelper.CameraRideState -- Shared ride camera state container.
	@param ActiveFlight GlideTypesHelper.Flight? -- Active client flight state, if running.
	@param DeltaTime number -- Render frame delta time in seconds.
]=]
function GlideCameraViewHelper.StepCameraHandoff(
	RideState: GlideTypesHelper.CameraRideState,
	ActiveFlight: GlideTypesHelper.Flight?,
	DeltaTime: number
)
	const CurrentCamera = Workspace.CurrentCamera
	const State = RideState.slideCamera
	if not State or State.phase ~= "glide" then
		if
			ActiveFlight
			and ActiveFlight.session.Parent == ActiveFlight.root
			and CurrentCamera
			and CurrentCamera.CameraType == Enum.CameraType.Custom
		then
			const Heading = GlideTypesHelper.HorizontalUnit(CurrentCamera.CFrame.LookVector)
			if Heading then
				const ViewHeading, Pitch = SteeringView(ActiveFlight, Heading, ActiveFlight.cameraPitchOffset)
				AlignGlideView(CurrentCamera, ViewHeading, Pitch, ActiveFlight.viewRay)
			end
		end
		return
	end

	if
		not CurrentCamera
		or CurrentCamera ~= State.camera
		or not State.handoffCameraOffset
		or not State.handoffFocusOffset
	then
		GlideSlideCameraHelper.RestoreRideCamera(RideState)
		return
	end

	local Heading = State.handoffHeading or State.downhill
	local Pitch = GLIDE_VIEW_PITCH + State.handoffPitchOffset
	if ActiveFlight and ActiveFlight.root == State.root then
		Heading, Pitch = SteeringView(ActiveFlight, Heading, State.handoffPitchOffset)
		State.handoffHeading = Heading
	end

	const DisplayOffset = SlidePresentation.offset(State.root)
	CurrentCamera.CFrame += DisplayOffset
	CurrentCamera.Focus += DisplayOffset
	AlignGlideView(CurrentCamera, Heading, Pitch, State.viewRay)

	State.phaseTime += math.clamp(DeltaTime, 0, MAX_FRAME_DT)
	const Blend = GlideTypesHelper.SmoothStep(State.phaseTime / 0.45)
	const RootPosition = State.root.Position + DisplayOffset
	const ScriptedPose = CFrame.new(RootPosition) * State.handoffCameraOffset
	const ScriptedFocus = RootPosition + State.handoffFocusOffset

	CurrentCamera.CFrame = ScriptedPose:Lerp(CurrentCamera.CFrame, Blend)
	CurrentCamera.Focus = CFrame.new(ScriptedFocus:Lerp(CurrentCamera.Focus.Position, Blend))
	if Blend >= 1 then
		if RunTrace.enabled() then
			RunTrace.write(LocalPlayer, "camera.handoff.complete", {
				traceId = State.traceId or false,
				runId = State.runId,
				elapsed = State.phaseTime,
				cameraFrame = CurrentCamera.CFrame,
			})
		end
		GlideSlideCameraHelper.RestoreRideCamera(RideState)
	end
end

--[=[
	Mounts the dynamic Workspace ground filter and binds the CameraGround render step.
	@return () -> () -- Teardown callback unbinding CameraGround and disconnecting Workspace watchers.
]=]
function GlideCameraViewHelper.MountCameraGround(): () -> ()
	const CameraGroundParams = RaycastParams.new()
	CameraGroundParams.FilterType = Enum.RaycastFilterType.Include
	CameraGroundParams.RespectCanCollide = true

	const CameraGroundRoots = {} :: { [Instance]: boolean? }
	const CameraGroundStations = {} :: { [Instance]: { RBXScriptConnection } }

	const function RefreshFilter()
		const Roots = {} :: { Instance }
		const Excluded = {} :: { Instance }
		for RootInst: Instance in CameraGroundRoots do
			table.insert(Roots, RootInst)
		end
		for StationInst: Instance in CameraGroundStations do
			for _, Child: Instance in StationInst:GetChildren() do
				table.insert(Excluded, Child)
			end
		end
		CameraGroundParams.FilterDescendantsInstances = Roots
		CameraGroundParams.ExcludeInstances = Excluded
	end

	const function UpdateGroundRoot(Candidate: Instance, Added: boolean)
		const IsGroundRoot = Candidate == Workspace.Terrain
			or Candidate.Name == "Baseplates"
			or Candidate.Name == "Props"
			or Candidate.Name:match("^PlayerPlate[1-6]$") ~= nil
			or Candidate.Name:match("^MegaRamp[1-6]$") ~= nil
		if not IsGroundRoot then
			return
		end

		CameraGroundRoots[Candidate] = if Added then true else nil
		const ExistingConnections = CameraGroundStations[Candidate]
		if ExistingConnections then
			for _, Connection: RBXScriptConnection in ExistingConnections do
				Connection:Disconnect()
			end
			CameraGroundStations[Candidate] = nil
		end
		if Added and Candidate.Name:match("^PlayerPlate[1-6]$") then
			CameraGroundStations[Candidate] = {
				Candidate.ChildAdded:Connect(RefreshFilter),
				Candidate.ChildRemoved:Connect(RefreshFilter),
			}
		end
		RefreshFilter()
	end

	const AddedConn = Workspace.ChildAdded:Connect(function(Child: Instance)
		UpdateGroundRoot(Child, true)
	end)
	const RemovedConn = Workspace.ChildRemoved:Connect(function(Child: Instance)
		UpdateGroundRoot(Child, false)
	end)
	for _, Child: Instance in Workspace:GetChildren() do
		UpdateGroundRoot(Child, true)
	end

	RunService:BindToRenderStep("CameraGround", Enum.RenderPriority.Last.Value + 3, function()
		const CurrentCamera = Workspace.CurrentCamera
		if not CurrentCamera then
			return
		end
		const HalfDiagonalRad = math.rad(CurrentCamera.DiagonalFieldOfView / 2)
		const Radius = math.max(0.75, math.abs(CurrentCamera.NearPlaneZ) / math.cos(HalfDiagonalRad) + 0.2)
		CurrentCamera.CFrame = CameraGround.resolve(
			CurrentCamera.CFrame,
			CurrentCamera.Focus.Position,
			Radius,
			CameraGroundParams
		)
	end)

	return function()
		RunService:UnbindFromRenderStep("CameraGround")
		AddedConn:Disconnect()
		RemovedConn:Disconnect()
		for _, Connections: { RBXScriptConnection } in CameraGroundStations do
			for _, StationConn: RBXScriptConnection in Connections do
				StationConn:Disconnect()
			end
		end
		table.clear(CameraGroundStations)
		table.clear(CameraGroundRoots)
	end
end

return GlideCameraViewHelper
