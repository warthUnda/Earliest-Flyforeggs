--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const ServerScriptService = game:GetService("ServerScriptService") :: ServerScriptService
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const PackagesFolder = ReplicatedStorage:WaitForChild("Packages") :: Folder
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const SharedUtilities = SharedFolder:WaitForChild("Utilities") :: Folder
const FlightCore = SharedUtilities:WaitForChild("Flight"):WaitForChild("Core") :: Folder
const NetworkController = SharedUtilities:WaitForChild("Network"):WaitForChild("Controller") :: Folder

const ServerRoot = ServerScriptService:WaitForChild("Server") :: Folder
const ObjectsFolder = ServerRoot:WaitForChild("Objects") :: Folder
const ProgressionController = ObjectsFolder:WaitForChild("Progression"):WaitForChild("Controller") :: Folder

-- Libraries --
const Charm = require(PackagesFolder:WaitForChild("Charm"))
const EggsPetsNetwork = require(NetworkController:WaitForChild("EggsPetsNetwork"))
const BossProgress = require(ProgressionController:WaitForChild("BossProgress"))
const RunTrace = require(FlightCore:WaitForChild("RunTrace"))
const DeliveryState = require(script.Parent:WaitForChild("DeliveryState"))
const NestSpawns = require(script.Parent:WaitForChild("SpawnerService"):WaitForChild("NestSpawns"))
const Capturing = require(script.Parent:WaitForChild("Capturing"))
const MotionHelper = require(script.Parent:WaitForChild("Capturing"):WaitForChild("NestCaptureMotionHelper"))
const CarryHelper = require(script.Parent:WaitForChild("Capturing"):WaitForChild("NestCaptureCarryHelper"))
const SequenceHelper = require(script.Parent:WaitForChild("Capturing"):WaitForChild("NestCaptureSequenceHelper"))
const WatcherHelper = require(script.Parent:WaitForChild("Capturing"):WaitForChild("NestCaptureWatcherHelper"))

-- Configs --
type CapturePhase = DeliveryState.Phase
type Capture = MotionHelper.Capture
type Cheer = MotionHelper.Cheer
type ReturnTransition = MotionHelper.ReturnTransition

-- Variables --
local ReturnSerial = 0 :: number
local Started = false :: boolean

-- Tables --
const Phases = Charm.atom({} :: { [Player]: CapturePhase? })
const Returning = {} :: { [Player]: ReturnTransition }
const Pending = {} :: { [Player]: Capture }
const Carrying = {} :: { [Player]: Capture }
const LastPlacementRequest = {} :: { [Player]: number }
const Cheering = {} :: { [Player]: Cheer }
const NestCapture = {}

-- Local Functions --
const function PhaseOf(TargetPlayer: Player): CapturePhase?
	return Phases()[TargetPlayer]
end

const function SetPhase(TargetPlayer: Player, NextPhase: CapturePhase?)
	const Previous = Phases()
	if Previous[TargetPlayer] ~= NextPhase then
		const NextMap = table.clone(Previous)
		NextMap[TargetPlayer] = NextPhase
		Phases(NextMap)
	end
	TargetPlayer:SetAttribute("NestCaptureState", NextPhase)
end

const function CancelReturn(TargetPlayer: Player)
	const Current = Returning[TargetPlayer]
	if not Current then
		return
	end
	if RunTrace.enabled() then
		RunTrace.write(TargetPlayer, "return.cancel", { id = Current.id, phase = Current.phase })
	end
	Returning[TargetPlayer] = nil
	if TargetPlayer.Parent then
		EggsPetsNetwork.packets.NestReturnCommand.sendTo({
			id = Current.id,
			phase = "Cancel",
		}, TargetPlayer)
	end
end

const function StopCheer(TargetPlayer: Player, Expected: Capture?): boolean
	const ActiveCheer = Cheering[TargetPlayer]
	if not ActiveCheer or (Expected and ActiveCheer.capture ~= Expected) then
		return false
	end
	Cheering[TargetPlayer] = nil
	if ActiveCheer.track then
		ActiveCheer.track:Stop(0.1)
		ActiveCheer.track:Destroy()
	end
	if ActiveCheer.egg then
		ActiveCheer.egg:Destroy()
	end
	return true
end

const function PlaceEgg(TargetPlayer: Player, RequestedPoint: Vector3?): boolean
	if PhaseOf(TargetPlayer) ~= "Carrying" then
		return false
	end
	return CarryHelper.PlaceCarriedEgg(Carrying, function(ClearedPlayer: Player)
		SetPhase(ClearedPlayer, nil)
	end, TargetPlayer, RequestedPoint)
end

const function OnPlacePrompt(TargetPlayer: Player)
	PlaceEgg(TargetPlayer, nil)
end

const function CancelPending(TargetPlayer: Player, Expected: Capture?)
	if RunTrace.enabled() then
		RunTrace.write(TargetPlayer, "capture.cancel", { expectedNest = if Expected then Expected.nest else nil, state = RunTrace.snapshot(TargetPlayer) })
	end
	const ActiveCapture = Pending[TargetPlayer]
	if Expected and ActiveCapture ~= Expected then
		return
	end
	const StoppedCheer = StopCheer(TargetPlayer, Expected)
	if not ActiveCapture then
		CancelReturn(TargetPlayer)
		const State = PhaseOf(TargetPlayer)
		if State == "Landing" or State == "Returning" or (StoppedCheer and State == "Celebrating") then
			SetPhase(TargetPlayer, if Carrying[TargetPlayer] then "Carrying" else nil)
		end
		return
	end
	Pending[TargetPlayer] = nil
	MotionHelper.StopWaterWalk(ActiveCapture)
	CancelReturn(TargetPlayer)
	const Humanoid = ActiveCapture.character:FindFirstChildOfClass("Humanoid")
	const Root = ActiveCapture.character:FindFirstChild("HumanoidRootPart")
	if Humanoid and Root and Root:IsA("BasePart") and Root:IsDescendantOf(Workspace) then
		Humanoid:MoveTo(Root.Position)
	end
	NestSpawns.releaseReservation(assert(ActiveCapture.nest, "Captured world egg has no reserved nest"))
	CarryHelper.ReleaseCharacter(ActiveCapture)
	ActiveCapture.egg:Destroy()
	SetPhase(TargetPlayer, nil)
end

const function ClearPlayer(TargetPlayer: Player)
	CancelPending(TargetPlayer)
	CancelReturn(TargetPlayer)
	const CarriedCapture = Carrying[TargetPlayer]
	if CarriedCapture then
		Carrying[TargetPlayer] = nil
		CarryHelper.RemoveRig(CarriedCapture)
		CarriedCapture.egg:Destroy()
		if CarriedCapture.savedEggKind ~= "Apex" then
			BossProgress.onboardingEvent(TargetPlayer, "FirstEggLost")
		end
	end
	SetPhase(TargetPlayer, nil)
end

const function CarrySaved(TargetPlayer: Player, EggId: string, EggModel: Model, Kind: "Fusion" | "Apex"): boolean
	const Data = BossProgress.dataOf(TargetPlayer)
	const Reward = if Data then (if Kind == "Apex" then Data.EggPets.pendingApex else Data.EggPets.pendingFusion) else nil
	const Character = TargetPlayer.Character
	const Root = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
	const Humanoid = if Character then Character:FindFirstChildOfClass("Humanoid") else nil
	if not Reward or Reward.id ~= EggId or PhaseOf(TargetPlayer) ~= nil or Pending[TargetPlayer] or Carrying[TargetPlayer] or not Character or not Root or not Root:IsA("BasePart") or not Humanoid or Humanoid.Health <= 0 then
		return false
	end
	SetPhase(TargetPlayer, "Carrying")
	CarryHelper.AttachEgg(Carrying, OnPlacePrompt, TargetPlayer, { character = Character, savedEggId = EggId, savedEggKind = Kind, egg = EggModel, rig = {} })
	return true
end

const SequenceContext: SequenceHelper.SequenceContext = {
	pending = Pending,
	carrying = Carrying,
	cheering = Cheering,
	returning = Returning,
	nextReturnSerial = function(): number
		ReturnSerial += 1
		return ReturnSerial
	end,
	phaseOf = PhaseOf,
	setPhase = SetPhase,
	stopCheer = StopCheer,
	cancelReturn = CancelReturn,
	cancelPending = CancelPending,
	onPlacePrompt = OnPlacePrompt,
}

EggsPetsNetwork.packets.NestReturnAck.listen(function(Payload: EggsPetsNetwork.NestReturnAckPayload, TargetPlayer: Player?)
	if not TargetPlayer then
		return
	end
	const TransitionId = Payload.id
	const TransitionPhase = Payload.phase
	const Current = Returning[TargetPlayer]
	if not Current or TransitionId ~= Current.id then
		if RunTrace.sample(TargetPlayer, "return.rejected_receipt") and RunTrace.enabled() then
			RunTrace.write(TargetPlayer, "return.receipt_rejected", { id = TransitionId, phase = TransitionPhase, expected = if Current then Current.id else nil })
		end
		return
	end
	if RunTrace.enabled() then
		RunTrace.write(TargetPlayer, "return.receipt", { id = TransitionId, phase = TransitionPhase, previous = Current.phase })
	end
	if TransitionPhase == "Covered" and Current.phase == "Covering" then
		Current.phase = "Covered"
	elseif TransitionPhase == "Revealed" and Current.phase == "Revealing" then
		Current.phase = "Revealed"
	end
end)

EggsPetsNetwork.packets.PlaceCarriedEgg.listen(function(Point: Vector3, TargetPlayer: Player?)
	if not TargetPlayer then
		return
	end
	const Now = os.clock()
	if typeof(Point) == "Vector3" and Now - (LastPlacementRequest[TargetPlayer] or -math.huge) >= 0.1 then
		LastPlacementRequest[TargetPlayer] = Now
		PlaceEgg(TargetPlayer, Point)
	end
end)

-- Functions --

-- ============================================================================
-- 1. PUBLIC CAPTURE, CELEBRATION & DELIVERY API
-- ============================================================================

--[=[
	Returns a player's active nest capture / egg delivery phase, or nil when idle.

	@param TargetPlayer Player -- Player to query.
	@return CapturePhase? -- Current delivery phase.
]=]
function NestCapture.phaseOf(TargetPlayer: Player): CapturePhase?
	return PhaseOf(TargetPlayer)
end

--[=[
	Equips a saved pending fusion egg onto the player's character in the Carrying phase.

	@param TargetPlayer Player -- Owning player.
	@param EggId string -- Pending fusion egg ID.
	@param EggModel Model -- Prepared fusion egg visual model.
	@return boolean -- True when attached.
]=]
function NestCapture.carryFusion(TargetPlayer: Player, EggId: string, EggModel: Model): boolean
	return CarrySaved(TargetPlayer, EggId, EggModel, "Fusion")
end

--[=[
	Equips a saved pending Apex egg onto the player's character in the Carrying phase.

	@param TargetPlayer Player -- Owning player.
	@param EggId string -- Pending Apex egg ID.
	@param EggModel Model -- Prepared Apex egg visual model.
	@return boolean -- True when attached.
]=]
function NestCapture.carryApex(TargetPlayer: Player, EggId: string, EggModel: Model): boolean
	return CarrySaved(TargetPlayer, EggId, EggModel, "Apex")
end

--[=[
	Transitions a player into the Landing phase and displays any claimed Apex egg prop ahead of them.

	@param TargetPlayer Player -- Landed player.
]=]
function NestCapture.landed(TargetPlayer: Player)
	StopCheer(TargetPlayer)
	SetPhase(TargetPlayer, "Landing")
	WatcherHelper.SpawnApexLandingEgg(Cheering, TargetPlayer)
end

--[=[
	Plays a landing or capture celebration cheer for the specified duration.

	@param TargetPlayer Player -- Player celebrating.
	@param Duration number -- Duration in seconds.
	@param PreserveState boolean? -- Optional flag to keep Celebrating phase on exit.
	@return boolean -- True when completed while alive.
]=]
function NestCapture.celebrate(TargetPlayer: Player, Duration: number, PreserveState: boolean?): boolean
	return SequenceHelper.Celebrate(SequenceContext, TargetPlayer, Duration, PreserveState)
end

--[=[
	Cancels any pending automated nest walk or return transition for a player.

	@param TargetPlayer Player -- Player to cancel.
	@param Expected Capture? -- Optional specific capture token to match.
]=]
function NestCapture.cancelPending(TargetPlayer: Player, Expected: Capture?)
	CancelPending(TargetPlayer, Expected)
end

--[=[
	Runs the Cover/Teleport/Reveal station return handshake and equips captured or Apex eggs.

	@param TargetPlayer Player -- Returning player.
	@param Teleport (number?) -> boolean -- Ride station teleport callback.
	@return boolean -- True when revealed cleanly at station.
]=]
function NestCapture.returnToStation(TargetPlayer: Player, Teleport: (number?) -> boolean): boolean
	return SequenceHelper.ReturnToStation(SequenceContext, TargetPlayer, Teleport)
end

--[=[
	Reserves a nearby nest after landing and begins the automated approach walk.

	@param TargetPlayer Player -- Landed player.
	@param LandingPosition Vector3 -- World landing position.
	@param GroundY number -- World landing ground Y.
	@param Teleport (number?) -> boolean -- Ride station teleport callback.
	@return boolean -- True when a nearby nest was reserved and approach started.
]=]
function NestCapture.begin(TargetPlayer: Player, LandingPosition: Vector3, GroundY: number, Teleport: (number?) -> boolean): boolean
	const Data = BossProgress.dataOf(TargetPlayer)
	const HasPendingRewards = Data ~= nil and (Data.EggPets.pendingFusion ~= nil or Data.EggPets.pendingApex ~= nil)
	return Capturing.ActivateSequence(SequenceContext, HasPendingRewards, TargetPlayer, LandingPosition, GroundY, Teleport)
end

--[=[
	Starts the carried-egg placement availability loop and movement-mode control locks.
]=]
function NestCapture.start()
	if Started then
		return
	end
	Started = true
	WatcherHelper.StartWatchers(Carrying, LastPlacementRequest, PhaseOf, ClearPlayer)
end

DeliveryState.bind(NestCapture)

return NestCapture
