--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const ServerScriptService = game:GetService("ServerScriptService") :: ServerScriptService
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const FlightCore = SharedFolder:WaitForChild("Utilities"):WaitForChild("Flight"):WaitForChild("Core") :: Folder

const ServerRoot = ServerScriptService:WaitForChild("Server") :: Folder
const ObjectsFolder = ServerRoot:WaitForChild("Objects") :: Folder
const FlightController = ObjectsFolder:WaitForChild("Flight"):WaitForChild("Controller") :: Folder

-- Libraries --
const RunTrace = require(FlightCore:WaitForChild("RunTrace"))
const Ride = require(FlightController:WaitForChild("Ride"))
const GlideSession = require(FlightController:WaitForChild("GlideSession"))
const BossProgress = require(script.Parent:WaitForChild("BossProgress"))
const WorldHelper = require(script.Parent:WaitForChild("BossesWorldHelper"))

-- Configs --
const FEEDBACK_SECONDS = 0.18 :: number
const MIN_MOVEMENT_DISTANCE = 1e-3 :: number
const REPLICATION_ALLOWANCE_SECONDS = 0.25 :: number
const MAX_CAST_DISTANCE = 8192 :: number
const CAST_CHUNK_DISTANCE = 512 :: number
const SPEED_TOLERANCE_FRACTION = 0.25 :: number
const SPEED_TOLERANCE_MIN = 30 :: number
const BOUNDARY_MARGIN = 2 :: number

type BossId = WorldHelper.BossId
type HitResult = WorldHelper.HitResult
type Target = WorldHelper.Target
type Gate = WorldHelper.Gate

export type Sample = {
	runId: number,
	position: Vector3,
	distanceBudget: number,
	elapsed: number,
	invalid: boolean,
}

export type Movement = {
	previous: Vector3,
	current: Vector3,
	delta: Vector3,
	speed: number,
}

export type CombatContext = {
	targets: { [BossId]: Target },
	gates: { [BossId]: Gate },
	hitLedger: { [Player]: { runId: number, bossId: BossId } },
	samples: { [Player]: Sample },
	pendingReturns: { [Player]: { runId: number } },
	getCourseDirection: () -> Vector3,
}

-- Tables --
const BossesCombatHelper = {}

-- Local Functions --
const function FiniteVector(Value: Vector3): boolean
	return Value.X == Value.X and Value.Y == Value.Y and Value.Z == Value.Z and math.abs(Value.X) < 1e7 and math.abs(Value.Y) < 1e7 and math.abs(Value.Z) < 1e7
end

const function SetFeedback(TargetPlayer: Player, Boss: BossId, Damage: number, Outcome: HitResult)
	const Serial = TargetPlayer:GetAttribute("BossHitSerial")
	TargetPlayer:SetAttribute("BossHitDamage", Damage)
	TargetPlayer:SetAttribute("BossHitId", Boss)
	TargetPlayer:SetAttribute("BossHitOutcome", Outcome)
	TargetPlayer:SetAttribute("BossHitSerial", if type(Serial) == "number" then Serial + 1 else 1)
end

const function ScheduleReturn(Context: CombatContext, TargetPlayer: Player, RunId: number)
	const Existing = Context.pendingReturns[TargetPlayer]
	if Existing and Existing.runId == RunId then
		return
	end
	const Pending = { runId = RunId }
	Context.pendingReturns[TargetPlayer] = Pending
	const TraceId = TargetPlayer:GetAttribute("RunTraceId")
	if RunTrace.enabled() then
		RunTrace.write(TargetPlayer, "boss.return.scheduled", { runId = RunId, delay = FEEDBACK_SECONDS })
	end
	task.delay(FEEDBACK_SECONDS, function()
		if Context.pendingReturns[TargetPlayer] ~= Pending then
			if RunTrace.enabled() then
				RunTrace.write(TargetPlayer, "boss.return.cancelled", { traceId = TraceId, runId = RunId, reason = "replaced request" })
			end
			return
		end
		Context.pendingReturns[TargetPlayer] = nil
		if TargetPlayer.Parent == Players and Ride.runIdOf(TargetPlayer) == RunId then
			Ride.returnToStation(TargetPlayer, RunId)
		end
	end)
end

const function SpeedLimit(TargetPlayer: Player, Flight: Ride.Flight, Position: Vector3): (number, number)
	const GlideBound = GlideSession.speedBound(TargetPlayer, Position.Y)
	const Tolerance = math.max(SPEED_TOLERANCE_MIN, Flight.startSpeed * SPEED_TOLERANCE_FRACTION)
	if GlideBound then
		return GlideBound, GlideBound + Tolerance
	end
	const Energy = Flight.startSpeed * Flight.startSpeed + 2 * Workspace.Gravity * (Flight.startPosition.Y - Position.Y)
	const PhysicalSpeed = math.sqrt(math.max(Energy, 0))
	return PhysicalSpeed, PhysicalSpeed + Tolerance
end

const function MovementFor(Context: CombatContext, TargetPlayer: Player, Flight: Ride.Flight, DeltaTime: number): Movement?
	const Current = Flight.root.Position
	if not FiniteVector(Current) then
		return nil
	end
	const DamageLimit: number, MovementLimit: number = SpeedLimit(TargetPlayer, Flight, Current)
	local CachedSample = Context.samples[TargetPlayer]
	if not CachedSample or CachedSample.runId ~= Flight.id then
		const Created: Sample = { runId = Flight.id, position = Flight.startPosition, distanceBudget = MovementLimit * REPLICATION_ALLOWANCE_SECONDS, elapsed = 0, invalid = false }
		CachedSample, Context.samples[TargetPlayer] = Created, Created
	end
	const ActiveSample = assert(CachedSample, "Boss movement sample was not initialized")
	if ActiveSample.invalid then
		return nil
	end

	ActiveSample.distanceBudget = math.min(ActiveSample.distanceBudget + MovementLimit * DeltaTime, MovementLimit * (REPLICATION_ALLOWANCE_SECONDS + DeltaTime))
	ActiveSample.elapsed += DeltaTime
	const Delta = Current - ActiveSample.position
	if Delta.Magnitude < MIN_MOVEMENT_DISTANCE then
		return nil
	end
	if Delta.Magnitude > ActiveSample.distanceBudget then
		ActiveSample.invalid = true
		if RunTrace.enabled() then
			RunTrace.write(TargetPlayer, "boss.movement.invalid", { runId = Flight.id, distance = Delta.Magnitude, budget = ActiveSample.distanceBudget, velocity = Flight.root.AssemblyLinearVelocity })
		end
		return nil
	end

	const Velocity = Flight.root.AssemblyLinearVelocity
	if not FiniteVector(Velocity) then
		return nil
	end
	const Previous = ActiveSample.position
	const ObservedSpeed = Delta.Magnitude / math.max(ActiveSample.elapsed, 1 / 240)
	ActiveSample.position, ActiveSample.elapsed = Current, 0
	ActiveSample.distanceBudget -= Delta.Magnitude

	if Delta:Dot(Context.getCourseDirection()) < 0 then
		if RunTrace.sample(TargetPlayer, "boss.reverse") and RunTrace.enabled() then
			RunTrace.write(TargetPlayer, "boss.movement.reverse_rebase", { delta = Delta, runId = Flight.id })
		end
		return nil
	end
	return { previous = Previous, current = Current, delta = Delta, speed = math.min(Velocity.Magnitude, ObservedSpeed, DamageLimit) }
end

const function FindImpact(Context: CombatContext, TargetPlayer: Player, Flight: Ride.Flight, ActiveMovement: Movement): (BossId?, CFrame?)
	const Count = WorldHelper.ProgressionCount(TargetPlayer)
	const NextTarget = if Count then Context.targets[Count + 1] else nil
	const Distance = ActiveMovement.delta.Magnitude
	if not NextTarget or Distance < MIN_MOVEMENT_DISTANCE or Distance > MAX_CAST_DISTANCE then
		return nil, nil
	end
	const Params = RaycastParams.new()
	Params.FilterType, Params.FilterDescendantsInstances, Params.IgnoreWater = Enum.RaycastFilterType.Include, { NextTarget.hitbox }, true
	const Rotation = Flight.root.CFrame - Flight.root.CFrame.Position
	const Chunks = math.ceil(Distance / CAST_CHUNK_DISTANCE)
	const Step = ActiveMovement.delta / Chunks
	local Position = ActiveMovement.previous
	for _ = 1, Chunks do
		const Ok: boolean, Result: any = pcall(Workspace.Blockcast, Workspace, CFrame.new(Position) * Rotation, Flight.root.Size, Step, Params)
		if Ok and Result and Result.Instance == NextTarget.hitbox then
			return NextTarget.id, NextTarget.hitbox.CFrame
		end
		Position += Step
	end
	return nil, nil
end

const function GatePast(Context: CombatContext, TargetPlayer: Player, Root: BasePart, Current: Vector3, Previous: Vector3?): BossId?
	if WorldHelper.StudioGateBypass(TargetPlayer) then
		return nil
	end
	const NextLocked = (WorldHelper.ProgressionCount(TargetPlayer) or 0) + 1
	const LockedGate = if NextLocked <= WorldHelper.MAX_BOSS_ID then Context.gates[NextLocked :: BossId] else nil
	if not LockedGate then
		return nil
	end
	const CourseDir = Context.getCourseDirection()
	const Frame: CFrame, Size: Vector3 = LockedGate.model:GetBoundingBox()
	const Half = (math.abs(CourseDir:Dot(Frame.RightVector)) * Size.X + math.abs(CourseDir:Dot(Frame.UpVector)) * Size.Y + math.abs(CourseDir:Dot(Frame.LookVector)) * Size.Z) / 2
	const RootHalf = (math.abs(CourseDir:Dot(Root.CFrame.RightVector)) * Root.Size.X + math.abs(CourseDir:Dot(Root.CFrame.UpVector)) * Root.Size.Y + math.abs(CourseDir:Dot(Root.CFrame.LookVector)) * Root.Size.Z) / 2
	const ContactEdge = Frame.Position:Dot(CourseDir) - Half - RootHalf - BOUNDARY_MARGIN
	const FarEdge = Frame.Position:Dot(CourseDir) + Half + BOUNDARY_MARGIN
	const NowProj, BeforeProj = Current:Dot(CourseDir), if Previous then Previous:Dot(CourseDir) else -math.huge
	return if (NowProj >= ContactEdge and BeforeProj < ContactEdge) or NowProj > FarEdge then NextLocked :: BossId else nil
end

const function ResolveImpact(Context: CombatContext, TargetPlayer: Player, Boss: BossId, RunId: number, Speed: number): HitResult
	if TargetPlayer.Parent ~= Players or Ride.runIdOf(TargetPlayer) ~= RunId or Ride.phaseOf(TargetPlayer) ~= "gliding" or Speed <= 0 or Speed ~= Speed or Speed > 1e6 then
		return "ignored"
	end
	if not GlideSession.canReward(TargetPlayer, RunId) then
		const Flight = Ride.flightOf(TargetPlayer)
		const Weld = if Flight then Flight.root:FindFirstChild("SledRiderWeld") else nil
		if not Flight or Flight.id ~= RunId or not Flight.sled or not Weld or not Weld:IsA("WeldConstraint") or not Weld.Enabled or Weld.Part0 ~= Flight.sled or Weld.Part1 ~= Flight.root then
			return "ignored"
		end
	end
	const Count, Seen, TargetBoss = WorldHelper.ProgressionCount(TargetPlayer), Context.hitLedger[TargetPlayer], Context.targets[Boss]
	if Count == nil or Boss ~= Count + 1 or not TargetBoss or (Seen and Seen.runId == RunId and Seen.bossId == Boss) then
		return "ignored"
	end
	const Health: number?, Defeated: boolean = BossProgress.damage(TargetPlayer, Boss, Speed, TargetBoss.maxHealth)
	if Health == nil then
		return "ignored"
	end
	Context.hitLedger[TargetPlayer] = { runId = RunId, bossId = Boss }
	const Outcome: HitResult = if Defeated then "defeated" else "blocked"
	SetFeedback(TargetPlayer, Boss, Speed, Outcome)
	if RunTrace.enabled() then
		RunTrace.write(TargetPlayer, "boss.impact", { boss = Boss, speed = Speed, outcome = Outcome, health = Health, runId = RunId })
	end
	if not Defeated then
		ScheduleReturn(Context, TargetPlayer, RunId)
	end
	return Outcome
end

-- Functions --

-- ============================================================================
-- 1. POST-SIMULATION FLIGHT BOSS IMPACT & GATE ENFORCEMENT
-- ============================================================================

--[=[
	Evaluates one player's swept flight step for boss hitbox blockcasts and locked
	boss gate boundary crossings.

	@param Context CombatContext -- Shared Bosses combat state.
	@param TargetPlayer Player -- Player to step.
	@param DeltaTime number -- PostSimulation frame delta time.
]=]
function BossesCombatHelper.StepPlayer(Context: CombatContext, TargetPlayer: Player, DeltaTime: number)
	const Flight = Ride.flightOf(TargetPlayer)
	if not Flight then
		Context.samples[TargetPlayer] = nil
		return
	end
	const Pending = Context.pendingReturns[TargetPlayer]
	if Pending and Pending.runId == Flight.id then
		return
	elseif Pending then
		Context.pendingReturns[TargetPlayer] = nil
	end

	const ActiveMovement = MovementFor(Context, TargetPlayer, Flight, DeltaTime)
	if ActiveMovement then
		const HitBoss: BossId?, _HitFrame: CFrame? = FindImpact(Context, TargetPlayer, Flight, ActiveMovement)
		if HitBoss and ResolveImpact(Context, TargetPlayer, HitBoss, Flight.id, ActiveMovement.speed) ~= "ignored" then
			return
		end
		const CrossedGate = GatePast(Context, TargetPlayer, Flight.root, ActiveMovement.current, ActiveMovement.previous)
		if CrossedGate then
			SetFeedback(TargetPlayer, CrossedGate, 0, "gate")
			ScheduleReturn(Context, TargetPlayer, Flight.id)
		end
	else
		const CrossedGate = GatePast(Context, TargetPlayer, Flight.root, Flight.root.Position, nil)
		if CrossedGate then
			SetFeedback(TargetPlayer, CrossedGate, 0, "gate")
			ScheduleReturn(Context, TargetPlayer, Flight.id)
		end
	end
end

return BossesCombatHelper
