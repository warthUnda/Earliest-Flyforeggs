--!strict
--!native
--!optimize 2

-- Services --
const Workspace = game:GetService("Workspace") :: Workspace

-- Libraries --
const SlidePresentationHelper = require(script.Parent.SlidePresentationHelper)

-- Variables --
local CurrentState: SlidePresentationHelper.State? = nil

-- Tables --
const SlidePresentation = {}

-- Functions --
-- ============================================================================
-- 1. SLIDE VISUAL SMOOTHING API
-- ============================================================================

--[=[
	Restores all original sled and rider welds and destroys the temporary display pivot.
]=]
function SlidePresentation.clear()
	const ActiveState = CurrentState
	CurrentState = nil
	if not ActiveState then
		return
	end

	ActiveState.added:Disconnect()
	for _, Connections: { RBXScriptConnection } in ActiveState.pending do
		for _, Connection: RBXScriptConnection in Connections do
			Connection:Disconnect()
		end
	end
	for _, LinkEntry: SlidePresentationHelper.Link in ActiveState.links do
		LinkEntry.display:Destroy()
		if LinkEntry.original.Parent then
			LinkEntry.original.Enabled = true
		end
	end
	const BodyEntry = ActiveState.body
	if BodyEntry then
		BodyEntry.display:Destroy()
		if BodyEntry.original.Parent then
			SlidePresentationHelper.SetJointEnabled(BodyEntry.original, BodyEntry.enabled)
		end
	end
	ActiveState.pivot:Destroy()
end

--[=[
	Returns the current world-space visual smoothing offset applied to the given rider root.
	@param Root BasePart -- Rider HumanoidRootPart.
	@return Vector3 -- Active world-space display offset, or Vector3.zero.
]=]
function SlidePresentation.offset(Root: BasePart): Vector3
	if CurrentState and CurrentState.root == Root then
		return CurrentState.offset
	end
	return Vector3.zero
end

--[=[
	Integrates sled velocity between server snapshots and updates the visual display weld offset.
	@param Root BasePart -- Rider HumanoidRootPart.
	@param Sled BasePart -- Server-owned sled root part.
	@param Mounted boolean -- Whether SledRiderWeld is currently active.
	@param Dt number -- Frame delta time in seconds.
	@param RayParams RaycastParams -- Ramp geometry inclusion RaycastParams.
	@param Downhill Vector3 -- Unit horizontal downhill direction vector.
]=]
function SlidePresentation.update(
	Root: BasePart,
	Sled: BasePart,
	Mounted: boolean,
	Dt: number,
	RayParams: RaycastParams,
	Downhill: Vector3
)
	const SpeedScale = Sled:GetAttribute("SledSpeedScale")
	const FadeStart = Sled:GetAttribute("SlideCameraZoomStart")
	const FadeEnd = Sled:GetAttribute("SlideCameraZoomEnd")
	if
		not Mounted
		or not Root.Massless
		or type(SpeedScale) ~= "number"
		or SpeedScale <= 1
		or type(FadeStart) ~= "number"
		or type(FadeEnd) ~= "number"
		or FadeEnd <= FadeStart
	then
		SlidePresentation.clear()
		return
	end

	const Progress = math.clamp((Sled.Position:Dot(Downhill) - FadeStart) / (FadeEnd - FadeStart), 0, 1)
	const Gain = 1 - Progress * Progress * (3 - 2 * Progress)
	if Gain == 0 then
		SlidePresentation.clear()
		return
	end

	if not CurrentState or CurrentState.root ~= Root or CurrentState.sled ~= Sled then
		SlidePresentation.clear()
		CurrentState = SlidePresentationHelper.Begin(Root, Sled)
	end

	const ActiveState = CurrentState :: SlidePresentationHelper.State
	const Position = Sled.Position
	const Velocity = Sled.AssemblyLinearVelocity
	const SnapThreshold = Velocity.Magnitude * Dt * 4 + 64
	if Dt <= 0 or Dt > 0.1 or (Position - ActiveState.observed).Magnitude > SnapThreshold then
		ActiveState.position = Position
	else
		const Predicted = ActiveState.position + (ActiveState.velocity + Velocity) * (Dt / 2)
		ActiveState.position = Predicted:Lerp(Position, 1 - math.exp(-20 * Dt))
		const Origin = CFrame.new(ActiveState.position + Vector3.yAxis * 64) * Sled.CFrame.Rotation
		const Hit = Workspace:Blockcast(Origin, Sled.Size, -Vector3.yAxis * 128, RayParams)
		if Hit then
			ActiveState.position += Vector3.yAxis * math.max(0, 64 - Hit.Distance + 0.05)
		end
	end

	ActiveState.observed = Position
	ActiveState.velocity = Velocity
	ActiveState.offset = (ActiveState.position - Position) * Gain
	ActiveState.shift.C0 = CFrame.new(Sled.CFrame:VectorToObjectSpace(ActiveState.offset))
end

return SlidePresentation
