--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const ServerScriptService = game:GetService("ServerScriptService") :: ServerScriptService
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const SharedUtilities = SharedFolder:WaitForChild("Utilities") :: Folder
const FlightCore = SharedUtilities:WaitForChild("Flight"):WaitForChild("Core") :: Folder
const NetworkController = SharedUtilities:WaitForChild("Network"):WaitForChild("Controller") :: Folder

const ServerRoot = ServerScriptService:WaitForChild("Server") :: Folder
const ObjectsFolder = ServerRoot:WaitForChild("Objects") :: Folder
const StationController = ObjectsFolder:WaitForChild("Station"):WaitForChild("Controller") :: Folder
const ProgressionController = ObjectsFolder:WaitForChild("Progression"):WaitForChild("Controller") :: Folder

-- Libraries --
const Berths = require(StationController:WaitForChild("Berths"))
const Stations = require(StationController:WaitForChild("Stations"))
const BossProgress = require(ProgressionController:WaitForChild("BossProgress"))
const ProgressAnalytics = require(ProgressionController:WaitForChild("ProgressAnalytics"))
const RunTrace = require(FlightCore:WaitForChild("RunTrace"))
const EggsPetsNetwork = require(NetworkController:WaitForChild("EggsPetsNetwork"))
const DeliveryState = require(script.Parent.Parent:WaitForChild("DeliveryState"))
const NestSpawns = require(script.Parent.Parent:WaitForChild("SpawnerService"):WaitForChild("NestSpawns"))
const EggPets = require(script.Parent.Parent:WaitForChild("EggPets"))
const MotionHelper = require(script.Parent:WaitForChild("NestCaptureMotionHelper"))
const CarryHelper = require(script.Parent:WaitForChild("NestCaptureCarryHelper"))
const AnimationApplier = require(script.Parent:WaitForChild("AnimationApplier"))

-- Configs --
type CapturePhase = DeliveryState.Phase
type Capture = MotionHelper.Capture
type Cheer = MotionHelper.Cheer
type ReturnTransition = MotionHelper.ReturnTransition

export type SequenceContext = {
	pending: { [Player]: Capture },
	carrying: { [Player]: Capture },
	cheering: { [Player]: Cheer },
	returning: { [Player]: ReturnTransition },
	nextReturnSerial: () -> number,
	phaseOf: (Player) -> CapturePhase?,
	setPhase: (Player, CapturePhase?) -> (),
	stopCheer: (Player, Capture?) -> boolean,
	cancelReturn: (Player) -> (),
	cancelPending: (Player, Capture?) -> (),
	onPlacePrompt: (Player) -> (),
}

-- Tables --
const NestCaptureSequenceHelper = {}

-- Local Functions --
const function HandleCoverFailure(
	Context: SequenceContext,
	TargetPlayer: Player,
	Character: Model,
	Root: BasePart,
	ActiveCapture: Capture?,
	Transition: ReturnTransition,
	AliveNow: () -> boolean,
	HasApex: boolean,
	Teleport: (number?) -> boolean,
	TraceId: any,
	TraceRunId: any
): boolean
	if RunTrace.enabled() then
		RunTrace.write(TargetPlayer, "return.server.cover_failed", {
			traceId = TraceId,
			runId = TraceRunId,
			transitionId = Transition.id,
			phase = Transition.phase,
			alive = AliveNow(),
			captureMatches = Context.pending[TargetPlayer] == ActiveCapture,
		})
	end
	const Recover = AliveNow() and Context.pending[TargetPlayer] == ActiveCapture
	Context.cancelPending(TargetPlayer, ActiveCapture)
	if not ActiveCapture and TargetPlayer.Character == Character then
		AnimationApplier.ReleaseCharacterMotion(Character)
	end
	if Recover and Teleport(Stations.returnOf(TargetPlayer, HasApex)) then
		BossProgress.onboardingEvent(TargetPlayer, "Returned")
		if HasApex then
			task.defer(EggPets.restoreApex, TargetPlayer)
		end
		return true
	end
	return false
end

-- Functions --

-- ============================================================================
-- 1. LANDING CELEBRATION & STATION RETURN TRANSITION
-- ============================================================================

--[=[
	Plays the character's cheer animation after egg arrival or landing, optionally
	preserving capture phase across fallback station returns.

	@param Context SequenceContext -- Shared NestCapture sequence state.
	@param TargetPlayer Player -- Player celebrating.
	@param Duration number -- Celebration duration in seconds.
	@param PreserveState boolean? -- True to keep Celebrating phase after completion.
	@return boolean -- True when the player remained alive and uncancelled.
]=]
function NestCaptureSequenceHelper.Celebrate(
	Context: SequenceContext,
	TargetPlayer: Player,
	Duration: number,
	PreserveState: boolean?
): boolean
	const Character = TargetPlayer.Character
	const Humanoid = if Character then Character:FindFirstChildOfClass("Humanoid") else nil
	if not Character or not Humanoid or Humanoid.Health <= 0 then
		return false
	end

	const ActiveCapture = Context.pending[TargetPlayer]
	const Previous = Context.cheering[TargetPlayer]
	local ActiveCheer: Cheer = { character = Character, capture = ActiveCapture, track = nil }
	if Previous then
		if Previous.egg and Previous.character == Character and not ActiveCapture and Context.phaseOf(TargetPlayer) == "Landing" then
			ActiveCheer = Previous
		else
			Context.stopCheer(TargetPlayer, Previous.capture)
		end
	end

	Context.cheering[TargetPlayer] = ActiveCheer
	Context.setPhase(TargetPlayer, "Celebrating")
	const TraceId, TraceRunId = TargetPlayer:GetAttribute("RunTraceId"), TargetPlayer:GetAttribute("RunTraceRunId")
	if RunTrace.enabled() then
		RunTrace.write(TargetPlayer, "capture.celebrate.begin", { duration = Duration, hasEgg = ActiveCapture ~= nil, preserveState = PreserveState })
	end

	ActiveCheer.track = AnimationApplier.PlayCheerAnimation(Character, Humanoid, ActiveCapture == nil)

	task.wait(Duration)
	if Context.cheering[TargetPlayer] ~= ActiveCheer then
		if RunTrace.enabled() then
			RunTrace.write(TargetPlayer, "capture.celebrate.cancelled", { traceId = TraceId, runId = TraceRunId, reason = "replaced cheer" })
		end
		return false
	end
	Context.stopCheer(TargetPlayer, ActiveCapture)

	const AliveNow = TargetPlayer.Parent ~= nil
		and TargetPlayer.Character == Character
		and Humanoid.Health > 0
		and (
			not ActiveCapture
			or (
				Context.pending[TargetPlayer] == ActiveCapture
				and TargetPlayer.Character == ActiveCapture.character
			)
		)
	if not ActiveCapture and not PreserveState and Context.phaseOf(TargetPlayer) == "Celebrating" then
		Context.setPhase(TargetPlayer, if Context.carrying[TargetPlayer] then "Carrying" else nil)
	end
	if RunTrace.enabled() then
		RunTrace.write(TargetPlayer, "capture.celebrate.end", { traceId = TraceId, runId = TraceRunId, alive = AliveNow })
	end
	return AliveNow
end

--[=[
	Coordinates the client Cover/Reveal screen wipe, teleports the player back to
	their station berth, consumes any reserved nest, and attaches carried eggs.

	@param Context SequenceContext -- Shared NestCapture sequence state.
	@param TargetPlayer Player -- Player returning to station.
	@param Teleport (number?) -> boolean -- Ride station teleport callback.
	@return boolean -- True when the full Cover -> Teleport -> Reveal cycle completed.
]=]
function NestCaptureSequenceHelper.ReturnToStation(
	Context: SequenceContext,
	TargetPlayer: Player,
	Teleport: (number?) -> boolean
): boolean
	const TraceId, TraceRunId = TargetPlayer:GetAttribute("RunTraceId"), TargetPlayer:GetAttribute("RunTraceRunId")
	if RunTrace.enabled() then
		RunTrace.write(TargetPlayer, "return.server.begin", RunTrace.snapshot(TargetPlayer))
	end
	const Character = TargetPlayer.Character
	const Humanoid = if Character then Character:FindFirstChildOfClass("Humanoid") else nil
	const Root = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
	if Context.returning[TargetPlayer] or not Character or not Humanoid or not Root or not Root:IsA("BasePart") or Humanoid.Health <= 0 then
		return false
	end

	const ActiveCapture = Context.pending[TargetPlayer]
	const function AliveNow(): boolean
		return TargetPlayer.Parent ~= nil and TargetPlayer.Character == Character and Humanoid.Health > 0
	end
	const Data = BossProgress.dataOf(TargetPlayer)
	const HasApex = Data ~= nil and Data.EggPets.pendingApex ~= nil
	const Transition: ReturnTransition = { id = Context.nextReturnSerial(), phase = "Covering" }
	Context.returning[TargetPlayer] = Transition
	Context.setPhase(TargetPlayer, "Returning")
	if RunTrace.enabled() then
		RunTrace.write(TargetPlayer, "return.server.cover", { transitionId = Transition.id, hasEgg = ActiveCapture ~= nil })
	end

	const Berth = Stations.returnOf(TargetPlayer, ActiveCapture ~= nil or HasApex)
	const World = if Berth then Berths.worldOf(Berth) else nil
	EggsPetsNetwork.packets.NestReturnCommand.sendTo({
		id = Transition.id,
		phase = "Cover",
		destination = if World then World.spawn.Position else Root.Position,
		berth = Berth,
	}, TargetPlayer)

	local Deadline = os.clock() + 10
	while Context.returning[TargetPlayer] == Transition and AliveNow() and Context.pending[TargetPlayer] == ActiveCapture and Transition.phase ~= "Covered" and os.clock() < Deadline do
		task.wait(0.03)
	end
	if Context.returning[TargetPlayer] ~= Transition then
		return false
	end
	if not AliveNow() or Context.pending[TargetPlayer] ~= ActiveCapture or Transition.phase ~= "Covered" then
		return HandleCoverFailure(Context, TargetPlayer, Character, Root, ActiveCapture, Transition, AliveNow, HasApex, Teleport, TraceId, TraceRunId)
	end

	Context.pending[TargetPlayer] = nil
	if ActiveCapture then
		MotionHelper.StopWaterWalk(ActiveCapture)
		CarryHelper.ReleaseCharacter(ActiveCapture)
	end
	if RunTrace.enabled() then
		RunTrace.write(TargetPlayer, "return.server.teleport_begin", { transitionId = Transition.id })
	end

	const ReservedNest = if ActiveCapture then assert(ActiveCapture.nest, "Captured world egg has no reserved nest") else nil
	if not Teleport(Berth) or not AliveNow() or (ReservedNest ~= nil and not NestSpawns.collectReserved(ReservedNest)) then
		if RunTrace.enabled() then
			RunTrace.write(TargetPlayer, "return.server.teleport_failed", { traceId = TraceId, runId = TraceRunId, transitionId = Transition.id, alive = AliveNow() })
		end
		if Context.returning[TargetPlayer] == Transition then
			Context.cancelReturn(TargetPlayer)
			Context.setPhase(TargetPlayer, if Context.carrying[TargetPlayer] then "Carrying" else nil)
		end
		if ActiveCapture and ReservedNest then
			NestSpawns.releaseReservation(ReservedNest)
			ActiveCapture.egg:Destroy()
		elseif TargetPlayer.Character == Character and Root:IsDescendantOf(Workspace) then
			Root.Anchored = false
			Root:SetNetworkOwnershipAuto()
		end
		return false
	end

	if ActiveCapture then
		CarryHelper.AttachEgg(Context.carrying, Context.onPlacePrompt, TargetPlayer, ActiveCapture)
		const Zone = ActiveCapture.egg:GetAttribute("EggNumber")
		if type(Zone) == "number" then
			ProgressAnalytics.egg(TargetPlayer, Zone)
		end
	elseif HasApex and Data and Data.EggPets.pendingApex then
		const Reward = Data.EggPets.pendingApex
		CarryHelper.AttachEgg(Context.carrying, Context.onPlacePrompt, TargetPlayer, {
			character = Character,
			savedEggId = Reward.id,
			savedEggKind = "Apex",
			egg = EggPets.apexModel(TargetPlayer, Reward),
			rig = {},
		})
	end

	const RequiresEgg = Context.carrying[TargetPlayer] ~= nil
	Transition.phase = "Revealing"
	if RunTrace.enabled() then
		RunTrace.write(TargetPlayer, "return.server.reveal", { traceId = TraceId, runId = TraceRunId, transitionId = Transition.id, hasEgg = RequiresEgg, state = RunTrace.snapshot(TargetPlayer, Root) })
	end
	EggsPetsNetwork.packets.NestReturnCommand.sendTo({
		id = Transition.id,
		phase = "Reveal",
		destination = Root.Position,
		berth = Berth,
		requiresEgg = RequiresEgg,
	}, TargetPlayer)

	Deadline = os.clock() + 10
	while Context.returning[TargetPlayer] == Transition and AliveNow() and Transition.phase ~= "Revealed" and os.clock() < Deadline do
		task.wait(0.03)
	end
	if Context.returning[TargetPlayer] ~= Transition then
		return false
	end
	const WasRevealed = Transition.phase == "Revealed"
	if WasRevealed then
		Context.returning[TargetPlayer] = nil
	else
		Context.cancelReturn(TargetPlayer)
	end
	if AliveNow() then
		Context.setPhase(TargetPlayer, if Context.carrying[TargetPlayer] then "Carrying" else nil)
		BossProgress.onboardingEvent(TargetPlayer, "Returned")
	end
	if RunTrace.enabled() then
		RunTrace.write(TargetPlayer, "return.server.complete", { traceId = TraceId, runId = TraceRunId, transitionId = Transition.id, revealed = WasRevealed, alive = AliveNow() })
	end
	return WasRevealed
end

return NestCaptureSequenceHelper
