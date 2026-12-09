--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Libraries --
const GlideMath = require(ReplicatedStorage.Shared.Utilities.Flight.Core.GlideMath)
const RingCrossingMath = require(ReplicatedStorage.Shared.Utilities.Flight.Core.RingCrossingMath)
const RingRollMath = require(ReplicatedStorage.Shared.Utilities.Flight.Core.RingRollMath)
const RingVesselContact = require(ReplicatedStorage.Shared.Utilities.Flight.Core.RingVesselContact)

-- Configs --
const GLIDE_VIEW_PITCH = math.rad(-6)
const GLIDE_MIN_ZOOM = 20
const SAILPLANE_MIN_ZOOM = 47.5
const RING_PREDICTION_TIMEOUT = 0.75
const RING_SCAN_DISTANCE_SQUARED = 1500 * 1500
const SPRING_PREDICTION_TIMEOUT = 2.5

export type CameraController = {
	GetCameraToSubjectDistance: (CameraController) -> number,
	SetCameraToSubjectDistance: (CameraController, number) -> number,
}

export type CameraModuleRef = {
	activeCameraController: CameraController?,
}

export type MovementController = {
	Enable: (MovementController, boolean) -> boolean?,
}

export type ControlModule = {
	GetActiveController: (ControlModule) -> MovementController?,
	UpdateActiveControlModuleEnabled: (ControlModule) -> (),
}

export type SlideCamera = {
	traceId: number?,
	runId: number?,
	character: Model,
	root: BasePart,
	sled: BasePart,
	ramp: Instance,
	geometry: Instance,
	framed: boolean,
	start: BasePart,
	base: Vector3,
	lip: Vector3,
	downhill: Vector3,
	phase: "slope" | "handoff" | "glide",
	phaseTime: number,
	handoffCameraOffset: CFrame?,
	handoffFocusOffset: Vector3?,
	handoffHeading: Vector3?,
	handoffPitchOffset: number,
	glidePhaseTime: number?,
	camera: Camera?,
	cameraType: Enum.CameraType?,
	ray: RaycastParams,
	viewRay: RaycastParams,
	cameraOffset: CFrame?,
	focusOffset: Vector3?,
	savedZoom: number?,
	savedCameraController: CameraController?,
	glideZoom: number,
	sledLift: number?,
}

export type CameraRideState = {
	slideCamera: SlideCamera?,
	cameraTypeBeforeRide: Enum.CameraType?,
}

export type PendingRingBoost = {
	expiresAt: number,
	speed: number,
	rolls: number,
}

export type PendingSpring = {
	id: number,
	sensor: BasePart,
	velocity: number,
	expiresAt: number,
}

export type Flight = {
	traceId: number?,
	runId: number?,
	previousPosition: Vector3,
	character: Model,
	root: BasePart,
	humanoid: Humanoid,
	session: Folder,
	velocity: LinearVelocity,
	orientation: AlignOrientation,
	debris: ObjectValue,
	landingRay: RaycastParams,
	landingParts: { Instance },
	touchingGround: boolean,
	viewRay: RaycastParams,
	landingDebris: Instance?,
	viewDebris: Instance?,
	landingSprings: Instance?,
	stats: GlideMath.Stats,
	speed: number,
	cruise: number,
	direction: Vector3,
	attitude: GlideMath.Attitude,
	cameraBank: number,
	cameraPitchOffset: number,
	pendingCameraTurn: number,
	confirmedRingBoostTotal: number,
	boosterSpeed: number,
	boosterAge: number,
	boosterActivation: number,
	ringCrossings: { [string]: RingCrossingMath.State },
	seenRingIds: { [string]: boolean },
	pendingRingBoosts: { [string]: PendingRingBoost },
	ringBody: RingVesselContact.Body,
	ringBoostReceiptConnection: RBXScriptConnection?,
	ringRollQueue: RingRollMath.Queue,
	ringRolling: boolean,
	springBounceSerial: number,
	springVelocity: number?,
	pendingSpring: PendingSpring?,
	springLastAt: number,
	springImpact: boolean,
	usedSprings: { [number]: boolean },
	age: number,
	savedMinZoom: number,
	savedZoom: number?,
	savedCameraController: CameraController?,
}

export type RingVisual = {
	root: BasePart?,
	base: BasePart?,
	id: string?,
	queued: boolean,
	connections: { RBXScriptConnection },
	identityConnection: RBXScriptConnection?,
}

-- Tables --
const GlideTypesHelper = {
	GLIDE_VIEW_PITCH = GLIDE_VIEW_PITCH,
	GLIDE_MIN_ZOOM = GLIDE_MIN_ZOOM,
	SAILPLANE_MIN_ZOOM = SAILPLANE_MIN_ZOOM,
	RING_PREDICTION_TIMEOUT = RING_PREDICTION_TIMEOUT,
	RING_SCAN_DISTANCE_SQUARED = RING_SCAN_DISTANCE_SQUARED,
	SPRING_PREDICTION_TIMEOUT = SPRING_PREDICTION_TIMEOUT,
}

-- Functions --
-- ============================================================================
-- 1. SHARED GLIDE GEOMETRY & ATTRIBUTE HELPERS
-- ============================================================================

--[=[
	Reads a numeric attribute from an Instance, returning nil when absent or non-numeric.
	@param Target Instance -- Source instance.
	@param Name string -- Attribute name.
	@return number? -- Numeric attribute value or nil.
]=]
function GlideTypesHelper.NumberAttribute(Target: Instance, Name: string): number?
	const Value = Target:GetAttribute(Name)
	return if type(Value) == "number" then Value else nil
end

--[=[
	Finds a descendant BasePart by name inside a parent hierarchy.
	@param Parent Instance -- Root container to search.
	@param Name string -- Target BasePart name.
	@return BasePart? -- Matching BasePart or nil.
]=]
function GlideTypesHelper.FindPart(Parent: Instance, Name: string): BasePart?
	const Node = Parent:FindFirstChild(Name, true)
	return if Node and Node:IsA("BasePart") then Node else nil
end

--[=[
	Projects a 3D vector onto the horizontal XZ plane and normalizes it when non-degenerate.
	@param Direction Vector3 -- Input direction vector.
	@return Vector3? -- Unit horizontal vector or nil.
]=]
function GlideTypesHelper.HorizontalUnit(Direction: Vector3): Vector3?
	const Horizontal = Vector3.new(Direction.X, 0, Direction.Z)
	return if Horizontal.Magnitude > 0.001 then Horizontal.Unit else nil
end

--[=[
	Evaluates cubic Hermite smoothstep clamped to [0, 1].
	@param Value number -- Unclamped interpolation parameter.
	@return number -- Smoothstep value in [0, 1].
]=]
function GlideTypesHelper.SmoothStep(Value: number): number
	const T = math.clamp(Value, 0, 1)
	return T * T * (3 - 2 * T)
end

--[=[
	Computes the neutral behind-pilot glide chase camera pose and look focus.
	@param Root BasePart -- Pilot HumanoidRootPart.
	@param Direction Vector3 -- Horizontal travel direction.
	@param Zoom number -- Desired camera subject zoom distance.
	@return CFrame -- Neutral chase camera CFrame.
	@return Vector3 -- World-space look focus point.
]=]
function GlideTypesHelper.NeutralChase(Root: BasePart, Direction: Vector3, Zoom: number): (CFrame, Vector3)
	const Travel = GlideTypesHelper.HorizontalUnit(Direction) or Vector3.zAxis
	const Center = Root.Position + Vector3.yAxis * 5
	const Position = Center - Travel * (24 * Zoom / GLIDE_MIN_ZOOM)
	const Look = Travel * math.cos(GLIDE_VIEW_PITCH) + Vector3.yAxis * math.sin(GLIDE_VIEW_PITCH)
	const Focus = Position + Look * 48
	return CFrame.lookAt(Position, Focus, Vector3.yAxis), Focus
end

return GlideTypesHelper
