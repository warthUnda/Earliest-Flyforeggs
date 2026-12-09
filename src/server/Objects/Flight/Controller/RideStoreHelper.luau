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

-- Libraries --
const Charm = require(PackagesFolder:WaitForChild("Charm"))
const RunTrace = require(UtilitiesFolder.Flight.Core.RunTrace)
const RideState = require(script.Parent:WaitForChild("RideState"))

-- Configs --
export type Phase = RideState.Phase
export type Flight = RideState.Flight

export type FlightSeed = {
	id: number,
	startedAt: number,
	origin: Vector3,
	position: Vector3,
	speed: number,
}

export type BoardRequest = {
	player: Player,
	character: Model,
	berth: number,
	ramp: Model,
	ready: boolean,
	ownerOnly: boolean,
}

-- Variables --
local NextRunId = 0

const RetiredSledsFolder = Instance.new("Folder")
RetiredSledsFolder.Name = "RetiredSleds"
RetiredSledsFolder.Parent = Workspace

-- Tables --
const LipRungsAtom = Charm.atom({} :: { [Instance]: number? })
const RunsAtom = Charm.atom({} :: { [Player]: Phase })
const OccupancyAtom = Charm.atom({} :: { [Instance]: Player })

const RunIds = {} :: { [Player]: number }
const BoardingAt = {} :: { [Player]: number }
const FlightSeeds = {} :: { [Player]: FlightSeed }
const Cleanups = {} :: { [Player]: (() -> ())? }
const Detachers = {} :: { [Player]: (() -> ())? }
const Restorers = {} :: { [Player]: (() -> ())? }
const RunGliders = {} :: { [Player]: string }
const PendingBoards = {} :: { [Player]: BoardRequest }
const RampReservations = {} :: { [Model]: BoardRequest }
const RideBerths = {} :: { [Player]: number }
const RideSleds = {} :: { [Player]: BasePart }

const RideStoreHelper = {
	LipRungsAtom = LipRungsAtom,
	RunsAtom = RunsAtom,
	OccupancyAtom = OccupancyAtom,
	RunIds = RunIds,
	BoardingAt = BoardingAt,
	FlightSeeds = FlightSeeds,
	Cleanups = Cleanups,
	Detachers = Detachers,
	Restorers = Restorers,
	RunGliders = RunGliders,
	PendingBoards = PendingBoards,
	RampReservations = RampReservations,
	RideBerths = RideBerths,
	RideSleds = RideSleds,
	RetiredSledsFolder = RetiredSledsFolder,
}

-- Functions --
-- ============================================================================
-- 1. CENTRALIZED RIDE ATOMS, SEEDS & TUNING READERS
-- ============================================================================

--[=[
	Reads a numeric override attribute off the `Ride` ModuleScript or returns `Fallback`.
	@param RideScript Instance -- Authoritative `Ride` ModuleScript instance.
	@param AttributeName string -- Attribute key to inspect.
	@param Fallback number -- Default tuning constant.
	@return number -- Effective tuning value.
]=]
function RideStoreHelper.tuningNumber(RideScript: Instance, AttributeName: string, Fallback: number): number
	const OverrideValue = RideScript:GetAttribute(AttributeName)
	if type(OverrideValue) == "number" then
		return OverrideValue
	end
	return Fallback
end

--[=[
	Allocates and assigns the next monotonic run ID to a launching player.
	@param TargetPlayer Player -- Player starting a slide run.
	@return number -- Newly assigned run ID.
]=]
function RideStoreHelper.allocateRunId(TargetPlayer: Player): number
	NextRunId += 1
	RunIds[TargetPlayer] = NextRunId
	return NextRunId
end

--[=[
	Returns the active run ID for a player, or nil when idle.
	@param TargetPlayer Player -- Player to query.
	@return number? -- Active run ID or nil.
]=]
function RideStoreHelper.runIdOf(TargetPlayer: Player): number?
	return RunIds[TargetPlayer]
end

--[=[
	Returns the current authoritative run phase for a player, or nil when idle.
	@param TargetPlayer Player -- Player to query.
	@return Phase? -- Current run phase or nil.
]=]
function RideStoreHelper.phaseOf(TargetPlayer: Player): Phase?
	return RunsAtom()[TargetPlayer]
end

--[=[
	Updates a single player's run phase in `RunsAtom`.
	@param TargetPlayer Player -- Player transitioning phases.
	@param NextPhase Phase? -- Target phase or nil for idle.
]=]
function RideStoreHelper.setPhase(TargetPlayer: Player, NextPhase: Phase?)
	RunsAtom(function(CurrentRuns: { [Player]: Phase })
		if CurrentRuns[TargetPlayer] == NextPhase then
			return CurrentRuns
		end
		const Updated = table.clone(CurrentRuns)
		Updated[TargetPlayer] = NextPhase :: any
		return Updated
	end)
end

--[=[
	Records the earned lip length upgrade rung (`0..11`) on a ramp.
	@param RampInstance Instance -- Mega-ramp instance.
	@param Rung number -- Zero-based lip rung.
]=]
function RideStoreHelper.setLipRung(RampInstance: Instance, Rung: number)
	LipRungsAtom(function(CurrentRungs: { [Instance]: number? })
		if (CurrentRungs[RampInstance] or 0) == Rung then
			return CurrentRungs
		end
		const Updated = table.clone(CurrentRungs)
		Updated[RampInstance] = if Rung == 0 then nil else Rung
		return Updated
	end)
end

--[=[
	Returns the earned lip length upgrade rung (`0..11`) recorded for a ramp.
	@param RampInstance Instance -- Mega-ramp instance.
	@return number -- Zero-based lip rung.
]=]
function RideStoreHelper.lipRungOf(RampInstance: Instance): number
	return LipRungsAtom()[RampInstance] or 0
end

--[=[
	Captures a server-observed flight seed from the sled's momentum at takeoff or pre-release exit ring boost.
	@param TargetPlayer Player -- Rider transitioning to flight.
	@param SledPart BasePart -- Active physics sled part.
]=]
function RideStoreHelper.seedFlight(TargetPlayer: Player, SledPart: BasePart)
	const ActiveRunId = RunIds[TargetPlayer]
	if not ActiveRunId then
		return
	end
	const Character = TargetPlayer.Character
	const RootCandidate = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
	const SeedPos = if RootCandidate and RootCandidate:IsA("BasePart") then RootCandidate.Position else SledPart.Position
	local SeedVel = SledPart:GetVelocityAtPosition(SeedPos)
	local SeedSpeed = SeedVel.Magnitude
	if SeedSpeed < 1e-3 then
		SeedVel = SledPart.AssemblyLinearVelocity
		SeedSpeed = SeedVel.Magnitude
	end

	const PreviousSeed = FlightSeeds[TargetPlayer]
	FlightSeeds[TargetPlayer] = {
		id = ActiveRunId,
		startedAt = os.clock(),
		origin = if PreviousSeed and PreviousSeed.id == ActiveRunId then PreviousSeed.origin else SeedPos,
		position = SeedPos,
		speed = SeedSpeed,
	}
	if RunTrace.enabled() then
		RunTrace.write(TargetPlayer, "ride.flight.seeded", {
			position = SeedPos,
			velocity = SeedVel,
			speed = SeedSpeed,
		})
	end
end

--[=[
	Returns the active `Flight` descriptor for a gliding player with a live character, or nil.
	@param TargetPlayer Player -- Player to query.
	@return Flight? -- Active flight state or nil.
]=]
function RideStoreHelper.flightOf(TargetPlayer: Player): Flight?
	const ActiveRunId = RunIds[TargetPlayer]
	const Seed = FlightSeeds[TargetPlayer]
	if not ActiveRunId or not Seed or Seed.id ~= ActiveRunId or RunsAtom()[TargetPlayer] ~= "gliding" then
		return nil
	end
	const Character = TargetPlayer.Character
	const RootPart = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
	const Humanoid = if Character then Character:FindFirstChildOfClass("Humanoid") else nil
	if not RootPart or not RootPart:IsA("BasePart") or not Humanoid or Humanoid.Health <= 0 then
		return nil
	end
	return {
		id = ActiveRunId,
		phase = "gliding",
		root = RootPart,
		sled = RideSleds[TargetPlayer],
		startedAt = Seed.startedAt,
		startPosition = Seed.position,
		startSpeed = Seed.speed,
	}
end

return table.freeze(RideStoreHelper)
