--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Libraries --
const SlidePresentation = require(script.Parent.SlidePresentation)

-- Configs --
const DELAY_SECONDS = 0.07
const FORMATION_GAP = 0.65
const FORMATION_BACK = 1.5
const SLIDE_BACK = -4
const GROUND_ROOT_NAMES = {
	"Baseplates",
	"Props",
	"PlayerPlate1",
	"PlayerPlate2",
	"PlayerPlate3",
	"PlayerPlate4",
	"PlayerPlate5",
	"PlayerPlate6",
}

export type Box = {
	frame: CFrame,
	half: Vector3,
}

export type Sample = {
	time: number,
	rotation: CFrame,
}

-- Local Functions --
const function AxisInterval(Origin: number, Delta: number, Extent: number): (number, number)
	if math.abs(Delta) < 0.000001 then
		const OutOfBounds = math.abs(Origin) > Extent
		return if OutOfBounds then math.huge else -math.huge, if OutOfBounds then -math.huge else math.huge
	end
	const A = (-Extent - Origin) / Delta
	const B = (Extent - Origin) / Delta
	return math.min(A, B), math.max(A, B)
end

const function BoxInterval(Frame: CFrame, Half: Vector3, Y: number, Back: number): (number?, number?)
	const Point = Frame:PointToObjectSpace(Vector3.new(0, Y, Back))
	const Direction = Frame:VectorToObjectSpace(Vector3.xAxis)
	const Ax, Bx = AxisInterval(Point.X, Direction.X, Half.X)
	const Ay, By = AxisInterval(Point.Y, Direction.Y, Half.Y)
	const Az, Bz = AxisInterval(Point.Z, Direction.Z, Half.Z)
	const Low = math.max(Ax, Ay, Az)
	const High = math.min(Bx, By, Bz)
	if Low <= High then
		return Low, High
	end
	return nil, nil
end

-- Tables --
const FlightCompanionHelper = {}

-- Functions --
-- ============================================================================
-- 1. RIDER RESOLUTION & FORMATION GEOMETRY
-- ============================================================================

--[=[
	Checks whether a Workspace child belongs to the companion ground-collision filter set.
	@param Target Instance -- Workspace child instance.
	@return boolean -- True when Target is ground geometry.
]=]
function FlightCompanionHelper.IsGroundRoot(Target: Instance): boolean
	return Target:IsA("Terrain")
		or Target.Name == "Baseplates"
		or Target.Name == "Props"
		or Target.Name:match("^PlayerPlate[1-6]$") ~= nil
end

--[=[
	Constructs RaycastParams including terrain, baseplates, props, and player plates while excluding any active sled.
	@param Sled BasePart? -- Optional active sled root to exclude.
	@return RaycastParams -- Configured ground RaycastParams.
]=]
function FlightCompanionHelper.BuildGroundQuery(Sled: BasePart?): RaycastParams
	const Roots: { Instance } = { Workspace.Terrain }
	for _, Name: string in GROUND_ROOT_NAMES do
		const Found = Workspace:FindFirstChild(Name)
		if Found then
			table.insert(Roots, Found)
		end
	end
	const Query = RaycastParams.new()
	Query.FilterType = Enum.RaycastFilterType.Include
	Query.RespectCanCollide = true
	Query.FilterDescendantsInstances = Roots
	Query.ExcludeInstances = if Sled then { Sled } else {}
	return Query
end

--[=[
	Resolves the active sliding or gliding rider root and sled weld for a player.
	@param Owner Player -- Pet owner player.
	@return BasePart? -- Rider HumanoidRootPart when actively riding, otherwise nil.
	@return WeldConstraint? -- Active SledRiderWeld when mounted on a sled.
]=]
function FlightCompanionHelper.ResolveRider(Owner: Player): (BasePart?, WeldConstraint?)
	const Character = Owner.Character
	const Root = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
	const HumanoidObj = if Character then Character:FindFirstChildOfClass("Humanoid") else nil
	if
		not Root
		or not Root:IsA("BasePart")
		or not Root:IsDescendantOf(Workspace)
		or not HumanoidObj
		or HumanoidObj.Health <= 0
	then
		return nil, nil
	end

	const WeldInst = Root:FindFirstChild("SledRiderWeld")
	const Mounted = if WeldInst and WeldInst:IsA("WeldConstraint") then WeldInst else nil
	const Phase = Owner:GetAttribute("UiRunPhase")
	if not Mounted and not Root:FindFirstChild("GlideSession") and Phase ~= "sliding" and Phase ~= "gliding" then
		return nil, nil
	end
	return Root, Mounted
end

--[=[
	Collects pilot, sled, glider, and booster oriented bounding boxes in the pilot flight frame.
	@param Root BasePart -- Rider HumanoidRootPart.
	@param Sled BasePart? -- Active sled root part.
	@param Glider Instance? -- EquippedGlider visual model.
	@param Booster Instance? -- EquippedBooster visual model.
	@param SelectedBoosterId string? -- Player EquippedBoosterId attribute.
	@param Sliding boolean -- Whether the rider is currently in the ramp slide phase.
	@return { Box } -- Oriented bounding boxes in flight-frame coordinates.
]=]
function FlightCompanionHelper.CollectGeometry(
	Root: BasePart,
	Sled: BasePart?,
	Glider: Instance?,
	Booster: Instance?,
	SelectedBoosterId: string?,
	Sliding: boolean
): { Box }
	const Result = {} :: { Box }
	const DisplayOffset = SlidePresentation.offset(Root)
	const Axes = (Root.CFrame + DisplayOffset) * CFrame.Angles(math.pi / 2, 0, 0)

	const function AddPart(Part: BasePart, Transform: CFrame?)
		if Part ~= Root and Part.Transparency >= 1 then
			return
		end
		const WorldFrame = if Part == Root then Part.CFrame + DisplayOffset else Part.CFrame
		const RelativeFrame = Axes:ToObjectSpace(if Transform then Transform * WorldFrame else WorldFrame)
		table.insert(Result, {
			frame = RelativeFrame,
			half = Part.Size / 2,
		})
	end

	AddPart(Root, nil)
	const CharacterParent = Root.Parent
	if CharacterParent then
		for _, Child: Instance in CharacterParent:GetChildren() do
			if Child:IsA("BasePart") and Child ~= Root then
				AddPart(Child, nil)
			end
		end
	end

	const VisualSources: { Instance? } = {
		if Sled then Sled:FindFirstChild("SledVisual") else nil,
		Glider,
		Booster,
	}
	for _, Source: Instance? in VisualSources do
		if Source then
			for _, Descendant: Instance in Source:GetDescendants() do
				if Descendant:IsA("BasePart") then
					AddPart(Descendant, nil)
				end
			end
		end
	end

	if Sled and not Glider and not Sliding then
		const GliderId = Sled:GetAttribute("GliderId")
		const Templates = ReplicatedStorage:FindFirstChild("Gliders")
		const Upcoming = if type(GliderId) == "string" and Templates then Templates:FindFirstChild(GliderId) else nil
		const MountAtt = if Upcoming then Upcoming:FindFirstChild("GliderMount", true) else nil
		if Upcoming and Upcoming:GetAttribute("FlightFrame") == true and MountAtt and MountAtt:IsA("Attachment") then
			local Transform = Axes * MountAtt.WorldCFrame:Inverse()
			if SelectedBoosterId and (GliderId == "kite" or GliderId == "Wings") then
				const Packs = ReplicatedStorage:FindFirstChild("BoosterTemplates")
				const Pack = if Packs then Packs:FindFirstChild(SelectedBoosterId) else nil
				const BoosterSize = if Pack then Pack:GetAttribute("BoosterSize") else nil
				if typeof(BoosterSize) == "Vector3" then
					const ShiftDepth = if GliderId == "Wings" then BoosterSize.Z else math.max(0, BoosterSize.Z - 0.5)
					Transform -= Root.CFrame.LookVector * ShiftDepth
				end
			end
			for _, Descendant: Instance in Upcoming:GetDescendants() do
				if Descendant:IsA("BasePart") then
					AddPart(Descendant, Transform)
				end
			end
		end
	end

	return Result
end

--[=[
	Finds the closest non-overlapping lateral formation offset outside all vessel bounding boxes.
	@param Boxes { Box } -- Vessel bounding boxes in flight-frame coordinates.
	@param Radius number -- Companion bounding sphere radius.
	@param PilotWidth number -- Pilot root X width.
	@param SlideHeight number? -- Optional elevated Y plane used while mounted on a ramp sled.
	@return Vector3 -- Local formation offset in flight-frame space.
]=]
function FlightCompanionHelper.FormationOffset(
	Boxes: { Box },
	Radius: number,
	PilotWidth: number,
	SlideHeight: number?
): Vector3
	local Best = Vector3.new(-math.huge, 0, FORMATION_BACK)
	const Back = if SlideHeight then SLIDE_BACK else FORMATION_BACK
	const Heights: { number } = if SlideHeight then { SlideHeight } else { 0, -4.5, 4.5 }
	const Padding = Vector3.one * (Radius + FORMATION_GAP)

	for _, HeightY: number in Heights do
		const Occupied = {} :: { Vector2 }
		for _, EntryBox: Box in Boxes do
			const Low, High = BoxInterval(EntryBox.frame, EntryBox.half + Padding, HeightY, Back)
			if Low and High then
				table.insert(Occupied, Vector2.new(Low, High))
			end
		end
		table.sort(Occupied, function(Left: Vector2, Right: Vector2): boolean
			return Left.Y > Right.Y
		end)
		local CandidateX = -PilotWidth / 2 - Radius - FORMATION_GAP
		for _, Obstacle: Vector2 in Occupied do
			if CandidateX >= Obstacle.X and CandidateX <= Obstacle.Y then
				CandidateX = Obstacle.X - FORMATION_GAP
			end
		end
		const Candidate = Vector3.new(CandidateX, HeightY, Back)
		if Candidate.Magnitude < Best.Magnitude then
			Best = Candidate
		end
	end
	return Best
end

--[=[
	Records a rotation sample and evaluates the time-delayed companion orientation.
	@param Samples { Sample } -- Ring buffer of recent rotation samples.
	@param Rotation CFrame -- Current pilot rotation frame.
	@param Now number -- Monotonic timestamp in seconds.
	@return CFrame -- Interpolated delayed rotation CFrame.
]=]
function FlightCompanionHelper.SampleDelayedRotation(Samples: { Sample }, Rotation: CFrame, Now: number): CFrame
	if #Samples > 0 and Now <= Samples[#Samples].time then
		table.clear(Samples)
	end
	table.insert(Samples, { time = Now, rotation = Rotation })
	const TargetTime = Now - DELAY_SECONDS
	while #Samples > 2 and Samples[2].time <= TargetTime do
		table.remove(Samples, 1)
	end
	while #Samples > 64 do
		table.remove(Samples, 3)
	end
	const First = Samples[1]
	const Second = Samples[2]
	if not Second or TargetTime <= First.time then
		return First.rotation
	end
	const Alpha = math.clamp((TargetTime - First.time) / (Second.time - First.time), 0, 1)
	return First.rotation:Lerp(Second.rotation, Alpha)
end

return FlightCompanionHelper
