--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const ObjectsFolder = script.Parent.Parent.Parent :: Folder
const StationControllerFolder = ObjectsFolder:WaitForChild("Station"):WaitForChild("Controller") :: Folder

-- Libraries --
const SystemsConfigs = require(SharedFolder:WaitForChild("SystemsConfigs"))
const Ride = require(script.Parent:WaitForChild("Ride"))
const Berths = require(StationControllerFolder:WaitForChild("Berths"))

-- Configs --
const COURSE_LAYOUT = SystemsConfigs.CourseLayout
const BOSSES_ENABLED = COURSE_LAYOUT.BossesEnabled
const COURSE_FINISH = COURSE_LAYOUT.Finish
const COURSE_DIRECTION = COURSE_LAYOUT.Direction
const PUBLISH_INTERVAL = 0.1

type RunProjection = {
	id: number,
	origin: Vector3?,
	root: BasePart?,
	destination: Vector3?,
	direction: Vector3?,
	landed: boolean,
	cancelled: boolean,
	elapsed: number,
}

-- Tables --
const RunsByPlayer = {} :: { [Player]: RunProjection }

-- Functions --
-- ============================================================================
-- 1. UI RUN PHASE, STATION PRESENCE & COURSE DISTANCE PROJECTION
-- ============================================================================

const function PublishDistance(TargetPlayer: Player, Value: Vector2?)
	if TargetPlayer:GetAttribute("UiRunDistance") ~= Value then
		TargetPlayer:SetAttribute("UiRunDistance", Value)
	end
end

const function PublishPhase(TargetPlayer: Player, PhaseName: string?)
	if TargetPlayer:GetAttribute("UiRunPhase") ~= PhaseName then
		TargetPlayer:SetAttribute("UiRunPhase", PhaseName)
	end
end

const function IsAtStation(TargetPlayer: Player, PhaseName: string?): boolean
	if PhaseName ~= nil then
		return false
	end
	const Character = TargetPlayer.Character
	const Humanoid = if Character then Character:FindFirstChildOfClass("Humanoid") else nil
	const RootPart = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
	const BerthNumber = Berths.berthOf(TargetPlayer)
	const WorldRecord = if BerthNumber then Berths.worldOf(BerthNumber) else nil
	if not Humanoid or Humanoid.Health <= 0 or not RootPart or not RootPart:IsA("BasePart") or not WorldRecord then
		return false
	end
	return Berths.contains(WorldRecord.plate, RootPart.Position)
end

const function ResolveCourseTarget(TargetPlayer: Player): (Vector3?, Vector3?)
	if not BOSSES_ENABLED then
		return COURSE_FINISH, COURSE_DIRECTION
	end

	const DefeatedCount = TargetPlayer:GetAttribute("BossesDefeated")
	const BossCourse = Workspace:FindFirstChild("BossCourse")
	if
		type(DefeatedCount) ~= "number"
		or DefeatedCount % 1 ~= 0
		or DefeatedCount < 0
		or DefeatedCount >= 4
		or not BossCourse
		or BossCourse:GetAttribute("SetupOwner") ~= "FlyForeverBossPrototype"
		or BossCourse:GetAttribute("PrototypeVersion") ~= 1
	then
		return nil, nil
	end

	const FirstBoss = BossCourse:FindFirstChild("Boss1")
	const LastBoss = BossCourse:FindFirstChild("Boss4")
	const NextBoss = BossCourse:FindFirstChild(`Boss{DefeatedCount + 1}`)
	const FirstHitbox = if FirstBoss then FirstBoss:FindFirstChild("Hitbox") else nil
	const LastHitbox = if LastBoss then LastBoss:FindFirstChild("Hitbox") else nil
	const NextGate = if NextBoss then NextBoss:FindFirstChild("Gate") else nil
	if
		not FirstHitbox
		or not FirstHitbox:IsA("BasePart")
		or not LastHitbox
		or not LastHitbox:IsA("BasePart")
		or not NextGate
		or not NextGate:IsA("Model")
	then
		return nil, nil
	end

	const SpanDelta = LastHitbox.Position - FirstHitbox.Position
	const HorizontalDir = Vector3.new(SpanDelta.X, 0, SpanDelta.Z)
	if HorizontalDir.Magnitude <= 0.001 then
		return nil, nil
	end
	const GateBounds: CFrame = NextGate:GetBoundingBox()
	return GateBounds.Position, HorizontalDir.Unit
end

RunService.PostSimulation:Connect(function(DeltaTime: number)
	for _, TargetPlayer: Player in ipairs(Players:GetPlayers()) do
		const CurrentPhase = Ride.phaseOf(TargetPlayer)
		PublishPhase(TargetPlayer, CurrentPhase)

		const AtStation = IsAtStation(TargetPlayer, CurrentPhase)
		if TargetPlayer:GetAttribute("UiAtStation") ~= AtStation then
			TargetPlayer:SetAttribute("UiAtStation", AtStation)
		end

		const ActiveRunId = Ride.runIdOf(TargetPlayer)
		local CurrentRun = RunsByPlayer[TargetPlayer]
		if not ActiveRunId then
			if CurrentRun and not CurrentRun.landed then
				PublishDistance(TargetPlayer, nil)
			end
			RunsByPlayer[TargetPlayer] = nil
			continue
		end

		if not CurrentRun or CurrentRun.id ~= ActiveRunId then
			const CreatedRun: RunProjection = {
				id = ActiveRunId,
				origin = nil,
				root = nil,
				destination = nil,
				direction = nil,
				landed = false,
				cancelled = false,
				elapsed = 0,
			}
			CurrentRun = CreatedRun
			RunsByPlayer[TargetPlayer] = CreatedRun
			PublishDistance(TargetPlayer, nil)
		end

		const VerifiedRun = assert(CurrentRun, "Run projection was not initialized")
		if VerifiedRun.landed or VerifiedRun.cancelled then
			continue
		end

		const Character = TargetPlayer.Character
		const Humanoid = if Character then Character:FindFirstChildOfClass("Humanoid") else nil
		if
			not Character
			or not Humanoid
			or Humanoid.Health <= 0
			or (VerifiedRun.root and not VerifiedRun.root:IsDescendantOf(Character))
		then
			VerifiedRun.cancelled = true
			PublishDistance(TargetPlayer, nil)
			continue
		end

		const ActiveFlight = Ride.flightOf(TargetPlayer)
		if ActiveFlight and not VerifiedRun.origin then
			VerifiedRun.origin = ActiveFlight.startPosition
			VerifiedRun.root = ActiveFlight.root
			VerifiedRun.destination, VerifiedRun.direction = ResolveCourseTarget(TargetPlayer)
		end

		const RunOrigin = VerifiedRun.origin
		const RunRoot = VerifiedRun.root
		if
			not RunOrigin
			or not RunRoot
			or not RunRoot:IsDescendantOf(Workspace)
			or (CurrentPhase ~= "gliding" and CurrentPhase ~= "landed")
		then
			continue
		end

		VerifiedRun.elapsed += DeltaTime
		if CurrentPhase ~= "landed" and VerifiedRun.elapsed < PUBLISH_INTERVAL then
			continue
		end
		VerifiedRun.elapsed = 0

		const RunDest = VerifiedRun.destination
		const RunDir = VerifiedRun.direction
		if RunDest and RunDir then
			const GoalDistance = (RunDest - RunOrigin):Dot(RunDir)
			const TravelledDistance = math.max(0, (RunRoot.Position - RunOrigin):Dot(RunDir))
			PublishDistance(
				TargetPlayer,
				if GoalDistance > 0 then Vector2.new(TravelledDistance, GoalDistance) else nil
			)
		else
			PublishDistance(TargetPlayer, nil)
		end
		VerifiedRun.landed = CurrentPhase == "landed"
	end
end)

Players.PlayerRemoving:Connect(function(LeavingPlayer: Player)
	RunsByPlayer[LeavingPlayer] = nil
end)
