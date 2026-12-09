--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const UtilitiesFolder = SharedFolder:WaitForChild("Utilities") :: Folder
const PackagesFolder = ReplicatedStorage:WaitForChild("Packages") :: Folder
const CoreFolder = script.Parent.Parent:WaitForChild("Core") :: Folder
const ObjectsFolder = script.Parent.Parent.Parent :: Folder
const ProgressionControllerFolder = ObjectsFolder:WaitForChild("Progression"):WaitForChild("Controller") :: Folder

-- Libraries --
const Janitor = require(PackagesFolder:WaitForChild("Janitor"))
const GliderCatalog = require(UtilitiesFolder.Flight.Core.GliderCatalog)
const BoosterCatalog = require(UtilitiesFolder.Flight.Core.BoosterCatalog)
const RunSettlement = require(UtilitiesFolder.Flight.Core.RunSettlement)
const RingRollMath = require(UtilitiesFolder.Flight.Core.RingRollMath)
const RingVesselContact = require(UtilitiesFolder.Flight.Core.RingVesselContact)
const RunTrace = require(UtilitiesFolder.Flight.Core.RunTrace)
const FlightEnvelope = require(CoreFolder:WaitForChild("FlightEnvelope"))
const Boosters = require(script.Parent:WaitForChild("Boosters"))
const GlideSessionMetricsHelper = require(script.Parent:WaitForChild("GlideSessionMetricsHelper"))
const GlideSessionInstanceHelper = require(script.Parent:WaitForChild("GlideSessionInstanceHelper"))
const GlideSessionBoosterHelper = require(script.Parent:WaitForChild("GlideSessionBoosterHelper"))
const GlideSessionBoostHelper = require(script.Parent:WaitForChild("GlideSessionBoostHelper"))
const BossProgress = require(ProgressionControllerFolder:WaitForChild("BossProgress"))

-- Configs --
export type SpringSource = GlideSessionMetricsHelper.SpringSource
type SpringBounce = GlideSessionMetricsHelper.SpringBounce
type Session = GlideSessionMetricsHelper.Session

-- Tables --
const SessionsByPlayer = {} :: { [Player]: Session }
const GlideSession = { SpringCollisionGroup = GlideSessionInstanceHelper.SPRING_GROUP }

-- Functions --
-- ============================================================================
-- 1. SESSION LIFECYCLE, SPRING BOUNCES & RING BOOST AUTHORIZATION
-- ============================================================================

--[=[
	Registers or clears a server bounce handler for a tagged `SpringHitbox` part.
	@param HitboxPart BasePart -- Tagged spring hitbox part.
	@param OnBounce SpringBounce? -- Bounce callback or nil to unregister.
]=]
function GlideSession.trackSpring(HitboxPart: BasePart, OnBounce: SpringBounce?)
	GlideSessionBoostHelper.trackSpring(HitboxPart, OnBounce)
end

--[=[
	Returns the active `RingVesselContact.Body` collider cache for a gliding player, if any.
	@param TargetPlayer Player -- Player to query.
	@return RingVesselContact.Body? -- Cached vessel contact body or nil.
]=]
function GlideSession.ringBody(TargetPlayer: Player): RingVesselContact.Body?
	const ActiveSession = SessionsByPlayer[TargetPlayer]
	return if ActiveSession then ActiveSession.ringBody else nil
end

--[=[
	Stops and cleans up any active server glide session for a player.
	@param TargetPlayer Player -- Player whose glide session is ending.
	@param Reason string? -- Diagnostic reason for trace logs.
]=]
function GlideSession.stop(TargetPlayer: Player, Reason: string?)
	const ActiveSession = SessionsByPlayer[TargetPlayer]
	if not ActiveSession then
		return
	end
	if RunTrace.enabled() then
		RunTrace.write(TargetPlayer, "glide.server.stop", {
			reason = Reason or "cleanup",
			session = ActiveSession.folder,
			runId = ActiveSession.folder:GetAttribute("RunId"),
			state = RunTrace.snapshot(TargetPlayer, ActiveSession.root),
		})
	end
	SessionsByPlayer[TargetPlayer] = nil
	if ActiveSession.boosterVisual and ActiveSession.boosterVisual.Parent then
		Boosters.setActive(ActiveSession.boosterVisual, false)
	end
	ActiveSession.restoreCollision()
	ActiveSession.cleanup:Destroy()
	if ActiveSession.humanoid.Parent then
		ActiveSession.humanoid.EvaluateStateMachine = ActiveSession.evaluateStateMachine
	end
end

--[=[
	Returns the maximum permissible instantaneous airspeed for a gliding player at `Height`.
	@param TargetPlayer Player -- Gliding player.
	@param Height number -- World-Y altitude.
	@return number? -- Speed upper bound in studs/sec, or nil when not gliding.
]=]
function GlideSession.speedBound(TargetPlayer: Player, Height: number): number?
	const ActiveSession = SessionsByPlayer[TargetPlayer]
	return if ActiveSession then GlideSessionMetricsHelper.speedBound(ActiveSession, Height) else nil
end

--[=[
	Samples current telemetry and checks whether the player's active run remains valid and unsettled.
	@param TargetPlayer Player -- Gliding player.
	@param ExpectedRunId number? -- Optional run ID to match.
	@return boolean -- True when rewards and interactions are permitted.
]=]
function GlideSession.canReward(TargetPlayer: Player, ExpectedRunId: number?): boolean
	const ActiveSession = SessionsByPlayer[TargetPlayer]
	const RunMetrics = if ActiveSession then ActiveSession.metrics else nil
	if not ActiveSession or not RunMetrics or (ExpectedRunId ~= nil and RunMetrics.runId ~= ExpectedRunId) then
		return false
	end
	GlideSessionMetricsHelper.sampleMetrics(TargetPlayer, ActiveSession)
	return not RunMetrics.invalid and not RunMetrics.finished
end

--[=[
	Finalizes run telemetry at landing and returns validated run stats plus course target distance.
	@param TargetPlayer Player -- Landing player.
	@param RunId number -- Run identifier to settle.
	@return (RunSettlement.Stats?, number?) -- Validated stats and target distance, or `(nil, nil)`.
]=]
function GlideSession.finish(TargetPlayer: Player, RunId: number): (RunSettlement.Stats?, number?)
	return GlideSessionMetricsHelper.finishRun(TargetPlayer, SessionsByPlayer[TargetPlayer], RunId)
end

--[=[
	Validates and applies an upward spring platform bounce to an active glide session.
	@param TargetPlayer Player -- Bouncing player.
	@param RootPart BasePart -- Character `HumanoidRootPart`.
	@param BounceHeight number -- Nominal spring bounce height in studs.
	@param SpringId number -- Authoritative spring serial identifier.
	@param Source SpringSource -- Detection source (`"touch"`, `"sweep"`, or `"hint"`).
	@param OnConsume () -> () -- Callback consuming the spring platform on valid bounce.
]=]
function GlideSession.bounce(
	TargetPlayer: Player,
	RootPart: BasePart,
	BounceHeight: number,
	SpringId: number,
	Source: SpringSource,
	OnConsume: () -> ()
)
	GlideSessionBoostHelper.bounce(TargetPlayer, SessionsByPlayer[TargetPlayer], RootPart, BounceHeight, SpringId, Source, OnConsume)
end

--[=[
	Credits an authoritative boost ring crossing, updates barrel-roll attributes, and fires client receipt.
	@param TargetPlayer Player -- Gliding player.
	@param RootPart BasePart -- Character `HumanoidRootPart`.
	@param RingId string -- Unique ring identifier.
	@param AddedSpeed number -- Speed impulse granted in studs/sec.
	@param IsChainReward boolean? -- True when completing a multi-ring luck chain.
	@param IsContinuousRoll boolean? -- Whether barrel rolls chain continuously.
	@param RollCount number? -- Number of barrel-roll turns to enqueue.
	@return boolean -- True when the boost was accepted and credited.
]=]
function GlideSession.boost(
	TargetPlayer: Player,
	RootPart: BasePart,
	RingId: string,
	AddedSpeed: number,
	IsChainReward: boolean?,
	IsContinuousRoll: boolean?,
	RollCount: number?
): boolean
	return GlideSessionBoostHelper.boost(
		TargetPlayer,
		SessionsByPlayer[TargetPlayer],
		RootPart,
		RingId,
		AddedSpeed,
		IsChainReward,
		IsContinuousRoll,
		RollCount
	)
end

--[=[
	Starts a new authoritative server glide session, publishing flight constraints and remotes under `RootPart`.
	@param TargetPlayer Player -- Gliding player.
	@param RootPart BasePart -- Character `HumanoidRootPart`.
	@param RunId number -- Monotonic run identifier.
	@param DebrisSled BasePart? -- Released sled debris part to exclude from landing raycasts.
	@param GliderId string -- Equipped catalog glider ID.
	@param ServerLaunchSpeed number -- Verified server takeoff speed.
	@param InitialRolls number? -- Optional exit-ring barrel rolls earned at ramp takeoff.
	@param AirborneOrigin Vector3? -- Optional lip release world position.
]=]
function GlideSession.start(
	TargetPlayer: Player,
	RootPart: BasePart,
	RunId: number,
	DebrisSled: BasePart?,
	GliderId: string,
	ServerLaunchSpeed: number,
	InitialRolls: number?,
	AirborneOrigin: Vector3?
)
	const PlayerData = BossProgress.dataOf(TargetPlayer)
	const IndexTrail = if PlayerData then PlayerData.EggPets.equippedTrail else 0
	const GliderStats = assert(GliderCatalog.statsFor(GliderId, IndexTrail), `Unknown glider id "{GliderId}"`)

	GlideSession.stop(TargetPlayer, "replacement")
	const Character = TargetPlayer.Character
	const Humanoid = if Character then Character:FindFirstChildOfClass("Humanoid") else nil
	if
		not Character
		or RootPart.Parent ~= Character
		or not Humanoid
		or Humanoid.Health <= 0
		or RootPart:FindFirstChild("SledRiderWeld")
		or not (ServerLaunchSpeed >= 0 and ServerLaunchSpeed < math.huge)
	then
		return
	end

	const Cleanup = Janitor.new()
	TargetPlayer:SetAttribute("UiRunResult", nil)
	const SavedEvaluateStateMachine = Humanoid.EvaluateStateMachine
	Humanoid.EvaluateStateMachine = false
	const RestoreCollision = GlideSessionInstanceHelper.assignGlideCollisionGroup(Character)

	const BoosterCandidate = Character:FindFirstChild("EquippedBooster")
	const BoosterVisual = if BoosterCandidate and BoosterCandidate:IsA("Model") then BoosterCandidate else nil
	const BoosterIdAttr = if BoosterVisual then BoosterVisual:GetAttribute("BoosterId") else nil
	const BoosterItem = if type(BoosterIdAttr) == "string" then BoosterCatalog.Entries[BoosterIdAttr] else nil

	const BuiltInstances = GlideSessionInstanceHelper.buildSessionInstances(
		TargetPlayer,
		RootPart,
		Cleanup,
		RunId,
		DebrisSled,
		GliderId,
		IndexTrail,
		ServerLaunchSpeed,
		GliderStats,
		BoosterItem
	)
	const SessionFolder = BuiltInstances.folder
	const VesselBody = RingVesselContact.new(RootPart)
	Cleanup:Add(function()
		RingVesselContact.destroy(VesselBody)
	end, true)

	const NewSession: Session = {
		cleanup = Cleanup,
		restoreCollision = RestoreCollision,
		humanoid = Humanoid,
		evaluateStateMachine = SavedEvaluateStateMachine,
		root = RootPart,
		folder = SessionFolder,
		ringBoostReceipt = BuiltInstances.ringBoostReceipt,
		launchSpeed = ServerLaunchSpeed,
		envelope = FlightEnvelope.new(RootPart.Position.Y, ServerLaunchSpeed, GliderStats, Workspace.Gravity, os.clock()),
		stats = GliderStats,
		ringBoostTotal = 0,
		rings = {},
		rollQueue = RingRollMath.newQueue(),
		ringBody = VesselBody,
		bounceSerial = 0,
		springPosition = RootPart.Position,
		boosterVisual = BoosterVisual,
		boosterMaxSpeed = if BoosterItem then BoosterItem.BoostSpeed else 0,
		metrics = GlideSessionMetricsHelper.metricStart(TargetPlayer, RootPart, RunId, ServerLaunchSpeed, AirborneOrigin),
	}
	SessionsByPlayer[TargetPlayer] = NewSession
	GlideSessionBoostHelper.bindSpringHint(TargetPlayer, Character, NewSession, SessionsByPlayer, BuiltInstances.springContact)

	NewSession.rollQueue.serial = 0
	if InitialRolls and InitialRolls > 0 then
		const Queue = NewSession.rollQueue
		const ServerNow = Workspace:GetServerTimeNow()
		RingRollMath.observe(Queue, InitialRolls, ServerNow, ServerNow, InitialRolls > 1)
		SessionFolder:SetAttribute("RingRollContinuous", Queue.continuous)
		SessionFolder:SetAttribute("RingRollEndTime", Queue.endTime)
		SessionFolder:SetAttribute("RingRollSerial", Queue.serial)
	end
	if NewSession.metrics and PlayerData then
		SessionFolder:SetAttribute("RecordOrigin", NewSession.metrics.origin)
		SessionFolder:SetAttribute("RecordDistance", PlayerData.RunBests.Distance)
	end

	GlideSessionBoosterHelper.bindBoosterAndHeartbeat(
		TargetPlayer,
		Character,
		NewSession,
		SessionsByPlayer,
		BuiltInstances.boosterUse,
		BoosterItem,
		GlideSession.stop,
		GlideSessionBoostHelper.sampleFlightAndSweptSprings
	)
	Cleanup:Add(SessionFolder.Destroying:Connect(function()
		if SessionsByPlayer[TargetPlayer] == NewSession then
			GlideSession.stop(TargetPlayer, "folder destroyed")
		end
	end))
	Cleanup:Add(Humanoid.Died:Connect(function()
		GlideSession.stop(TargetPlayer, "humanoid died")
	end))

	SessionFolder.Parent = RootPart
	if RunTrace.enabled() then
		RunTrace.write(TargetPlayer, "glide.server.session_published", {
			runId = RunId,
			launchSpeed = ServerLaunchSpeed,
			gliderId = GliderId,
			stats = GliderStats,
			boosterId = BoosterIdAttr,
			state = RunTrace.snapshot(TargetPlayer, RootPart),
		})
	end
end

return table.freeze(GlideSession)
