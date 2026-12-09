--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players

-- Libraries --
const EggPetsStateHelper = require(script.Parent.EggPetsStateHelper)
const EggPetsObstacleHelper = require(script.Parent.EggPetsObstacleHelper)
const EggPetsGreetingHelper = require(script.Parent.EggPetsGreetingHelper)
const EggPetsSteeringHelper = require(script.Parent.EggPetsSteeringHelper)

-- Configs --
const DECISION_STEP_SECONDS = EggPetsSteeringHelper.DECISION_STEP_SECONDS

-- Tables --
const EggPetsRoamHelper = {
	ComputeRoamSeparation = EggPetsSteeringHelper.ComputeRoamSeparation,
}

-- Local Functions --
const function TryUpdateOrStartGreeting(
	Pet: EggPetsStateHelper.StationPetVisual,
	ServerNow: number,
	IsFlying: boolean
)
	const OwnerId = Pet.record:GetAttribute("OwnerUserId") :: number
	const OwnerLocal = EggPetsGreetingHelper.ResolveOwnerPosition(Pet)
	const CoreRadius = Vector2.new(Pet.boxSize.X, Pet.boxSize.Z).Magnitude * 0.5
	const AreaPart = EggPetsStateHelper.RoamArea(Pet)
	const OwnerInArea = if OwnerLocal
		then AreaPart.CFrame:PointToObjectSpace(Pet.plate.CFrame:PointToWorldSpace(OwnerLocal))
		else nil

	const OrbitRadius = math.max(3.5, Pet.radius + 1, CoreRadius + 2)
	const RequiredMargin = OrbitRadius + EggPetsStateHelper.TurnClearance(Pet)
	const OrbitFits = OwnerLocal ~= nil
		and OwnerInArea ~= nil
		and math.abs(OwnerInArea.X) + RequiredMargin < AreaPart.Size.X * 0.5
		and math.abs(OwnerInArea.Z) + RequiredMargin < AreaPart.Size.Z * 0.5

	const CurrentAffectionate = EggPetsStateHelper.Affectionate[OwnerId]
	if
		CurrentAffectionate
		and (
			CurrentAffectionate.mode ~= "Roaming"
			or not CurrentAffectionate.model.Parent
			or not CurrentAffectionate.greeting
		)
	then
		EggPetsStateHelper.Affectionate[OwnerId] = nil
	end

	if Pet.greeting and (not OwnerLocal or not OrbitFits) then
		EggPetsGreetingHelper.ClearGreeting(Pet)
	end

	const NextAllowedAt = EggPetsStateHelper.NextAffection[OwnerId]
		or (ServerNow + EggPetsStateHelper.GREETING_INTERVAL)
	if
		not Pet.greeting
		and OwnerLocal
		and OrbitFits
		and ServerNow >= NextAllowedAt
		and not EggPetsStateHelper.Affectionate[OwnerId]
	then
		const OrbitCenter = Vector3.new(OwnerLocal.X, Pet.plate.Size.Y * 0.5, OwnerLocal.Z)
		const EntryAngle = math.atan2(Pet.position.Z - OwnerLocal.Z, Pet.position.X - OwnerLocal.X)
		const EntryPos = OrbitCenter
			+ Vector3.new(
				math.cos(EntryAngle) * OrbitRadius,
				Pet.position.Y - OrbitCenter.Y,
				math.sin(EntryAngle) * OrbitRadius
			)
		Pet.greeting = {
			phase = "Turn",
			started = ServerNow,
			from = Pet.position,
			yaw = Pet.yaw,
			center = OrbitCenter,
			entryAngle = EntryAngle,
			radius = OrbitRadius,
			approachSeconds = math.clamp((EntryPos - Pet.position).Magnitude / 18, 0.8, 3),
		}
		EggPetsStateHelper.NextAffection[OwnerId] = ServerNow + EggPetsStateHelper.GREETING_INTERVAL
		EggPetsStateHelper.Affectionate[OwnerId] = Pet

		const OwnerPlayer = Players:GetPlayerByUserId(OwnerId)
		const Character = OwnerPlayer and OwnerPlayer.Character
		const FilterList: { Instance } = if Character then { Pet.model, Character } else { Pet.model }
		Pet.moveQuery.FilterDescendantsInstances = FilterList
		Pet.obstacleQuery.FilterDescendantsInstances = FilterList
	end

	if Pet.greeting and not EggPetsGreetingHelper.IsGreetingPathClear(Pet, Pet.greeting, ServerNow, IsFlying) then
		EggPetsGreetingHelper.ClearGreeting(Pet)
	end
end

const function AdvanceRoamDecision(
	Pet: EggPetsStateHelper.StationPetVisual,
	ServerNow: number,
	IsFlying: boolean
)
	const AreaPart = EggPetsStateHelper.RoamArea(Pet)
	const EdgeInset = EggPetsStateHelper.TurnClearance(Pet) + 0.8
	const LimitX = math.max(0, AreaPart.Size.X * 0.5 - EdgeInset)
	const LimitZ = math.max(0, AreaPart.Size.Z * 0.5 - EdgeInset)
	const FloorY = Pet.plate.Size.Y * 0.5
	const GoalPosition =
		EggPetsSteeringHelper.EnsureRoamGoal(Pet, AreaPart, LimitX, LimitZ, FloorY, ServerNow, IsFlying)

	const IsAirborne = IsFlying or Pet.position.Y > FloorY + 0.2
	local GoalDelta = GoalPosition - Pet.position
	if not IsAirborne then
		GoalDelta = Vector3.new(GoalDelta.X, 0, GoalDelta.Z)
	end

	Pet.avoidance = Pet.avoidance:Lerp(EggPetsSteeringHelper.ComputeRoamSeparation(Pet), 1 - math.exp(-0.2 / 0.5))
	GoalDelta += Pet.avoidance * GoalDelta.Magnitude

	const AreaLocal = AreaPart.CFrame:PointToObjectSpace(Pet.plate.CFrame:PointToWorldSpace(Pet.position))
	const InwardWorld = AreaPart.CFrame:VectorToWorldSpace(
		Vector3.new(
			math.clamp(AreaLocal.X, -LimitX, LimitX) - AreaLocal.X,
			0,
			math.clamp(AreaLocal.Z, -LimitZ, LimitZ) - AreaLocal.Z
		)
	)
	const InwardLocal = Pet.plate.CFrame:VectorToObjectSpace(InwardWorld)
	if GoalDelta.Magnitude <= 0.01 and InwardLocal.Magnitude <= 0.01 then
		return
	end

	const StartBox = EggPetsObstacleHelper.NavigationBox(Pet, Pet.position, Pet.yaw, IsAirborne)
	const StartPenetration = EggPetsObstacleHelper.ComputePenetration(Pet, StartBox)
	if StartPenetration == 0 then
		Pet.escapeTarget = nil
		Pet.escapeQuery = nil
	elseif not Pet.escapeTarget and ServerNow >= (Pet.nextEscapeAt or 0) then
		Pet.nextEscapeAt = ServerNow + 0.8
		EggPetsObstacleHelper.PlanEscape(Pet, IsAirborne)
	end

	const IsDetourCommitted = Pet.detourYaw ~= nil and ServerNow < Pet.detourUntil
	const DesiredYaw = if IsDetourCommitted then Pet.detourYaw :: number else math.atan2(-GoalDelta.X, -GoalDelta.Z)
	const VerticalStep = if IsAirborne then math.clamp(GoalDelta.Y, -0.2, 0.2) else 0

	EggPetsSteeringHelper.SolveRoamTarget(Pet, {
		InwardLocal = InwardLocal,
		GoalDelta = GoalDelta,
		DesiredYaw = DesiredYaw,
		IsDetourCommitted = IsDetourCommitted,
		IsAirborne = IsAirborne,
		IsFlying = IsFlying,
		FloorY = FloorY,
		VerticalStep = VerticalStep,
		StartPenetration = StartPenetration,
		ServerNow = ServerNow,
	})
end

-- Functions --
-- ============================================================================
-- 1. STATION ROAM DECISION & INTERPOLATION STEP
-- ============================================================================

--[=[
	Advances a roaming station pet's decision tick, affectionate greeting orbit, and interpolated pose.

	@param Pet Station pet visual record.
	@param ServerNow Current synchronized server timestamp.
	@param DeltaTime Visual update delta time in seconds.
	@param IsFlying Whether the pet species hovers/flies.
	@return Pitch lean angle in radians (non-zero during greeting hops/orbits).
]=]
function EggPetsRoamHelper.StepRoam(
	Pet: EggPetsStateHelper.StationPetVisual,
	ServerNow: number,
	DeltaTime: number,
	IsFlying: boolean
): number
	if ServerNow < Pet.revealUntil then
		return 0
	end

	Pet.stepTime += DeltaTime
	if Pet.greeting then
		const OwnerLocal = EggPetsGreetingHelper.ResolveOwnerPosition(Pet)
		const NextCenter = if OwnerLocal then Vector3.new(OwnerLocal.X, Pet.plate.Size.Y * 0.5, OwnerLocal.Z) else nil
		if not NextCenter or (NextCenter - Pet.greeting.center).Magnitude > 5 then
			EggPetsGreetingHelper.ClearGreeting(Pet)
		else
			Pet.greeting.center = NextCenter
		end
	end

	if Pet.stepTime >= DECISION_STEP_SECONDS then
		if not Pet.greeting then
			Pet.position = Pet.target
			Pet.from = Pet.position
		end
		Pet.stepTime = 0
		TryUpdateOrStartGreeting(Pet, ServerNow, IsFlying)
		if not Pet.greeting then
			AdvanceRoamDecision(Pet, ServerNow, IsFlying)
		end
	end

	const ActiveGreeting = Pet.greeting
	if ActiveGreeting then
		const GreetingPos, GreetingYaw, GreetingLean, NextPhase =
			EggPetsGreetingHelper.EvaluateGreetingPose(ActiveGreeting, ServerNow)
		Pet.position = GreetingPos
		Pet.yaw = GreetingYaw
		if NextPhase then
			ActiveGreeting.phase = NextPhase
			EggPetsGreetingHelper.UpdateGreetingEffects(Pet, ActiveGreeting, ServerNow)
			return GreetingLean
		end
		EggPetsGreetingHelper.ClearGreeting(Pet)
	end

	Pet.position = Pet.from:Lerp(Pet.target, math.min(1, Pet.stepTime / DECISION_STEP_SECONDS))
	const TurnDelta = math.atan2(math.sin(Pet.targetYaw - Pet.yaw), math.cos(Pet.targetYaw - Pet.yaw))
	const MaxYawStep = math.rad(60) * DeltaTime
	Pet.yaw += math.clamp(TurnDelta * (1 - math.exp(-DeltaTime * 8)), -MaxYawStep, MaxYawStep)
	return 0
end

return EggPetsRoamHelper
