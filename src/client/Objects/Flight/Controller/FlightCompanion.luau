--!strict
--!native
--!optimize 2

-- Services --
const Workspace = game:GetService("Workspace") :: Workspace

-- Libraries --
const CameraGround = require(script.Parent.Parent.Core.CameraGround)
const FlightCompanionHelper = require(script.Parent.FlightCompanionHelper)
const SlidePresentation = require(script.Parent.SlidePresentation)

-- Configs --
const FOLLOW_RATE = 10

type CompanionState = {
	root: BasePart,
	sled: BasePart?,
	sliding: boolean,
	glider: Instance?,
	booster: Instance?,
	boxes: { FlightCompanionHelper.Box },
	samples: { FlightCompanionHelper.Sample },
	connections: { RBXScriptConnection },
	dirty: boolean,
	scale: number,
	displayScale: number,
	offset: Vector3?,
	targetOffset: Vector3,
	motionStartedAt: number,
	groundQuery: RaycastParams,
	groundDirty: boolean,
	groundLift: number,
}

-- Tables --
const States = {} :: { [Model]: CompanionState }
const FlightCompanion = {}

-- Functions --
-- ============================================================================
-- 1. FLIGHT COMPANION FORMATION API
-- ============================================================================

--[=[
	Returns whether the given player is currently mounted on a sled or gliding in flight.
	@param Owner Player -- Pet owner player.
	@return boolean -- True when companion flight formation should be active.
]=]
function FlightCompanion.active(Owner: Player): boolean
	const Root = FlightCompanionHelper.ResolveRider(Owner)
	return Root ~= nil
end

--[=[
	Disconnects listeners and clears cached formation state for a pet companion model.
	@param PetModel Model -- Companion visual model to release.
]=]
function FlightCompanion.forget(PetModel: Model)
	const Existing = States[PetModel]
	if Existing then
		for _, Connection: RBXScriptConnection in Existing.connections do
			Connection:Disconnect()
		end
	end
	States[PetModel] = nil
end

--[=[
	Computes the world CFrame and visual scale for a pet companion flying beside its owner.
	@param PetModel Model -- Companion visual model.
	@param Owner Player -- Pet owner player.
	@param Minimum Vector3 -- Local bounding-box minimum corner.
	@param Maximum Vector3 -- Local bounding-box maximum corner.
	@param AuthoredRotation CFrame -- Authored pet model orientation offset.
	@param Now number -- Current timestamp in seconds.
	@param Dt number -- Frame delta time in seconds.
	@return CFrame? -- Target world CFrame, or nil when owner is not actively riding.
	@return number -- Smoothed companion display scale.
]=]
function FlightCompanion.frame(
	PetModel: Model,
	Owner: Player,
	Minimum: Vector3,
	Maximum: Vector3,
	AuthoredRotation: CFrame,
	Now: number,
	Dt: number
): (CFrame?, number)
	const Root, Weld = FlightCompanionHelper.ResolveRider(Owner)
	if not Root then
		FlightCompanion.forget(PetModel)
		return nil, 1
	end

	const Character = Root.Parent
	const Sled = if Weld then Weld.Part0 else nil
	const Sliding = Sled ~= nil and Owner:GetAttribute("UiRunPhase") ~= "gliding"
	const Glider = if Character then Character:FindFirstChild("EquippedGlider") else nil
	const Booster = if Character then Character:FindFirstChild("EquippedBooster") else nil
	const SelectedBooster = Owner:GetAttribute("EquippedBoosterId")
	const SelectedBoosterId = if type(SelectedBooster) == "string" then SelectedBooster else nil

	local State = States[PetModel]
	const Extents = Maximum - Minimum
	const NaturalDiameter = math.max(Extents.Magnitude, 0.001)
	const PilotSize = Root.Size.Magnitude
	const RelativeSize = NaturalDiameter / PilotSize
	const RelativeSquared = RelativeSize * RelativeSize
	const Diameter = PilotSize * (1 + 2 * RelativeSquared / (RelativeSquared + 5))
	local TargetScale = math.min(1, Diameter / NaturalDiameter) * 1.25

	const NeedsRebuild = not State
		or State.root ~= Root
		or State.sled ~= Sled
		or State.sliding ~= Sliding
		or State.glider ~= Glider
		or State.booster ~= Booster

	if NeedsRebuild then
		const PreservedSamples = if State and State.root == Root then State.samples else {}
		const PreservedOffset = if State and State.root == Root and (not Sliding or State.sliding)
			then State.offset
			else nil
		const PreservedScale = if State and State.root == Root then State.displayScale else TargetScale
		const PreservedStart = if State and State.root == Root then State.motionStartedAt else Now
		const PreservedLift = if State and State.root == Root and (not Sliding or State.sliding)
			then State.groundLift
			else 0

		FlightCompanion.forget(PetModel)
		const NextState: CompanionState = {
			root = Root,
			sled = Sled,
			sliding = Sliding,
			glider = Glider,
			booster = Booster,
			boxes = FlightCompanionHelper.CollectGeometry(Root, Sled, Glider, Booster, SelectedBoosterId, Sliding),
			samples = PreservedSamples,
			connections = {},
			dirty = false,
			scale = 0,
			displayScale = PreservedScale,
			offset = PreservedOffset,
			targetOffset = Vector3.zero,
			motionStartedAt = PreservedStart,
			groundQuery = FlightCompanionHelper.BuildGroundQuery(Sled),
			groundDirty = false,
			groundLift = PreservedLift,
		}

		const function OnGroundChanged(Child: Instance)
			if FlightCompanionHelper.IsGroundRoot(Child) then
				NextState.groundDirty = true
			end
		end
		table.insert(NextState.connections, Workspace.ChildAdded:Connect(OnGroundChanged))
		table.insert(NextState.connections, Workspace.ChildRemoved:Connect(OnGroundChanged))

		const WatchedSources: { Instance? } = { Sled, Glider, Booster }
		for _, Source: Instance? in WatchedSources do
			if Source then
				const function MarkDirty()
					NextState.dirty = true
				end
				table.insert(NextState.connections, Source.DescendantAdded:Connect(MarkDirty))
				table.insert(NextState.connections, Source.DescendantRemoving:Connect(MarkDirty))
			end
		end
		if Sled then
			table.insert(
				NextState.connections,
				Sled:GetAttributeChangedSignal("GliderId"):Connect(function()
					NextState.dirty = true
				end)
			)
		end
		State = NextState
		States[PetModel] = NextState
	end

	const ActiveState = State :: CompanionState
	if ActiveState.dirty then
		ActiveState.boxes = FlightCompanionHelper.CollectGeometry(
			Root,
			Sled,
			Glider,
			Booster,
			SelectedBoosterId,
			Sliding
		)
		ActiveState.dirty = false
		ActiveState.scale = 0
	end

	if ActiveState.scale == 0 or math.abs(ActiveState.scale - TargetScale) > 0.03 then
		ActiveState.scale = TargetScale
		const ClearanceScale = math.max(TargetScale, ActiveState.displayScale)
		const SlideHeight = if Sliding then math.max(6, Extents.Y * ClearanceScale / 2 + 1) else nil
		ActiveState.targetOffset = FlightCompanionHelper.FormationOffset(
			ActiveState.boxes,
			Extents.Magnitude * ClearanceScale / 2,
			Root.Size.X,
			SlideHeight
		)
	end

	const Alpha = 1 - math.exp(-FOLLOW_RATE * math.clamp(Dt, 0, 0.1))
	ActiveState.displayScale += (ActiveState.scale - ActiveState.displayScale) * Alpha
	const CurrentOffset = if ActiveState.offset
		then ActiveState.offset:Lerp(ActiveState.targetOffset, Alpha)
		else ActiveState.targetOffset
	ActiveState.offset = CurrentOffset
	TargetScale = ActiveState.displayScale

	local CurrentAxes = (Root.CFrame + SlidePresentation.offset(Root)) * CFrame.Angles(math.pi / 2, 0, 0)
	if not Sliding then
		CurrentAxes = CFrame.lookAt(CurrentAxes.Position, CurrentAxes.Position + CurrentAxes.LookVector, Vector3.yAxis)
	end

	const Rotation = FlightCompanionHelper.SampleDelayedRotation(ActiveState.samples, CurrentAxes.Rotation, Now)
	const Elapsed = Now - ActiveState.motionStartedAt
	const Sway = Vector3.new(0, math.sin(Elapsed * 2.2) * 0.35, math.sin(Elapsed * 1.3) * 0.35)
	local Position = CurrentAxes:PointToWorldSpace(CurrentOffset + Sway)

	if ActiveState.groundDirty then
		ActiveState.groundQuery = FlightCompanionHelper.BuildGroundQuery(Sled)
		ActiveState.groundDirty = false
	end
	const SafeFrame = CameraGround.resolve(
		CFrame.new(Position),
		Root.Position,
		Extents.Magnitude * TargetScale / 2,
		ActiveState.groundQuery,
		false
	)
	ActiveState.groundLift = math.max(SafeFrame.Y - Position.Y, ActiveState.groundLift * (1 - Alpha))
	Position += Vector3.yAxis * ActiveState.groundLift

	const CenterShift = CFrame.new(-(Minimum + Maximum) * TargetScale / 2)
	return CFrame.new(Position) * Rotation * CenterShift * AuthoredRotation, TargetScale
end

return FlightCompanion
