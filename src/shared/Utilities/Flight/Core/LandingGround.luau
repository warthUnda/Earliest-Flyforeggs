--!strict
--!native
--!optimize 2

-- Services --
const Workspace = game:GetService("Workspace") :: Workspace

-- Configs --
const CLEARANCE_PAD = 0.1
const PROBE_MARGIN = 0.25
const MIN_SUPPORT_NORMAL_Y = 0.5
const SLOPE_REACH_SCALE = math.sqrt(3)

-- Tables --
const LandingGround = {}

-- Local Functions --
const function BuildRingExcludedParams(Parameters: RaycastParams, RingsFolder: Instance): RaycastParams
	const RetryParams = RaycastParams.new()
	const Includes = Parameters.IncludeInstances
	const Excluded = table.clone(Parameters.ExcludeInstances or {})
	if Includes ~= nil then
		-- Normalize includes so the excluded ring folder overrides its included children.
		RetryParams.FilterType = Enum.RaycastFilterType.Include
		RetryParams.FilterDescendantsInstances = Includes
		if Parameters.FilterType == Enum.RaycastFilterType.Exclude then
			for _, TargetInstance: Instance in ipairs(Parameters.FilterDescendantsInstances) do
				table.insert(Excluded, TargetInstance)
			end
		end
	else
		RetryParams.FilterType = Parameters.FilterType
		RetryParams.FilterDescendantsInstances = Parameters.FilterDescendantsInstances
	end

	table.insert(Excluded, RingsFolder)
	RetryParams.ExcludeInstances = Excluded
	RetryParams.IgnoreWater = Parameters.IgnoreWater
	RetryParams.CollisionGroup = Parameters.CollisionGroup
	RetryParams.RespectCanCollide = Parameters.RespectCanCollide
	RetryParams.BruteForceAllSlow = Parameters.BruteForceAllSlow
	return RetryParams
end

-- Functions --

-- ============================================================================
-- 1. AVATAR STAND HEIGHT & FOOTPRINT CLEARANCE
-- ============================================================================

--[=[
	Computes standing root height above ground for R6 and R15 avatars.
	@param character Model -- Avatar character model.
	@param root BasePart -- HumanoidRootPart instance.
	@param humanoid Humanoid -- Character humanoid.
	@return number -- Standing vertical offset from ground to root center.
]=]
function LandingGround.standHeight(character: Model, root: BasePart, humanoid: Humanoid): number
	local Height = root.Size.Y / 2 + humanoid.HipHeight
	const LeftLeg = character:FindFirstChild("Left Leg")
	if humanoid.RigType == Enum.HumanoidRigType.R6 and LeftLeg and LeftLeg:IsA("BasePart") then
		Height += LeftLeg.Size.Y
	end
	return Height
end

--[=[
	Computes bottom clearance along a ground normal and horizontal footprint reach for direct character body parts.
	@param root BasePart -- HumanoidRootPart reference part.
	@param parts { Instance } -- Cached direct children of the character model.
	@param normal Vector3 -- Surface normal vector (must have Normal.Y > 0).
	@return (number, number) -- Vertical clearance along normal and horizontal reach.
]=]
function LandingGround.clearance(root: BasePart, parts: { Instance }, normal: Vector3): (number, number)
	local MaxClearance = 0
	local MaxReach = 0
	const RootParent = root.Parent
	const RootPos = root.Position

	for _, Candidate: Instance in ipairs(parts) do
		if not Candidate:IsA("BasePart") or Candidate.Parent ~= RootParent then
			continue
		end

		const Frame = Candidate.CFrame
		const HalfSize = Candidate.Size / 2
		const NormalExtent = math.abs(Frame.RightVector:Dot(normal)) * HalfSize.X
			+ math.abs(Frame.UpVector:Dot(normal)) * HalfSize.Y
			+ math.abs(Frame.LookVector:Dot(normal)) * HalfSize.Z
		const Offset = RootPos - Candidate.Position
		MaxClearance = math.max(MaxClearance, (Offset:Dot(normal) + NormalExtent) / normal.Y)

		const Width = math.abs(Frame.RightVector.X) * HalfSize.X
			+ math.abs(Frame.UpVector.X) * HalfSize.Y
			+ math.abs(Frame.LookVector.X) * HalfSize.Z
		const Depth = math.abs(Frame.RightVector.Z) * HalfSize.X
			+ math.abs(Frame.UpVector.Z) * HalfSize.Y
			+ math.abs(Frame.LookVector.Z) * HalfSize.Z
		MaxReach = math.max(MaxReach, math.abs(Offset.X) + Width + math.abs(Offset.Z) + Depth)
	end

	return MaxClearance + CLEARANCE_PAD, MaxReach
end

-- ============================================================================
-- 2. GROUND PROBING & CONTACT VALIDATION
-- ============================================================================

--[=[
	Casts a downward ground probe from above the highest recent pose, ignoring physical ring props.
	@param position Vector3 -- Current root position.
	@param previous Vector3 -- Previous root position.
	@param clearance number -- Vertical body clearance.
	@param travel number -- Additional downward search travel.
	@param parameters RaycastParams -- Base collision raycast parameters.
	@return RaycastResult? -- Walkable ground hit (Normal.Y > 0.5), or nil.
]=]
function LandingGround.probe(
	position: Vector3,
	previous: Vector3,
	clearance: number,
	travel: number,
	parameters: RaycastParams
): RaycastResult?
	-- Start above the last observed pose so rays never start inside grass above buried stone.
	const TopY = math.max(position.Y, previous.Y) + clearance
	const BottomY = position.Y - clearance - PROBE_MARGIN - travel
	const Origin = Vector3.new(position.X, TopY, position.Z)
	const Direction = Vector3.new(0, BottomY - TopY, 0)
	local Hit = Workspace:Raycast(Origin, Direction, parameters)

	if Hit then
		const RingsFolder = Workspace:FindFirstChild("SpawnedRings")
		if RingsFolder and Hit.Instance:IsDescendantOf(RingsFolder) then
			const RetryParams = BuildRingExcludedParams(parameters, RingsFolder)
			Hit = Workspace:Raycast(Origin, Direction, RetryParams)
		end
	end

	return if Hit and Hit.Normal.Y > MIN_SUPPORT_NORMAL_Y then Hit else nil
end

--[=[
	Tests whether the character root has reached true landing contact with walkable ground.
	@param root BasePart -- HumanoidRootPart instance.
	@param previous Vector3 -- Previous step root position.
	@param parts { Instance } -- Cached direct character children.
	@param travel number -- Frame vertical travel distance.
	@param parameters RaycastParams -- Ground raycast parameters.
	@return (RaycastResult?, number) -- Confirmed ground hit (if within true contact clearance) and resolved clearance.
]=]
function LandingGround.contact(
	root: BasePart,
	previous: Vector3,
	parts: { Instance },
	travel: number,
	parameters: RaycastParams
): (RaycastResult?, number)
	local Clearance: number, Reach: number = LandingGround.clearance(root, parts, Vector3.yAxis)
	const SearchTravel = travel + SLOPE_REACH_SCALE * Reach
	const Hit = LandingGround.probe(root.Position, previous, Clearance, SearchTravel, parameters)
	if not Hit then
		return nil, Clearance
	end

	Clearance = LandingGround.clearance(root, parts, Hit.Normal)
	if root.Position.Y - Hit.Position.Y <= Clearance + PROBE_MARGIN then
		return Hit, Clearance
	end

	return nil, Clearance
end

return table.freeze(LandingGround)
