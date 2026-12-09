--!strict
--!native
--!optimize 2

-- Services --
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const ObjectsFolder = script.Parent.Parent.Parent :: Folder
const StationObjectFolder = ObjectsFolder:WaitForChild("Station") :: Folder
const StationCoreFolder = StationObjectFolder:WaitForChild("Core") :: Folder
const StationControllerFolder = StationObjectFolder:WaitForChild("Controller") :: Folder

-- Libraries --
const CloneGeometry = require(StationCoreFolder:WaitForChild("CloneGeometry"))
const Berths = require(StationControllerFolder:WaitForChild("Berths"))
const Sleds = require(StationControllerFolder:WaitForChild("Sleds"))

-- Configs --
const START_PLATFORM_NAME = "StartPlatform"
const BASE_TARGET_SPEED = 12
const TARGET_SPEED_PER_STUD = 0.05
const MAX_TARGET_SPEED = 28
const TEMPLATE_TRAVEL = 11.3
const MIN_DECEL = 58

-- Tables --
const RideGeometryHelper = {
	START_PLATFORM_NAME = START_PLATFORM_NAME,
}

-- Functions --
-- ============================================================================
-- 1. RAMP EXTENTS, SLED HEADING, LIP BOUNDS & LAUNCH SPEED MATH
-- ============================================================================

--[=[
	Measures the authored geometric Y height of a ramp model, excluding spawned sleds and exit rings.
	@param RampModel Model -- Mega-ramp model to measure.
	@return number -- Authored vertical extents height in studs.
]=]
function RideGeometryHelper.rampHeight(RampModel: Model): number
	const GeometryClone = CloneGeometry(RampModel) :: Model
	for _, TransientName: string in ipairs({ Sleds.SPAWNED_FOLDER, "ExitRings" }) do
		const TransientChild = GeometryClone:FindFirstChild(TransientName)
		if TransientChild then
			TransientChild:Destroy()
		end
	end
	const Height = GeometryClone:GetExtentsSize().Y
	GeometryClone:Destroy()
	return Height
end

--[=[
	Computes the target arrival speed at the start-platform descent seam as a function of ramp height.
	@param Height number -- Ramp extents height in studs.
	@return number -- Target arrival speed in studs/sec.
]=]
function RideGeometryHelper.targetSpeedFor(Height: number): number
	return math.clamp(
		BASE_TARGET_SPEED + (Height - 50) * TARGET_SPEED_PER_STUD,
		BASE_TARGET_SPEED,
		MAX_TARGET_SPEED
	)
end

--[=[
	Returns the horizontal downhill forward unit vector of a sled CFrame (`-LookVector` flattened).
	@param SledFrame CFrame -- Oriented sled CFrame.
	@return Vector3 -- Horizontal unit heading vector.
]=]
function RideGeometryHelper.sledForward(SledFrame: CFrame): Vector3
	const LookVec = SledFrame.LookVector
	const FlatVec = Vector3.new(LookVec.X, 0, LookVec.Z)
	if FlatVec.Magnitude < 1e-4 then
		return Vector3.new(0, 0, 1)
	end
	return -FlatVec.Unit
end

--[=[
	Projects half the extents of an oriented box onto an arbitrary unit direction vector.
	@param BoxSize Vector3 -- Part dimensions.
	@param BoxFrame CFrame -- Part orientation CFrame.
	@param Direction Vector3 -- Unit axis onto which half-extents are projected.
	@return number -- Projected half-extent in studs.
]=]
function RideGeometryHelper.halfExtentAlong(BoxSize: Vector3, BoxFrame: CFrame, Direction: Vector3): number
	return math.abs(BoxFrame.RightVector:Dot(Direction)) * BoxSize.X * 0.5
		+ math.abs(BoxFrame.UpVector:Dot(Direction)) * BoxSize.Y * 0.5
		+ math.abs(BoxFrame.LookVector:Dot(Direction)) * BoxSize.Z * 0.5
end

--[=[
	Resolves the ramp's `StartPlatform` BasePart and its downhill world-space edge point.
	@param RampModel Model -- Mega-ramp model.
	@param SledPart BasePart -- Active physics sled part.
	@return (BasePart?, Vector3?) -- StartPlatform part and downhill edge point, or `(nil, nil)`.
]=]
function RideGeometryHelper.startEdge(RampModel: Model, SledPart: BasePart): (BasePart?, Vector3?)
	const PlatformPart = RampModel:FindFirstChild(START_PLATFORM_NAME)
	if not PlatformPart or not PlatformPart:IsA("BasePart") then
		return nil, nil
	end
	const Heading = RideGeometryHelper.sledForward(SledPart.CFrame)
	const EdgePos = PlatformPart.Position
		+ Heading * RideGeometryHelper.halfExtentAlong(PlatformPart.Size, PlatformPart.CFrame, Heading)
	return PlatformPart, EdgePos
end

--[=[
	Finds the `lip` BasePart inside a mega-ramp model.
	@param RampModel Model -- Mega-ramp model.
	@return BasePart? -- Lip BasePart or nil.
]=]
function RideGeometryHelper.findTakeoffLip(RampModel: Model): BasePart?
	for _, Descendant: Instance in ipairs(RampModel:GetDescendants()) do
		if Descendant.Name == "lip" and Descendant:IsA("BasePart") then
			return Descendant
		end
	end
	return nil
end

--[=[
	Computes the along-run start projection, finish projection, and highest tip Y of a ramp's lip colliders.
	@param RampModel Model -- Mega-ramp model.
	@param RunDirection Vector3 -- Horizontal unit slide heading.
	@return (number?, number?, number?) -- `(LipStartDot, LipFinishDot, LipTipY)`.
]=]
function RideGeometryHelper.lipTakeoffFrame(RampModel: Model, RunDirection: Vector3): (number?, number?, number?)
	const LipPart = RideGeometryHelper.findTakeoffLip(RampModel)
	if not LipPart then
		return nil, nil, nil
	end

	const CollidersFolder = LipPart:FindFirstChild("Colliders")
	if CollidersFolder then
		local StartDot = math.huge
		local FinishDot = -math.huge
		local TipY = -math.huge
		local FoundAny = false
		for _, Slab: Instance in ipairs(CollidersFolder:GetChildren()) do
			if Slab:IsA("BasePart") then
				FoundAny = true
				for _, SignX: number in ipairs({ -1, 1 }) do
					for _, SignZ: number in ipairs({ -1, 1 }) do
						const WorldCorner = Slab.CFrame
							* Vector3.new(SignX * Slab.Size.X * 0.5, Slab.Size.Y * 0.5, SignZ * Slab.Size.Z * 0.5)
						StartDot = math.min(StartDot, WorldCorner:Dot(RunDirection))
						FinishDot = math.max(FinishDot, WorldCorner:Dot(RunDirection))
						TipY = math.max(TipY, WorldCorner.Y)
					end
				end
			end
		end
		if FoundAny then
			return StartDot, FinishDot, TipY
		end
	end

	const CenterDot = LipPart.Position:Dot(RunDirection)
	const HalfLen = RideGeometryHelper.halfExtentAlong(LipPart.Size, LipPart.CFrame, RunDirection)
	const FallbackTipY = LipPart.Position.Y
		+ RideGeometryHelper.halfExtentAlong(LipPart.Size, LipPart.CFrame, Vector3.yAxis)
	return CenterDot - HalfLen, CenterDot + HalfLen, FallbackTipY
end

--[=[
	Constructs an Exclude `RaycastParams` filtering `Excluded` plus every berth's invisible `Fence` folder.
	@param Excluded { Instance } -- Initial instances to exclude.
	@return RaycastParams -- Configured ground raycast filter.
]=]
function RideGeometryHelper.groundParams(Excluded: { Instance }): RaycastParams
	const FilterList = table.clone(Excluded)
	for BerthNumber = 1, Berths.stationCount do
		const WorldRecord = Berths.worldOf(BerthNumber)
		const FenceFolder = if WorldRecord then WorldRecord.plate:FindFirstChild("Fence") else nil
		if FenceFolder then
			table.insert(FilterList, FenceFolder)
		end
	end
	const Params = RaycastParams.new()
	Params.FilterType = Enum.RaycastFilterType.Exclude
	Params.FilterDescendantsInstances = FilterList
	return Params
end

--[=[
	Applies a server-authoritative linear velocity impulse to a sled after taking assembly network ownership.
	@param SledPart BasePart -- Unanchored sled root part.
	@param Direction Vector3 -- Unit push vector.
	@param Speed number -- Desired delta speed in studs/sec.
]=]
function RideGeometryHelper.push(SledPart: BasePart, Direction: Vector3, Speed: number)
	const AssemblyRoot = SledPart.AssemblyRootPart
	if AssemblyRoot then
		AssemblyRoot:SetNetworkOwner(nil)
	end
	SledPart:ApplyImpulse(Direction * Speed * SledPart.AssemblyMass)
end

const function ScanDescentDistance(
	Origin: Vector3,
	Heading: Vector3,
	FallbackTravel: number,
	ProbeParams: RaycastParams
): number
	const StepStuds = 2
	const SlopeThreshold = 0.22
	const NeededStreak = 3
	local PreviousY: number? = nil
	local DropStreak = 0
	local StreakStartDist: number? = nil

	for SampleIndex = 1, 40 do
		const Dist = SampleIndex * StepStuds
		const SampleOrigin = Origin + Heading * Dist + Vector3.new(0, 8, 0)
		const HitResult = Workspace:Raycast(SampleOrigin, Vector3.new(0, -90, 0), ProbeParams)
		if not HitResult then
			break
		end
		const HitY = HitResult.Position.Y
		if PreviousY then
			if (PreviousY - HitY) / StepStuds > SlopeThreshold then
				if DropStreak == 0 then
					StreakStartDist = Dist - StepStuds
				end
				DropStreak += 1
				if DropStreak >= NeededStreak then
					return StreakStartDist or Dist
				end
			else
				DropStreak = 0
				StreakStartDist = nil
			end
		end
		PreviousY = HitY
	end
	return FallbackTravel
end

--[=[
	Computes the initial launch push speed needed to overcome deck friction and clear the slope break.
	@param RampModel Model -- Mega-ramp model.
	@param SledPart BasePart -- Parked physics sled part.
	@param Height number -- Measured ramp height in studs.
	@return number -- Required initial launch speed in studs/sec.
]=]
function RideGeometryHelper.launchSpeedFor(RampModel: Model, SledPart: BasePart, Height: number): number
	const Heading = RideGeometryHelper.sledForward(SledPart.CFrame)
	local Friction = SledPart.CurrentPhysicalProperties.Friction
	local Travel = TEMPLATE_TRAVEL
	local ScanOrigin = SledPart.Position

	const PlatformPart, EdgePos = RideGeometryHelper.startEdge(RampModel, SledPart)
	if PlatformPart and EdgePos then
		Friction = math.max(Friction, PlatformPart.CurrentPhysicalProperties.Friction)
		const EdgeDist = math.max((EdgePos - SledPart.Position):Dot(Heading), 0)
		Travel = RideGeometryHelper.halfExtentAlong(SledPart.Size, SledPart.CFrame, Heading) + 1.5
		ScanOrigin += Heading * (EdgeDist - Travel)
	end

	Travel = ScanDescentDistance(ScanOrigin, Heading, Travel, RideGeometryHelper.groundParams({ SledPart }))
	const Decel = math.max(Workspace.Gravity * Friction, MIN_DECEL)
	const TargetArrival = RideGeometryHelper.targetSpeedFor(Height)
	const LaunchSpeed = math.sqrt(TargetArrival * TargetArrival + 2 * Decel * Travel)
	print(`[Ride] launch: height {math.floor(Height)} travel {math.floor(Travel)} v0 {math.floor(LaunchSpeed)}`)
	return LaunchSpeed
end

--[=[
	Parks a freshly spawned sled cleanly behind the `StartPlatform` edge so neither runners nor visuals hang over.
	@param BerthNumber number -- Station berth index.
	@param RampModel Model -- Mega-ramp model.
	@param SledPart BasePart -- Freshly spawned sled root part.
	@param Character Model -- Boarding rider character (excluded from deck raycast).
]=]
function RideGeometryHelper.placeAtStart(
	BerthNumber: number,
	RampModel: Model,
	SledPart: BasePart,
	Character: Model
)
	const PlatformPart = RampModel:FindFirstChild(START_PLATFORM_NAME)
	if not PlatformPart or not PlatformPart:IsA("BasePart") then
		warn(`[Ride] berth {BerthNumber} has no StartPlatform, sled stays at template`)
		return
	end

	const Heading = RideGeometryHelper.sledForward(SledPart.CFrame)
	const EdgePos = PlatformPart.Position
		+ Heading * RideGeometryHelper.halfExtentAlong(PlatformPart.Size, PlatformPart.CFrame, Heading)
	const DistanceToEdge = math.max((EdgePos - SledPart.Position):Dot(Heading), 0)
	const ProbeParams = RideGeometryHelper.groundParams({ SledPart, Character })

	local FrontExtent = RideGeometryHelper.halfExtentAlong(SledPart.Size, SledPart.CFrame, Heading)
	const VisualModel = Sleds.visualOf(SledPart)
	if VisualModel then
		for _, Descendant: Instance in ipairs(VisualModel:GetDescendants()) do
			if Descendant:IsA("BasePart") then
				const PartFront = (Descendant.Position - SledPart.Position):Dot(Heading)
					+ RideGeometryHelper.halfExtentAlong(Descendant.Size, Descendant.CFrame, Heading)
				FrontExtent = math.max(FrontExtent, PartFront)
			end
		end
	end

	local ParkSpot = SledPart.Position + Heading * (DistanceToEdge - FrontExtent - 1.5)
	const DeckHit = Workspace:Raycast(ParkSpot + Vector3.new(0, 8, 0), Vector3.new(0, -90, 0), ProbeParams)
	if DeckHit then
		const RestY = DeckHit.Position.Y
			+ RideGeometryHelper.halfExtentAlong(SledPart.Size, SledPart.CFrame, Vector3.yAxis)
			+ 0.1
		ParkSpot = Vector3.new(ParkSpot.X, RestY, ParkSpot.Z)
	else
		ParkSpot = Vector3.new(ParkSpot.X, SledPart.Position.Y, ParkSpot.Z)
	end
	SledPart.CFrame = CFrame.new(ParkSpot.X, ParkSpot.Y, ParkSpot.Z) * (SledPart.CFrame - SledPart.CFrame.Position)
end

return table.freeze(RideGeometryHelper)
