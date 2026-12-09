--!strict
--!native
--!optimize 2

-- Services --
const Workspace = game:GetService("Workspace") :: Workspace

-- Libraries --
const EggPetsStateHelper = require(script.Parent.EggPetsStateHelper)

-- Configs --
type ExpandedObstacleBox = {
	Center: Vector3,
	Extent: Vector3,
}

-- Tables --
const EggPetsObstacleHelper = {}

-- Local Functions --
const function ResolveObstacleRoot(Pet: EggPetsStateHelper.StationPetVisual, HitPart: BasePart): Instance
	local RootInstance: Instance = HitPart
	while RootInstance.Parent and RootInstance.Parent ~= Pet.plate and RootInstance.Parent ~= Workspace do
		RootInstance = RootInstance.Parent
	end
	return if RootInstance.Parent == Pet.plate then RootInstance else HitPart
end

const function ComputeObstacleBounds(BoxFrame: CFrame, ObstacleFrame: CFrame, Size: Vector3): (Vector3, Vector3)
	const Relative = BoxFrame:ToObjectSpace(ObstacleFrame)
	const Half = Size * 0.5
	const Extent = Vector3.new(
		math.abs(Relative.RightVector.X) * Half.X
			+ math.abs(Relative.UpVector.X) * Half.Y
			+ math.abs(Relative.LookVector.X) * Half.Z,
		math.abs(Relative.RightVector.Y) * Half.X
			+ math.abs(Relative.UpVector.Y) * Half.Y
			+ math.abs(Relative.LookVector.Y) * Half.Z,
		math.abs(Relative.RightVector.Z) * Half.X
			+ math.abs(Relative.UpVector.Z) * Half.Y
			+ math.abs(Relative.LookVector.Z) * Half.Z
	)
	return Relative.Position, Extent
end

-- Functions --
-- ============================================================================
-- 1. ORIENTED NAVIGATION BOX & COLLISION SOLVERS
-- ============================================================================

--[=[
	Computes the world-space oriented bounding box `CFrame` for a station pet at a candidate pose.

	@param Pet Station pet visual record.
	@param LocalPosition Plate-local position.
	@param Yaw Plate-local yaw angle.
	@param IsFlying Whether flight lift is applied.
	@param LeanAngle Optional pitch lean angle in radians.
	@return World-space navigation box `CFrame`.
]=]
function EggPetsObstacleHelper.NavigationBox(
	Pet: EggPetsStateHelper.StationPetVisual,
	LocalPosition: Vector3,
	Yaw: number,
	IsFlying: boolean,
	LeanAngle: number?
): CFrame
	const VerticalOffset = Pet.bottom + 0.1 + (if IsFlying then Pet.flightLift else 0)
	return Pet.plate.CFrame
		* CFrame.new(LocalPosition + Vector3.new(0, VerticalOffset, 0))
		* CFrame.Angles(-(LeanAngle or 0), Yaw, 0)
		* CFrame.new(Pet.boxOffset)
end

--[=[
	Checks whether any collidable station obstacle overlaps the pet's navigation box.

	@param Pet Station pet visual record.
	@param BoxFrame World-space navigation box `CFrame`.
	@return True when overlapping a non-plate obstacle.
]=]
function EggPetsObstacleHelper.HasObstacle(Pet: EggPetsStateHelper.StationPetVisual, BoxFrame: CFrame): boolean
	for _, HitPart: BasePart in ipairs(Workspace:GetPartBoundsInBox(BoxFrame, Pet.boxSize, Pet.obstacleQuery)) do
		if HitPart ~= Pet.plate then
			return true
		end
	end
	return false
end

--[=[
	Computes how many studs a navigation box extends outside the pet's active roam area (`GrowPatch` or `PlayerPlate`).

	@param Pet Station pet visual record.
	@param BoxFrame World-space navigation box `CFrame`.
	@return Non-negative overflow distance sum across X and Z.
]=]
function EggPetsObstacleHelper.BoundaryOverflow(Pet: EggPetsStateHelper.StationPetVisual, BoxFrame: CFrame): number
	const AreaPart = EggPetsStateHelper.RoamArea(Pet)
	const Relative = AreaPart.CFrame:ToObjectSpace(BoxFrame)
	const HalfBox = Pet.boxSize * 0.5
	const ExtentX = math.abs(Relative.RightVector.X) * HalfBox.X + math.abs(Relative.LookVector.X) * HalfBox.Z
	const ExtentZ = math.abs(Relative.RightVector.Z) * HalfBox.X + math.abs(Relative.LookVector.Z) * HalfBox.Z
	return math.max(0, math.abs(Relative.X) + ExtentX + 0.25 - AreaPart.Size.X * 0.5)
		+ math.max(0, math.abs(Relative.Z) + ExtentZ + 0.25 - AreaPart.Size.Z * 0.5)
end

--[=[
	Measures overlap volume + exit depth against station obstacles, rejecting entry into new obstacles during escape.

	@param Pet Station pet visual record.
	@param BoxFrame World-space navigation box `CFrame`.
	@param ShouldRefresh Whether to rebuild `escapeParts` when not actively escaping.
	@return Penetration score (`0` when clear, `math.huge` when touching an unrecorded obstacle).
]=]
function EggPetsObstacleHelper.ComputePenetration(
	Pet: EggPetsStateHelper.StationPetVisual,
	BoxFrame: CFrame,
	ShouldRefresh: boolean?
): number
	const ShouldRebuild = ShouldRefresh ~= false and not Pet.escapeTarget
	if ShouldRebuild then
		table.clear(Pet.escapeParts)
	end

	local TotalScore = 0
	const HalfBox = Pet.boxSize * 0.5
	for _, HitPart: BasePart in ipairs(Workspace:GetPartBoundsInBox(BoxFrame, Pet.boxSize, Pet.obstacleQuery)) do
		if HitPart == Pet.plate then
			continue
		end
		const RootObstacle = ResolveObstacleRoot(Pet, HitPart)
		if ShouldRebuild then
			Pet.escapeParts[RootObstacle] = true
		elseif not Pet.escapeParts[RootObstacle] then
			return math.huge
		end

		const RelativePos, Extent = ComputeObstacleBounds(BoxFrame, HitPart.CFrame, HitPart.Size)
		const LowCorner = (-HalfBox):Max(RelativePos - Extent)
		const HighCorner = HalfBox:Min(RelativePos + Extent)
		const Overlap = (HighCorner - LowCorner):Max(Vector3.zero)
		const AbsRelative = Vector3.new(math.abs(RelativePos.X), math.abs(RelativePos.Y), math.abs(RelativePos.Z))
		const Separation = HalfBox + Extent - AbsRelative
		const ExitDepth = if Pet.flightLift > 0
			then math.min(Separation.X, Separation.Y, Separation.Z)
			else math.min(Separation.X, Separation.Z)
		TotalScore += Overlap.X * Overlap.Y * Overlap.Z + math.max(0, ExitDepth)
	end

	return TotalScore
end

--[=[
	Plans a shortest clear 8-direction horizontal escape target out of overlapping station props.

	@param Pet Station pet visual record.
	@param IsFlying Whether flight lift is active.
]=]
function EggPetsObstacleHelper.PlanEscape(Pet: EggPetsStateHelper.StationPetVisual, IsFlying: boolean)
	const CurrentBox = EggPetsObstacleHelper.NavigationBox(Pet, Pet.position, Pet.yaw, IsFlying)
	const ExpandedBoxes = {} :: { ExpandedObstacleBox }
	const SeenShapes = {} :: { [Instance]: boolean }

	for _, HitPart: BasePart in ipairs(Workspace:GetPartBoundsInBox(CurrentBox, Pet.boxSize, Pet.obstacleQuery)) do
		if HitPart == Pet.plate then
			continue
		end
		const RootObstacle = ResolveObstacleRoot(Pet, HitPart)
		const ShapeInstance = if RootObstacle:IsA("Model") and RootObstacle.Name ~= "Fence"
			then RootObstacle
			else HitPart
		if SeenShapes[ShapeInstance] then
			continue
		end
		SeenShapes[ShapeInstance] = true

		local ShapeFrame: CFrame
		local ShapeSize: Vector3
		if ShapeInstance:IsA("Model") then
			ShapeFrame, ShapeSize = ShapeInstance:GetBoundingBox()
		else
			const ShapePart = ShapeInstance :: BasePart
			ShapeFrame = ShapePart.CFrame
			ShapeSize = ShapePart.Size
		end

		const Center, Extent = ComputeObstacleBounds(CurrentBox, ShapeFrame, ShapeSize)
		table.insert(ExpandedBoxes, {
			Center = Center,
			Extent = Extent + Pet.boxSize * 0.5,
		})
	end

	const IgnoreList = table.clone(Pet.moveQuery.FilterDescendantsInstances)
	for RootObstacle in Pet.escapeParts do
		table.insert(IgnoreList, RootObstacle)
	end
	const EscapeQuery = RaycastParams.new()
	EscapeQuery.FilterDescendantsInstances = IgnoreList
	EscapeQuery.RespectCanCollide = true
	EscapeQuery.CollisionGroup = "PetMovement"

	local BestDistance = math.huge
	for DirectionIndex = 0, 7 do
		const Angle = DirectionIndex * math.pi * 0.25
		const PlateDirection = Vector3.new(math.cos(Angle), 0, math.sin(Angle))
		const WorldDirection = Pet.plate.CFrame:VectorToWorldSpace(PlateDirection)
		const BoxDirection = CurrentBox:VectorToObjectSpace(WorldDirection)

		local RequiredDistance = 0
		for _, Box in ipairs(ExpandedBoxes) do
			const DistX = if math.abs(BoxDirection.X) > 0.0001
				then (Box.Center.X + math.sign(BoxDirection.X) * Box.Extent.X) / BoxDirection.X
				else math.huge
			const DistZ = if math.abs(BoxDirection.Z) > 0.0001
				then (Box.Center.Z + math.sign(BoxDirection.Z) * Box.Extent.Z) / BoxDirection.Z
				else math.huge
			RequiredDistance = math.max(RequiredDistance, math.min(DistX, DistZ) + 0.3)
		end

		if RequiredDistance >= BestDistance then
			continue
		end

		const CandidatePos = Pet.position + PlateDirection * RequiredDistance
		const CandidateBox = EggPetsObstacleHelper.NavigationBox(Pet, CandidatePos, Pet.yaw, IsFlying)
		if
			EggPetsObstacleHelper.BoundaryOverflow(Pet, CandidateBox) == 0
			and not EggPetsObstacleHelper.HasObstacle(Pet, CandidateBox)
			and not Workspace:Blockcast(CurrentBox, Pet.boxSize, WorldDirection * RequiredDistance, EscapeQuery)
		then
			Pet.escapeTarget = CandidatePos
			Pet.escapeQuery = EscapeQuery
			BestDistance = RequiredDistance
		end
	end
end

--[=[
	Validates a single roam translation/rotation step against roam boundaries, penetration rules, and `Blockcast`.

	@param Pet Station pet visual record.
	@param Direction Plate-local unit step direction.
	@param IsFlying Whether flight lift is active.
	@param StepDistance Translation distance in studs.
	@param StartPenetration Penetration score at current pose.
	@param ForcedFacing Optional explicit yaw override.
	@return Validated plate-local target position, or `nil` if blocked.
]=]
function EggPetsObstacleHelper.RoamStep(
	Pet: EggPetsStateHelper.StationPetVisual,
	Direction: Vector3,
	IsFlying: boolean,
	StepDistance: number,
	StartPenetration: number,
	ForcedFacing: number?
): Vector3?
	const CandidatePos = Pet.position + Direction * StepDistance
	const CandidateYaw = if ForcedFacing ~= nil
		then ForcedFacing
		elseif Vector2.new(Direction.X, Direction.Z).Magnitude > 0.01 then math.atan2(-Direction.X, -Direction.Z)
		else Pet.targetYaw

	const TargetBox = EggPetsObstacleHelper.NavigationBox(Pet, CandidatePos, CandidateYaw, IsFlying)
	const StartBox = EggPetsObstacleHelper.NavigationBox(Pet, Pet.position, Pet.yaw, IsFlying)
	const IsPureRotation = StepDistance <= 0.001

	const AfterOverflow = EggPetsObstacleHelper.BoundaryOverflow(Pet, TargetBox)
	if AfterOverflow > 0 then
		const BeforeOverflow = EggPetsObstacleHelper.BoundaryOverflow(Pet, StartBox)
		const Tolerance = if IsPureRotation then 0.001 else -0.001
		if BeforeOverflow == 0 or AfterOverflow > BeforeOverflow + Tolerance then
			return nil
		end
	end

	const CandidateOverlap = EggPetsObstacleHelper.ComputePenetration(Pet, TargetBox, false)
	const IsEscaping = Pet.escapeTarget ~= nil
		and ForcedFacing == Pet.yaw
		and (CandidatePos - Pet.escapeTarget).Magnitude < (Pet.position - Pet.escapeTarget).Magnitude - 0.001

	if
		CandidateOverlap == math.huge
		or (
			CandidateOverlap > 0
			and not IsEscaping
			and (
				StartPenetration == 0
				or (IsPureRotation and CandidateOverlap > StartPenetration + 0.001)
				or (not IsPureRotation and CandidateOverlap >= StartPenetration - 0.001)
			)
		)
	then
		return nil
	end

	const WorldTravel = TargetBox.Position - StartBox.Position
	const ActiveQuery = if IsEscaping then Pet.escapeQuery :: RaycastParams else Pet.moveQuery
	if
		WorldTravel.Magnitude > 0.001
		and not (IsPureRotation and StartPenetration > 0)
		and Workspace:Blockcast(StartBox, Pet.boxSize, WorldTravel, ActiveQuery)
	then
		return nil
	end

	return CandidatePos
end

--[=[
	Advances yaw toward `DesiredYaw` by up to 18 degrees and validates forward or in-place turning.

	@param Pet Station pet visual record.
	@param DesiredYaw Desired plate-local yaw angle.
	@param IsFlying Whether flight lift is active.
	@param VerticalStep Vertical step component.
	@param StepDistance Maximum forward distance.
	@param StartPenetration Penetration score at current pose.
	@return Validated target position (or `nil`), clamped next yaw, and whether forward travel was blocked.
]=]
function EggPetsObstacleHelper.RoamTurn(
	Pet: EggPetsStateHelper.StationPetVisual,
	DesiredYaw: number,
	IsFlying: boolean,
	VerticalStep: number,
	StepDistance: number,
	StartPenetration: number
): (Vector3?, number, boolean)
	const TurnDelta = math.atan2(math.sin(DesiredYaw - Pet.yaw), math.cos(DesiredYaw - Pet.yaw))
	const NextYaw = Pet.yaw + math.clamp(TurnDelta, -math.rad(18), math.rad(18))
	const ForwardDir = Vector3.new(-math.sin(NextYaw), VerticalStep, -math.cos(NextYaw)).Unit
	const ForwardTravel = StepDistance * math.max(0, math.cos(TurnDelta))

	local CandidatePos = EggPetsObstacleHelper.RoamStep(Pet, ForwardDir, IsFlying, ForwardTravel, StartPenetration)
	const WasBlocked = CandidatePos == nil
	if not CandidatePos then
		CandidatePos = EggPetsObstacleHelper.RoamStep(Pet, ForwardDir, IsFlying, 0, StartPenetration)
	end
	return CandidatePos, NextYaw, WasBlocked
end

return EggPetsObstacleHelper
