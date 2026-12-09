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
const RingRollMath = require(ReplicatedStorage.Shared.Utilities.Flight.Core.RingRollMath)
const RingVesselContact = require(ReplicatedStorage.Shared.Utilities.Flight.Core.RingVesselContact)
const RunTrace = require(ReplicatedStorage.Shared.Utilities.Flight.Core.RunTrace)
const FlightAudio = require(script.Parent.FlightAudio)
const GlideRingHelper = require(script.Parent.GlideRingHelper)
const GlideSessionValidationHelper = require(script.Parent.GlideSessionValidationHelper)
const GlideSlideCameraHelper = require(script.Parent.GlideSlideCameraHelper)
const GlideTypesHelper = require(script.Parent.GlideTypesHelper)
const SpeedLines = require(script.Parent.SpeedLines)

-- Configs --
const GLIDE_MIN_ZOOM = GlideTypesHelper.GLIDE_MIN_ZOOM
const SAILPLANE_MIN_ZOOM = GlideTypesHelper.SAILPLANE_MIN_ZOOM

-- Tables --
const GlideSessionHelper = {}

-- Functions --
-- ============================================================================
-- 1. GLIDE SESSION START & TEARDOWN
-- ============================================================================

--[=[
	Tears down an active client flight session, restoring camera zoom, audio, speed lines, and constraints.
	@param Current GlideTypesHelper.Flight? -- Active flight state to stop.
	@param Reason string? -- Diagnostic stop reason for RunTrace.
	@param RideState GlideTypesHelper.CameraRideState -- Shared ride camera state container.
	@param CameraMod GlideTypesHelper.CameraModuleRef -- Roblox PlayerModule CameraModule reference.
	@param ActiveAudio FlightAudio.Controller -- Mounted flight audio controller.
	@param ActiveSpeedLines SpeedLines.Controller -- Mounted speed-lines overlay controller.
	@param Finished { [Instance]: boolean } -- Weak set of completed GlideSession folders.
]=]
function GlideSessionHelper.StopFlight(
	Current: GlideTypesHelper.Flight?,
	Reason: string?,
	RideState: GlideTypesHelper.CameraRideState,
	CameraMod: GlideTypesHelper.CameraModuleRef,
	ActiveAudio: FlightAudio.Controller,
	ActiveSpeedLines: SpeedLines.Controller,
	Finished: { [Instance]: boolean }
)
	if not Current then
		return
	end
	ActiveAudio.reset()
	ActiveSpeedLines.reset()
	RingVesselContact.destroy(Current.ringBody)

	if RunTrace.enabled() then
		RunTrace.write(LocalPlayer, "glide.client.stop", {
			traceId = Current.traceId or false,
			runId = Current.runId,
			reason = Reason or "cleanup",
			age = Current.age,
			session = Current.session,
			state = RunTrace.snapshot(LocalPlayer, Current.root),
		})
	end

	GlideSlideCameraHelper.RestoreRideCamera(RideState)
	if Current.ringBoostReceiptConnection then
		Current.ringBoostReceiptConnection:Disconnect()
		Current.ringBoostReceiptConnection = nil
	end
	LocalPlayer.CameraMinZoomDistance = Current.savedMinZoom
	const CameraController = CameraMod.activeCameraController or Current.savedCameraController
	if CameraController and Current.savedZoom then
		CameraController:SetCameraToSubjectDistance(Current.savedZoom)
	end
	Finished[Current.session] = true
	Current.velocity.Enabled, Current.orientation.Enabled = false, false
end

--[=[
	Validates a server-spawned GlideSession folder and initializes client flight simulation state.
	@param Character Model -- Local player's character model.
	@param Root BasePart -- Pilot HumanoidRootPart.
	@param HumanoidObj Humanoid -- Pilot Humanoid.
	@param Session Folder -- Replicated GlideSession folder under Root.
	@param RideState GlideTypesHelper.CameraRideState -- Shared ride camera state container.
	@param CameraMod GlideTypesHelper.CameraModuleRef -- Roblox PlayerModule CameraModule reference.
	@param RingRewardCleanup any -- Janitor scope for ring luck reward handoffs.
	@param ActiveSpeedLines SpeedLines.Controller -- Mounted speed-lines overlay controller.
	@return GlideTypesHelper.Flight? -- Initialized client flight state or nil if session constraints are incomplete.
]=]
function GlideSessionHelper.StartFlight(
	Character: Model,
	Root: BasePart,
	HumanoidObj: Humanoid,
	Session: Folder,
	RideState: GlideTypesHelper.CameraRideState,
	CameraMod: GlideTypesHelper.CameraModuleRef,
	RingRewardCleanup: any,
	ActiveSpeedLines: SpeedLines.Controller
): GlideTypesHelper.Flight?
	const Validated = GlideSessionValidationHelper.Validate(Root, Session)
	if not Validated then
		return nil
	end

	const Speed: number, Cruise: number = GlideMath.limits(Validated.launchSpeed)
	const Momentum = Root.AssemblyLinearVelocity
	const Direction = if Momentum.Magnitude > 0.001 then Momentum.Unit else Root.CFrame.UpVector
	const Pitch = math.asin(math.clamp(Direction.Y, -1, 1))
	const Heading = math.atan2(-Direction.X, -Direction.Z)
	const SavedMinZoom = LocalPlayer.CameraMinZoomDistance
	const ActiveSlideCam = RideState.slideCamera
	const CameraController = if ActiveSlideCam then ActiveSlideCam.savedCameraController else CameraMod.activeCameraController
	const SavedZoom = if ActiveSlideCam
		then ActiveSlideCam.savedZoom
		else if CameraController then CameraController:GetCameraToSubjectDistance() else nil
	const GlideZoom = if Validated.gliderId == "SailPlane" then SAILPLANE_MIN_ZOOM else GLIDE_MIN_ZOOM
	LocalPlayer.CameraMinZoomDistance = math.min(math.max(SavedMinZoom, GlideZoom), LocalPlayer.CameraMaxZoomDistance)

	const LandingRay = RaycastParams.new()
	LandingRay.FilterType, LandingRay.RespectCanCollide = Enum.RaycastFilterType.Exclude, true
	LandingRay.FilterDescendantsInstances = { Character }

	const DebrisValue = Validated.debris.Value
	const ViewRay = if ActiveSlideCam then ActiveSlideCam.viewRay else RaycastParams.new()
	ViewRay.FilterType, ViewRay.RespectCanCollide = Enum.RaycastFilterType.Exclude, true
	ViewRay.FilterDescendantsInstances = if DebrisValue
		then { Character, DebrisValue }
		else if ActiveSlideCam then { Character, ActiveSlideCam.sled } else { Character }

	const Current: GlideTypesHelper.Flight = {
		traceId = GlideTypesHelper.NumberAttribute(Session, "RunTraceId"),
		runId = Validated.runId,
		previousPosition = Root.Position,
		character = Character,
		root = Root,
		humanoid = HumanoidObj,
		session = Session,
		velocity = Validated.velocity,
		orientation = Validated.orientation,
		debris = Validated.debris,
		landingRay = LandingRay,
		landingParts = Character:GetChildren(),
		touchingGround = false,
		viewRay = ViewRay,
		landingDebris = nil,
		viewDebris = DebrisValue,
		landingSprings = nil,
		stats = Validated.stats,
		speed = Speed,
		cruise = Cruise,
		direction = Direction,
		attitude = { pitch = Pitch, heading = Heading, targetHeading = Heading, bank = 0, rollRate = 0, yawRate = 0 },
		cameraBank = 0,
		cameraPitchOffset = 0,
		pendingCameraTurn = 0,
		confirmedRingBoostTotal = 0,
		boosterSpeed = 0,
		boosterAge = 0,
		boosterActivation = 0,
		ringCrossings = {},
		seenRingIds = {},
		pendingRingBoosts = {},
		ringBody = RingVesselContact.new(Root),
		ringBoostReceiptConnection = nil,
		ringRollQueue = RingRollMath.newQueue(),
		ringRolling = false,
		springBounceSerial = 0,
		springVelocity = nil,
		pendingSpring = nil,
		springLastAt = -math.huge,
		springImpact = false,
		usedSprings = {},
		age = 0,
		savedMinZoom = SavedMinZoom,
		savedZoom = SavedZoom,
		savedCameraController = CameraController,
	}

	if Session:GetAttribute("RingRollSerial") == nil and Session:GetAttribute("RingRollEndTime") == nil then
		Current.ringRollQueue.serial = 0
	end

	Current.ringBoostReceiptConnection = Validated.ringBoostReceipt.OnClientEvent:Connect(
		function(RingId: any, Total: any, LuckGain: any, Serial: any, Ended: any, Continuous: any)
			GlideRingHelper.ConfirmRingBoost(
				Current,
				RingId,
				Total,
				LuckGain,
				Serial,
				Ended,
				Continuous,
				RingRewardCleanup,
				ActiveSpeedLines
			)
		end
	)

	const InitialSerial = Session:GetAttribute("RingRollSerial")
	const InitialEnd = Session:GetAttribute("RingRollEndTime")
	if type(InitialSerial) == "number" and type(InitialEnd) == "number" then
		RingRollMath.observe(
			Current.ringRollQueue,
			InitialSerial,
			InitialEnd,
			Workspace:GetServerTimeNow(),
			Session:GetAttribute("RingRollContinuous") == true
		)
	end

	const InitialRingBoostTotal = GlideRingHelper.ValidRingBoostTotal(Session:GetAttribute("RingBoostTotal"))
	if InitialRingBoostTotal then
		GlideRingHelper.ApplyRingBoostTotal(Current, InitialRingBoostTotal)
	end

	if RunTrace.enabled() then
		RunTrace.write(LocalPlayer, "glide.client.started", {
			traceId = Current.traceId or false,
			runId = Validated.runId,
			gliderId = Validated.gliderId,
			launchSpeed = Validated.launchSpeed,
			speed = Speed,
			cruise = Cruise,
			direction = Direction,
			heading = Heading,
			pitch = Pitch,
			stats = Validated.stats,
			state = RunTrace.snapshot(LocalPlayer, Root),
		})
	end
	return Current
end

return GlideSessionHelper
