--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService
const ServerScriptService = game:GetService("ServerScriptService") :: ServerScriptService
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const PackagesFolder = ReplicatedStorage:WaitForChild("Packages") :: Folder
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const SharedUtilities = SharedFolder:WaitForChild("Utilities") :: Folder
const ApexBirdsCore = SharedUtilities:WaitForChild("ApexBirds"):WaitForChild("Core") :: Folder
const EggsPetsCore = SharedUtilities:WaitForChild("EggsPets") :: Folder
const NetworkController = SharedUtilities:WaitForChild("Network"):WaitForChild("Controller") :: Folder

const ServerRoot = ServerScriptService:WaitForChild("Server") :: Folder
const ObjectsFolder = ServerRoot:WaitForChild("Objects") :: Folder
const FlightController = ObjectsFolder:WaitForChild("Flight"):WaitForChild("Controller") :: Folder
const ProgressionController = ObjectsFolder:WaitForChild("Progression"):WaitForChild("Controller") :: Folder

-- Libraries --
const Janitor = require(PackagesFolder:WaitForChild("Janitor"))
const Rules = require(ApexBirdsCore:WaitForChild("ApexBirdRules"))
const Route = require(ApexBirdsCore:WaitForChild("ApexBirdRoute"))
const Sources = require(ApexBirdsCore:WaitForChild("ApexBirdRoutes"))
const EggPetPools = require(EggsPetsCore:WaitForChild("info"):WaitForChild("EggPetPools"))
const Network = require(NetworkController:WaitForChild("GliderNetwork"))
const Progress = require(ProgressionController:WaitForChild("BossProgress"))
const RideState = require(FlightController:WaitForChild("RideState"))
const GlideSession = require(FlightController:WaitForChild("GlideSession"))
const EggPets = require(script.Parent:WaitForChild("EggPets"))

-- Configs --
type Bird = {
	zone: number,
	slot: number,
	route: Route.Route,
	record: Folder?,
	active: boolean,
	generation: number,
	startedAt: number,
	respawnAt: number,
	routeOffsetSeconds: number,
	mutation: EggPetPools.Mutation,
	eggRarity: "Epic" | "Legendary",
	weight: number,
}

type Sample = {
	runId: number,
	root: BasePart,
	position: Vector3,
	at: number,
}

type Candidate = {
	bird: Bird,
	player: Player,
	runId: number,
	at: number,
	position: Vector3,
}

-- Variables --
local Owner = nil :: any
local Stopped = true :: boolean
const Rng = Random.new()

-- Tables --
const Birds = {} :: { [string]: Bird }
const RouteEpochs = {} :: { [number]: number }
const Samples = {} :: { [Player]: Sample }
const ClaimedRuns = {} :: { [Player]: number }
const ApexBirds = {}

-- Local Functions --
local ScheduleBird: (Bird) -> ()

const function ActivateBird(TargetBird: Bird)
	const Record = TargetBird.record
	if Stopped or not Record or TargetBird.active then
		return
	end
	const Now = Workspace:GetServerTimeNow()
	if TargetBird.generation == 0 or TargetBird.respawnAt > 0 then
		TargetBird.generation += 1
		TargetBird.mutation = Rules.mutation(Rng:NextNumber())
		TargetBird.weight = Rng:NextNumber()
		TargetBird.eggRarity = Rules.eggRarity(Rng:NextNumber())
	end
	const Epoch = RouteEpochs[TargetBird.zone] or Now
	RouteEpochs[TargetBird.zone] = Epoch
	const LapDuration = TargetBird.route.length / TargetBird.route.speed
	const MaxZonePopulation = Rules.population(4, TargetBird.zone)
	TargetBird.routeOffsetSeconds = (Now - Epoch + (TargetBird.slot - 1) * LapDuration / MaxZonePopulation) % LapDuration
	TargetBird.active = true
	TargetBird.startedAt = Now
	TargetBird.respawnAt = 0

	Record:SetAttribute("Generation", TargetBird.generation)
	Record:SetAttribute("StartedAt", TargetBird.startedAt)
	Record:SetAttribute("RouteOffsetSeconds", TargetBird.routeOffsetSeconds)
	Record:SetAttribute("RespawnAt", nil)
	Record:SetAttribute("Mutation", TargetBird.mutation)
	Record:SetAttribute("EggRarity", TargetBird.eggRarity)
	Record:SetAttribute("ClaimedAt", nil)
	Record:SetAttribute("ClaimedBy", nil)
	Record:SetAttribute("ClaimPosition", nil)
	Record:SetAttribute("State", "Active")
	Network.packets.StationNotice.sendToAll(`Apex bird spotted in {Rules.Zones[TargetBird.zone].name}!`)
end

ScheduleBird = function(TargetBird: Bird)
	const Record = TargetBird.record
	if Stopped or not Record or not Owner then
		return
	end
	const Key = `Spawn{Record.Name}`
	const DelaySeconds = math.max(0, TargetBird.respawnAt - Workspace:GetServerTimeNow())
	Owner:Add(
		task.delay(DelaySeconds, function()
			if Stopped or TargetBird.record ~= Record then
				return
			end
			Owner:RemoveNoClean(Key)
			if Workspace:GetServerTimeNow() < TargetBird.respawnAt then
				ScheduleBird(TargetBird)
			else
				ActivateBird(TargetBird)
			end
		end),
		true,
		Key
	)
end

const function SecureBirdClaim(
	TargetBird: Bird,
	TargetPlayer: Player,
	RunId: number,
	CrossingAt: number,
	Position: Vector3
): boolean
	const Record = TargetBird.record
	if
		not TargetBird.active
		or not Record
		or not Owner
		or ClaimedRuns[TargetPlayer] == RunId
		or not GlideSession.canReward(TargetPlayer, RunId)
	then
		return false
	end

	TargetBird.active = false
	const PreviousRun = ClaimedRuns[TargetPlayer]
	ClaimedRuns[TargetPlayer] = RunId

	const Ok: boolean, ResultOrErr: any = pcall(
		EggPets.secureApex,
		TargetPlayer,
		TargetBird.zone,
		TargetBird.eggRarity,
		TargetBird.mutation,
		TargetBird.weight
	)
	local SecuredId: any = ResultOrErr
	if not Ok then
		warn("[ApexBirds] reward preparation failed", ResultOrErr)
		const Data = Progress.dataOf(TargetPlayer)
		SecuredId = if Data and Data.EggPets.pendingApex then Data.EggPets.pendingApex.id else nil
	end
	if type(SecuredId) ~= "string" then
		TargetBird.active = true
		ClaimedRuns[TargetPlayer] = PreviousRun
		return false
	end

	const EggId = SecuredId :: string
	const Now = Workspace:GetServerTimeNow()
	TargetPlayer:SetAttribute("ApexEggClaimPosition", Position)
	TargetPlayer:SetAttribute("ApexEggBirdId", Record.Name)
	TargetPlayer:SetAttribute("ApexEggRunId", RunId)
	TargetPlayer:SetAttribute("ApexEggClaimAt", Now)

	TargetBird.respawnAt = Now + Rules.RespawnSeconds
	Record:SetAttribute("RespawnAt", TargetBird.respawnAt)
	Record:SetAttribute("ClaimedAt", Now)
	Record:SetAttribute("CrossingAt", CrossingAt)
	Record:SetAttribute("ClaimedBy", TargetPlayer.UserId)
	Record:SetAttribute("ClaimPosition", Position)
	Record:SetAttribute("State", "Claimed")
	Network.packets.StationNotice.sendTo("You stole the Apex egg!", TargetPlayer)
	ScheduleBird(TargetBird)

	const SaveKey = `Save{TargetPlayer.UserId}_{EggId}`
	Owner:Add(
		task.defer(function()
			const Saved = Progress.awaitApexSaved(TargetPlayer, EggId)
			if not Saved and TargetPlayer.Parent == Players then
				warn(`[ApexBirds] pending egg {EggId} retained for save retry for {TargetPlayer.UserId}`)
			end
			Owner:RemoveNoClean(SaveKey)
		end),
		true,
		SaveKey
	)
	return true
end

const function ReconcilePopulation(
	ReplicatedFolder: Folder,
	Routes: { [number]: Route.Route },
	PresentPlayers: { [Player]: boolean }
)
	if not Owner then
		return
	end
	local PlayerCount = 0
	for _ in PresentPlayers do
		PlayerCount += 1
	end
	ReplicatedFolder:SetAttribute("ActivePlayers", PlayerCount)
	ReplicatedFolder:SetAttribute("MaxBirdsPerZone", Rules.population(PlayerCount, #Rules.Zones))

	for Zone, Definition in Rules.Zones do
		const TargetCount = Rules.population(PlayerCount, Zone)
		for Slot = 1, Rules.population(4, Zone) do
			const Key = if Slot == 1 then tostring(Zone) else `{Zone}_{Slot}`
			local CurrentBird = Birds[Key]
			if Slot <= TargetCount then
				if not CurrentBird then
					CurrentBird = {
						zone = Zone,
						slot = Slot,
						route = Routes[Zone],
						record = nil,
						generation = 0,
						startedAt = 0,
						respawnAt = Workspace:GetServerTimeNow() + 3 + (Zone - 1) * 4 + (Slot - 1) * 0.25,
						routeOffsetSeconds = 0,
						active = false,
						mutation = "Golden",
						eggRarity = "Epic",
						weight = 0,
					}
					Birds[Key] = CurrentBird
				end
				if CurrentBird and not CurrentBird.record then
					const Record = Instance.new("Folder")
					Record.Name = Key
					Record:SetAttribute("Zone", Zone)
					Record:SetAttribute("Slot", Slot)
					Record:SetAttribute("Bird", Definition.bird)
					Record:SetAttribute("State", "Waiting")
					Record:SetAttribute("Generation", CurrentBird.generation)
					Record:SetAttribute("StartedAt", CurrentBird.startedAt)
					Record:SetAttribute("RouteOffsetSeconds", CurrentBird.routeOffsetSeconds)
					Record:SetAttribute("RespawnAt", CurrentBird.respawnAt)
					Record:SetAttribute("EggRarity", CurrentBird.eggRarity)
					CurrentBird.record = Record
					Record.Parent = ReplicatedFolder
					ScheduleBird(CurrentBird)
				end
			elseif CurrentBird and CurrentBird.record then
				Owner:Remove(`Spawn{Key}`)
				CurrentBird.active = false
				CurrentBird.record:Destroy()
				CurrentBird.record = nil
			end
		end
	end
end

const function CollectBirdCrossings(
	TargetPlayer: Player,
	PriorSample: Sample,
	CurrentPosition: Vector3,
	RunId: number,
	Now: number,
	DeltaTime: number,
	Parameters: RaycastParams,
	Candidates: { Candidate }
)
	for _, ActiveBird: Bird in Birds do
		if not ActiveBird.active or PriorSample.at < ActiveBird.startedAt then
			continue
		end
		const FromPos = Route.position(
			ActiveBird.route,
			PriorSample.at - ActiveBird.startedAt + ActiveBird.routeOffsetSeconds
		)
		const ToPos = Route.position(ActiveBird.route, Now - ActiveBird.startedAt + ActiveBird.routeOffsetSeconds)
		const Fraction = Rules.crossing(PriorSample.position, CurrentPosition, FromPos, ToPos, Rules.CaptureRadius)
		if not Fraction then
			continue
		end
		const PlayerPoint = PriorSample.position:Lerp(CurrentPosition, Fraction)
		const BirdPoint = FromPos:Lerp(ToPos, Fraction)
		if Workspace:Raycast(PlayerPoint, BirdPoint - PlayerPoint, Parameters) then
			continue
		end
		table.insert(Candidates, {
			bird = ActiveBird,
			player = TargetPlayer,
			runId = RunId,
			at = PriorSample.at + DeltaTime * Fraction,
			position = BirdPoint,
		})
	end
end

const function EnsureStarted()
	if not Stopped then
		return
	end
	Stopped = false
	Owner = Janitor.new()

	const ReplicatedFolder = Instance.new("Folder")
	ReplicatedFolder.Name = "ApexBirds"
	ReplicatedFolder:SetAttribute("CaptureRadius", Rules.CaptureRadius)
	Owner:Add(ReplicatedFolder)

	const Routes = {} :: { [number]: Route.Route }
	const PresentPlayers = {} :: { [Player]: boolean }
	for Zone, Source in Sources do
		Routes[Zone] = Route.new(Source.points, Source.speed)
	end

	const function Reconcile()
		ReconcilePopulation(ReplicatedFolder, Routes, PresentPlayers)
	end

	ReplicatedFolder.Parent = ReplicatedStorage
	Owner:Add(
		Players.PlayerAdded:Connect(function(JoinedPlayer: Player)
			if JoinedPlayer.Parent == Players then
				PresentPlayers[JoinedPlayer] = true
				Reconcile()
			end
		end),
		"Disconnect"
	)

	for _, ExistingPlayer: Player in Players:GetPlayers() do
		PresentPlayers[ExistingPlayer] = true
	end
	Reconcile()

	local Elapsed = 0 :: number
	Owner:Add(
		RunService.Heartbeat:Connect(function(DeltaTime: number)
			Elapsed += DeltaTime
			if Elapsed >= Rules.ClaimStep then
				Elapsed = 0
				ApexBirds.CheckRangeAndApply()
			end
		end),
		"Disconnect"
	)

	Owner:Add(
		Players.PlayerRemoving:Connect(function(LeavingPlayer: Player)
			Samples[LeavingPlayer] = nil
			ClaimedRuns[LeavingPlayer] = nil
			PresentPlayers[LeavingPlayer] = nil
			Reconcile()
		end),
		"Disconnect"
	)

	Owner:Add(function()
		Stopped = true
		table.clear(Samples)
		table.clear(ClaimedRuns)
		table.clear(Birds)
		table.clear(RouteEpochs)
		table.clear(PresentPlayers)
	end, true)

	Owner:Add(
		script.Destroying:Connect(function()
			Owner:Destroy()
		end),
		"Disconnect"
	)
end

-- Functions --

-- ============================================================================
-- 1. APEX BIRD RANGE CHECK & CLAIM APPLICATION
-- ============================================================================

--[=[
	Checks whether any gliding players are currently within an active Apex bird's capture range
	and applies unobstructed egg claims, respawn scheduling, and player/bird state changes.
]=]
function ApexBirds.CheckRangeAndApply()
	EnsureStarted()
	if Stopped then
		return
	end
	const Now = Workspace:GetServerTimeNow()
	const ConnectedPlayers = Players:GetPlayers()
	const Excluded = {} :: { Instance }
	for _, ConnectedPlayer: Player in ConnectedPlayers do
		if ConnectedPlayer.Character then
			table.insert(Excluded, ConnectedPlayer.Character)
		end
	end

	const Parameters = RaycastParams.new()
	Parameters.RespectCanCollide = true
	Parameters.FilterDescendantsInstances = Excluded

	const Candidates = {} :: { Candidate }
	const Seen = {} :: { [Player]: boolean }
	const ActiveRideApi = RideState.get()

	for _, ConnectedPlayer: Player in ConnectedPlayers do
		const Flight = ActiveRideApi.flightOf(ConnectedPlayer)
		const Data = Progress.dataOf(ConnectedPlayer)
		if
			not Flight
			or not Data
			or ConnectedPlayer:GetAttribute("OnboardingComplete") ~= true
			or Data.EggPets.pendingApex ~= nil
			or Data.EggPets.pendingFusion ~= nil
			or ClaimedRuns[ConnectedPlayer] == Flight.id
		then
			continue
		end

		Seen[ConnectedPlayer] = true
		const CurrentPosition = Flight.root.Position
		const PriorSample = Samples[ConnectedPlayer]
		Samples[ConnectedPlayer] = {
			runId = Flight.id,
			root = Flight.root,
			position = CurrentPosition,
			at = Now,
		}
		if not PriorSample or PriorSample.runId ~= Flight.id or PriorSample.root ~= Flight.root then
			continue
		end

		const DeltaTime = Now - PriorSample.at
		const SpeedBound = GlideSession.speedBound(ConnectedPlayer, CurrentPosition.Y)
		if
			DeltaTime <= 0
			or DeltaTime > 0.5
			or not SpeedBound
			or (CurrentPosition - PriorSample.position).Magnitude > (SpeedBound + 20) * DeltaTime * 1.2 + 12
		then
			continue
		end

		CollectBirdCrossings(
			ConnectedPlayer,
			PriorSample,
			CurrentPosition,
			Flight.id,
			Now,
			DeltaTime,
			Parameters,
			Candidates
		)
	end

	for SampledPlayer: Player in Samples do
		if not Seen[SampledPlayer] then
			Samples[SampledPlayer] = nil
		end
	end

	table.sort(Candidates, function(Left: Candidate, Right: Candidate): boolean
		if Left.at ~= Right.at then
			return Left.at < Right.at
		end
		return Left.player.UserId < Right.player.UserId
	end)

	for _, Entry: Candidate in Candidates do
		SecureBirdClaim(Entry.bird, Entry.player, Entry.runId, Entry.at, Entry.position)
	end
end

return table.freeze(ApexBirds)
