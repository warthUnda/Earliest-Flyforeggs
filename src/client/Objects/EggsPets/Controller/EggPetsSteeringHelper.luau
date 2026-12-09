--!strict
--!native
--!optimize 2

-- Libraries --
const EggPetsStateHelper = require(script.Parent.EggPetsStateHelper)
const EggPetsObstacleHelper = require(script.Parent.EggPetsObstacleHelper)

-- Configs --
const GOLDEN_ANGLE = 2.3999632297
const DECISION_STEP_SECONDS = 0.2
const ROAM_STEP_SPEED = 0.8
const DETOUR_ANGLES = {
	math.pi * 0.25,
	-math.pi * 0.25,
	math.pi * 0.5,
	-math.pi * 0.5,
	math.pi * 0.75,
	-math.pi * 0.75,
	math.pi,
}

export type SteeringContext = {
	InwardLocal: Vector3,
	GoalDelta: Vector3,
	DesiredYaw: number,
	IsDetourCommitted: boolean,
	IsAirborne: boolean,
	IsFlying: boolean,
	FloorY: number,
	VerticalStep: number,
	StartPenetration: number,
	ServerNow: number,
}

-- Tables --
const EggPetsSteeringHelper = {
	DECISION_STEP_SECONDS = DECISION_STEP_SECONDS,
	ROAM_STEP_SPEED = ROAM_STEP_SPEED,
}

-- Functions --
-- ============================================================================
-- 1. NEIGHBOR SEPARATION, GOAL SELECTION & DETOUR PROBING
-- ============================================================================

--[=[
	Computes reciprocal horizontal steering separation from other roaming pets on the same station plate.

	@param Pet Station pet visual record.
	@return Clamped horizontal avoidance vector (magnitude `<= 0.45`).
]=]
function EggPetsSteeringHelper.ComputeRoamSeparation(Pet: EggPetsStateHelper.StationPetVisual): Vector3
	local TotalForce = Vector3.zero
	const SelfVelocity = (Pet.target - Pet.from) / DECISION_STEP_SECONDS

	for _, OtherPet in EggPetsStateHelper.Pets do
		if OtherPet == Pet or OtherPet.plate ~= Pet.plate or OtherPet.mode ~= "Roaming" or not OtherPet.model.Parent then
			continue
		end
		const Offset = Pet.position - OtherPet.position
		const VerticalGap = math.abs(Offset.Y + Pet.flightLift - OtherPet.flightLift)
		if VerticalGap > (Pet.boxSize.Y + OtherPet.boxSize.Y) * 0.5 + 1 then
			continue
		end

		const Horizontal = Vector3.new(Offset.X, 0, Offset.Z)
		const OtherVelocity = if OtherPet.greeting
			then Vector3.zero
			else (OtherPet.target - OtherPet.from) / DECISION_STEP_SECONDS
		const RawRelative = SelfVelocity - OtherVelocity
		const RelativeHorizontal = Vector3.new(RawRelative.X, 0, RawRelative.Z)
		const SpeedSquared = RelativeHorizontal:Dot(RelativeHorizontal)
		const Lookahead = if SpeedSquared > 0.01
			then math.clamp(-Horizontal:Dot(RelativeHorizontal) / SpeedSquared, 0, 1.5)
			else 0

		const Predicted = Horizontal + RelativeHorizontal * Lookahead
		const Distance = Predicted.Magnitude
		const Spacing = math.clamp(Pet.radius * 0.45, 1.5, 6) + math.clamp(OtherPet.radius * 0.45, 1.5, 6) + 0.5
		if Distance >= Spacing * 1.8 then
			continue
		end

		local AwayDir: Vector3
		if Lookahead > 0 and Distance < Spacing * 0.5 then
			AwayDir = Vector3.new(-RelativeHorizontal.Z, 0, RelativeHorizontal.X).Unit
			if Distance > 0.1 and Predicted:Dot(AwayDir) < 0 then
				AwayDir = -AwayDir
			end
		elseif Distance > 0.01 then
			AwayDir = Predicted / Distance
		else
			const PairSeed = ((tonumber(Pet.record.Name) or 0) + (tonumber(OtherPet.record.Name) or 0)) * GOLDEN_ANGLE
			const Sign = if Pet.record.Name < OtherPet.record.Name then 1 else -1
			AwayDir = Vector3.new(math.cos(PairSeed), 0, math.sin(PairSeed)) * Sign
		end
		TotalForce += AwayDir * ((Spacing * 1.8 - Distance) / Spacing * 2.5)
	end

	return if TotalForce.Magnitude > 0.45 then TotalForce.Unit * 0.45 else TotalForce
end

--[=[
	Selects or retains an unobstructed plate-local roam destination inside `AreaPart`.

	@param Pet Station pet visual record.
	@param AreaPart Active bounding `BasePart` (`GrowPatch` or `PlayerPlate`).
	@param LimitX Half-width roam limit in studs.
	@param LimitZ Half-depth roam limit in studs.
	@param FloorY Plate floor height in object space.
	@param ServerNow Current synchronized server timestamp.
	@param IsFlying Whether flight lift is active.
	@return Selected plate-local goal `Vector3`.
]=]
function EggPetsSteeringHelper.EnsureRoamGoal(
	Pet: EggPetsStateHelper.StationPetVisual,
	AreaPart: BasePart,
	LimitX: number,
	LimitZ: number,
	FloorY: number,
	ServerNow: number,
	IsFlying: boolean
): Vector3
	const CurrentGoal = Pet.roamGoal
	if
		CurrentGoal
		and ServerNow < (Pet.roamGoalUntil or 0)
		and Vector2.new(CurrentGoal.X - Pet.position.X, CurrentGoal.Z - Pet.position.Z).Magnitude >= 2
	then
		return CurrentGoal
	end

	const PetIdentity = tonumber(Pet.record.Name) or 0
	local SelectedGoal = Pet.position
	for Attempt = 0, 7 do
		const Phase = ServerNow * (0.16 + (PetIdentity % 17) * 0.0025) + (PetIdentity + Attempt) * GOLDEN_ANGLE
		const AreaGoalWorld = AreaPart.CFrame:PointToWorldSpace(
			Vector3.new(math.sin(Phase) * LimitX, 0, math.sin(Phase * 1.31) * LimitZ)
		)
		const PlateLocalGoal = Pet.plate.CFrame:PointToObjectSpace(AreaGoalWorld)
		const Candidate = Vector3.new(PlateLocalGoal.X, FloorY, PlateLocalGoal.Z)
		const CandidateBox = EggPetsObstacleHelper.NavigationBox(Pet, Candidate, Pet.yaw, IsFlying)
		if not EggPetsObstacleHelper.HasObstacle(Pet, CandidateBox) then
			SelectedGoal = Candidate
			break
		end
	end

	Pet.roamGoal = SelectedGoal
	Pet.roamGoalUntil = ServerNow + math.max(15, (SelectedGoal - Pet.position).Magnitude * 0.5)
	return SelectedGoal
end

--[=[
	Solves the next validated target position and yaw across escape, boundary recovery, turn, detour, and retreat stages.

	@param Pet Station pet visual record.
	@param Context Per-tick steering parameters.
]=]
function EggPetsSteeringHelper.SolveRoamTarget(Pet: EggPetsStateHelper.StationPetVisual, Context: SteeringContext)
	local NextTarget: Vector3? = nil
	local NextYaw = Pet.yaw
	local WasBlocked = false

	const EscapePoint = Pet.escapeTarget
	if EscapePoint then
		const EscapeDelta = EscapePoint - Pet.position
		if EscapeDelta.Magnitude > 0.01 then
			NextTarget = EggPetsObstacleHelper.RoamStep(
				Pet,
				EscapeDelta.Unit,
				Context.IsAirborne,
				math.min(ROAM_STEP_SPEED, EscapeDelta.Magnitude),
				Context.StartPenetration,
				Pet.yaw
			)
		end
		if not NextTarget then
			Pet.escapeTarget = nil
			Pet.escapeQuery = nil
		end
	end

	if NextTarget then
		Pet.detourYaw = nil
		Pet.retreatUntil = 0
	elseif Context.InwardLocal.Magnitude > 0.01 then
		NextTarget = EggPetsObstacleHelper.RoamStep(
			Pet,
			Context.InwardLocal.Unit,
			Context.IsAirborne,
			math.min(ROAM_STEP_SPEED, Context.InwardLocal.Magnitude),
			Context.StartPenetration,
			Pet.yaw
		)
		WasBlocked = NextTarget == nil
		Pet.roamGoal = nil
		Pet.detourYaw = nil
		Pet.retreatUntil = 0
		Pet.avoidance = Vector3.zero
	elseif Context.ServerNow < Pet.retreatUntil then
		const ReverseDir = Vector3.new(math.sin(Pet.yaw), 0, math.cos(Pet.yaw))
		NextTarget = EggPetsObstacleHelper.RoamStep(
			Pet,
			ReverseDir,
			Context.IsAirborne,
			ROAM_STEP_SPEED * 0.75,
			Context.StartPenetration,
			Pet.yaw
		)
		if not NextTarget then
			Pet.retreatUntil = 0
		end
	else
		NextTarget, NextYaw, WasBlocked = EggPetsObstacleHelper.RoamTurn(
			Pet,
			Context.DesiredYaw,
			Context.IsAirborne,
			Context.VerticalStep,
			math.min(ROAM_STEP_SPEED, Context.GoalDelta.Magnitude),
			Context.StartPenetration
		)
	end

	if WasBlocked and (not Context.IsDetourCommitted or not NextTarget) then
		for _, RelativeAngle: number in ipairs(DETOUR_ANGLES) do
			const DetourYaw = Context.DesiredYaw + Pet.detourSide * RelativeAngle
			const ProbeDir = Vector3.new(-math.sin(DetourYaw), 0, -math.cos(DetourYaw))
			if EggPetsObstacleHelper.RoamStep(Pet, ProbeDir, Context.IsAirborne, ROAM_STEP_SPEED, Context.StartPenetration) then
				const Candidate, CandidateYaw = EggPetsObstacleHelper.RoamTurn(
					Pet,
					DetourYaw,
					Context.IsAirborne,
					Context.VerticalStep,
					ROAM_STEP_SPEED,
					Context.StartPenetration
				)
				if Candidate then
					Pet.detourYaw = DetourYaw
					Pet.detourUntil = Context.ServerNow + 3.2
					NextTarget = Candidate
					NextYaw = CandidateYaw
					break
				end
			end
		end
	end

	if WasBlocked and (not NextTarget or (NextTarget - Pet.position).Magnitude < 0.01) then
		const ReverseDir = Vector3.new(math.sin(Pet.yaw), 0, math.cos(Pet.yaw))
		const RetreatTarget = EggPetsObstacleHelper.RoamStep(
			Pet,
			ReverseDir,
			Context.IsAirborne,
			ROAM_STEP_SPEED * 0.75,
			Context.StartPenetration,
			Pet.yaw
		)
		if RetreatTarget then
			NextTarget = RetreatTarget
			NextYaw = Pet.yaw
			Pet.retreatUntil = Context.ServerNow + 0.8
			Pet.detourYaw = Pet.yaw + Pet.detourSide * math.pi * 0.5
			Pet.detourUntil = Context.ServerNow + 3.2
		end
	end

	if not NextTarget and Context.IsFlying and Pet.position.Y < Context.FloorY + 30 then
		NextTarget = EggPetsObstacleHelper.RoamStep(Pet, Vector3.yAxis, true, ROAM_STEP_SPEED, Context.StartPenetration)
	end

	if NextTarget then
		Pet.target = NextTarget
		Pet.targetYaw = NextYaw
	end
end

return EggPetsSteeringHelper
