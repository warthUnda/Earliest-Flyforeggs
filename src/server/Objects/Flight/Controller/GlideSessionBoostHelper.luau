--!strict
--!native
--!optimize 2

-- Services --
const CollectionService = game:GetService("CollectionService") :: CollectionService
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const UtilitiesFolder = SharedFolder:WaitForChild("Utilities") :: Folder
const CoreFolder = script.Parent.Parent:WaitForChild("Core") :: Folder
const ObjectsFolder = script.Parent.Parent.Parent :: Folder
const ProgressionControllerFolder = ObjectsFolder:WaitForChild("Progression"):WaitForChild("Controller") :: Folder

-- Libraries --
const GlideMath = require(UtilitiesFolder.Flight.Core.GlideMath)
const RingRollMath = require(UtilitiesFolder.Flight.Core.RingRollMath)
const RingChainRules = require(UtilitiesFolder.Flight.Core.RingChainRules)
const SpringContact = require(UtilitiesFolder.Flight.Core.SpringContact)
const RunTrace = require(UtilitiesFolder.Flight.Core.RunTrace)
const FlightEnvelope = require(CoreFolder:WaitForChild("FlightEnvelope"))
const GlideSessionMetricsHelper = require(script.Parent:WaitForChild("GlideSessionMetricsHelper"))
const BossProgress = require(ProgressionControllerFolder:WaitForChild("BossProgress"))

-- Configs --
const SPRING_HINT_INTERVAL = 0.25

type Session = GlideSessionMetricsHelper.Session
type SpringBounce = GlideSessionMetricsHelper.SpringBounce
type SpringSource = GlideSessionMetricsHelper.SpringSource

-- Tables --
const SpringBouncesByPart = {} :: { [BasePart]: SpringBounce? }
const GlideSessionBoostHelper = {}

-- Functions --
-- ============================================================================
-- 1. SPRING BOUNCE AUTHORIZATION & BOOST RING RECEIPT DISPATCH
-- ============================================================================

CollectionService:GetInstanceRemovedSignal(SpringContact.Tag):Connect(function(RemovedInstance: Instance)
	if RemovedInstance:IsA("BasePart") then
		SpringBouncesByPart[RemovedInstance] = nil
	end
end)

--[=[
	Registers or clears a server bounce handler for a tagged `SpringHitbox` part.
	@param HitboxPart BasePart -- Tagged spring hitbox part.
	@param OnBounce SpringBounce? -- Bounce callback or nil to unregister.
]=]
function GlideSessionBoostHelper.trackSpring(HitboxPart: BasePart, OnBounce: SpringBounce?)
	SpringBouncesByPart[HitboxPart] = OnBounce
end

--[=[
	Samples flight telemetry and checks swept segment overlap against active spring hitboxes.
	@param TargetPlayer Player -- Gliding player.
	@param ActiveSession Session -- Active glide session.
]=]
function GlideSessionBoostHelper.sampleFlightAndSweptSprings(TargetPlayer: Player, ActiveSession: Session)
	const RootPart = ActiveSession.root
	const PreviousPos, CurrentPos = ActiveSession.springPosition, RootPart.Position
	ActiveSession.springPosition = CurrentPos
	GlideSessionMetricsHelper.sampleMetrics(TargetPlayer, ActiveSession)

	const RunMetrics = ActiveSession.metrics
	if not RunMetrics or RunMetrics.invalid or RunMetrics.finished then
		return
	end
	const HitboxPart = SpringContact.find(PreviousPos, CurrentPos, RootPart.Size.Magnitude * 0.5)
	const BounceHandler = if HitboxPart then SpringBouncesByPart[HitboxPart] else nil
	if BounceHandler then
		BounceHandler(TargetPlayer, RootPart, "sweep")
	end
end

--[=[
	Binds rate-limited client `SpringContact` hint events onto the session janitor.
	@param TargetPlayer Player -- Gliding player.
	@param Character Model -- Active character model.
	@param ActiveSession Session -- Active glide session.
	@param SessionsByPlayer { [Player]: Session } -- Authoritative session map.
	@param SpringContactRemote RemoteEvent -- Session-owned `SpringContact` RemoteEvent.
]=]
function GlideSessionBoostHelper.bindSpringHint(
	TargetPlayer: Player,
	Character: Model,
	ActiveSession: Session,
	SessionsByPlayer: { [Player]: Session },
	SpringContactRemote: RemoteEvent
)
	const RootPart, SessionFolder = ActiveSession.root, ActiveSession.folder
	local LastSpringHint = -math.huge
	ActiveSession.cleanup:Add(SpringContactRemote.OnServerEvent:Connect(function(Sender: Player, SensorCandidate: unknown)
		const Now = os.clock()
		if
			Sender ~= TargetPlayer
			or SessionsByPlayer[TargetPlayer] ~= ActiveSession
			or SessionFolder.Parent ~= RootPart
			or TargetPlayer.Character ~= Character
			or RootPart.Parent ~= Character
			or RootPart.Anchored
			or Now - LastSpringHint < SPRING_HINT_INTERVAL
		then
			return
		end
		LastSpringHint = Now
		if typeof(SensorCandidate) == "Instance" and SensorCandidate:IsA("BasePart") then
			const BounceHandler = SpringBouncesByPart[SensorCandidate]
			if BounceHandler then
				BounceHandler(TargetPlayer, RootPart, "hint")
			end
		end
	end))
end

--[=[
	Validates and applies an upward spring platform bounce to an active glide session.
	@param TargetPlayer Player -- Bouncing player.
	@param ActiveSession Session? -- Active glide session.
	@param RootPart BasePart -- Character `HumanoidRootPart`.
	@param BounceHeight number -- Nominal spring bounce height in studs.
	@param SpringId number -- Authoritative spring serial identifier.
	@param Source SpringSource -- Detection source (`"touch"`, `"sweep"`, or `"hint"`).
	@param OnConsume () -> () -- Callback consuming the spring platform on valid bounce.
]=]
function GlideSessionBoostHelper.bounce(
	TargetPlayer: Player,
	ActiveSession: Session?,
	RootPart: BasePart,
	BounceHeight: number,
	SpringId: number,
	Source: SpringSource,
	OnConsume: () -> ()
)
	const Character = TargetPlayer.Character
	if
		not ActiveSession
		or not ActiveSession.metrics
		or ActiveSession.metrics.invalid
		or ActiveSession.metrics.finished
		or TargetPlayer.Parent ~= Players
		or not Character
		or not Character:IsDescendantOf(Workspace)
		or RootPart.Parent ~= Character
		or RootPart.Anchored
		or RootPart:FindFirstChild("SledRiderWeld")
		or ActiveSession.root ~= RootPart
		or ActiveSession.folder.Parent ~= RootPart
		or ActiveSession.humanoid.Parent ~= Character
		or not (ActiveSession.humanoid.Health > 0)
		or not (BounceHeight > 0 and BounceHeight < math.huge)
	then
		return
	end

	const CurrentPos, CurrentVel = RootPart.Position, RootPart.AssemblyLinearVelocity
	if not GlideSessionMetricsHelper.isFiniteVector(CurrentPos) or not GlideSessionMetricsHelper.isFiniteVector(CurrentVel) then
		return
	end

	const ForwardSpeed = Vector3.new(CurrentVel.X, 0, CurrentVel.Z).Magnitude
	if not (ForwardSpeed < math.huge) then
		return
	end

	const EffectiveRise = BounceHeight * GlideMath.springHeightMultiplier(ForwardSpeed)
	const UpwardSpeed = GlideMath.springLaunchSpeed(EffectiveRise, Workspace.Gravity * ActiveSession.stats.Gravity)
	if not (UpwardSpeed > 0 and UpwardSpeed < math.huge) then
		return
	end

	FlightEnvelope.advance(ActiveSession.envelope, os.clock())
	FlightEnvelope.spring(ActiveSession.envelope, UpwardSpeed)
	GlideSessionMetricsHelper.sampleMetrics(TargetPlayer, ActiveSession)
	if ActiveSession.metrics.invalid then
		return
	end

	OnConsume()
	ActiveSession.bounceSerial += 1
	ActiveSession.folder:SetAttribute("SpringBounce", Vector3.new(ActiveSession.bounceSerial, UpwardSpeed, SpringId))
	if RunTrace.enabled() then
		RunTrace.write(TargetPlayer, "glide.spring", {
			serial = ActiveSession.bounceSerial,
			springId = SpringId,
			source = Source,
			forwardSpeed = ForwardSpeed,
			height = BounceHeight,
			rise = EffectiveRise,
			upwardSpeed = UpwardSpeed,
		})
	end
end

--[=[
	Credits an authoritative boost ring crossing, updates barrel-roll attributes, and fires client receipt.
	@param TargetPlayer Player -- Gliding player.
	@param ActiveSession Session? -- Active glide session.
	@param RootPart BasePart -- Character `HumanoidRootPart`.
	@param RingId string -- Unique ring identifier.
	@param AddedSpeed number -- Speed impulse granted in studs/sec.
	@param IsChainReward boolean? -- True when completing a multi-ring luck chain.
	@param IsContinuousRoll boolean? -- Whether barrel rolls chain continuously.
	@param RollCount number? -- Number of barrel-roll turns to enqueue.
	@return boolean -- True when the boost was accepted and credited.
]=]
function GlideSessionBoostHelper.boost(
	TargetPlayer: Player,
	ActiveSession: Session?,
	RootPart: BasePart,
	RingId: string,
	AddedSpeed: number,
	IsChainReward: boolean?,
	IsContinuousRoll: boolean?,
	RollCount: number?
): boolean
	if
		not ActiveSession
		or not ActiveSession.metrics
		or ActiveSession.metrics.invalid
		or ActiveSession.metrics.finished
		or ActiveSession.root ~= RootPart
		or ActiveSession.folder.Parent ~= RootPart
		or RootPart.Parent ~= TargetPlayer.Character
		or TargetPlayer.Parent ~= Players
		or ActiveSession.humanoid.Health <= 0
		or ActiveSession.rings[RingId]
		or not (AddedSpeed >= 0 and ActiveSession.ringBoostTotal + AddedSpeed < math.huge)
	then
		return false
	end

	FlightEnvelope.advance(ActiveSession.envelope, os.clock())
	FlightEnvelope.speedBoost(ActiveSession.envelope, AddedSpeed, 1)
	GlideSessionMetricsHelper.sampleMetrics(TargetPlayer, ActiveSession)
	if ActiveSession.metrics.invalid then
		return false
	end
	if IsChainReward and not BossProgress.grantRingLuck(TargetPlayer) then
		return false
	end

	ActiveSession.rings[RingId] = true
	ActiveSession.ringBoostTotal += AddedSpeed

	const RollTurns = RollCount or 1
	if RollTurns > 0 then
		const Queue = ActiveSession.rollQueue
		const ServerNow = Workspace:GetServerTimeNow()
		RingRollMath.observe(Queue, (Queue.serial or 0) + RollTurns, ServerNow, ServerNow, IsContinuousRoll)
		ActiveSession.folder:SetAttribute("RingRollContinuous", Queue.continuous)
		ActiveSession.folder:SetAttribute("RingRollEndTime", Queue.endTime)
		ActiveSession.folder:SetAttribute("RingRollSerial", Queue.serial)
	end

	ActiveSession.folder:SetAttribute("RingBoostTotal", ActiveSession.ringBoostTotal)
	ActiveSession.ringBoostReceipt:FireClient(
		TargetPlayer,
		RingId,
		ActiveSession.ringBoostTotal,
		if IsChainReward then RingChainRules.Luck else 0,
		ActiveSession.rollQueue.serial,
		ActiveSession.rollQueue.endTime,
		ActiveSession.rollQueue.continuous
	)
	if RunTrace.enabled() then
		RunTrace.write(TargetPlayer, "glide.ring.confirmed", { ringId = RingId, speed = AddedSpeed, total = ActiveSession.ringBoostTotal })
	end
	return true
end

return table.freeze(GlideSessionBoostHelper)
