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

const ServerRoot = ServerScriptService:WaitForChild("Server") :: Folder
const ObjectsFolder = ServerRoot:WaitForChild("Objects") :: Folder
const StationController = ObjectsFolder:WaitForChild("Station"):WaitForChild("Controller") :: Folder

-- Libraries --
const Janitor = require(PackagesFolder:WaitForChild("Janitor"))
const Sleds = require(StationController:WaitForChild("Sleds"))
const WorldHelper = require(script.Parent:WaitForChild("BossesWorldHelper"))
const CombatHelper = require(script.Parent:WaitForChild("BossesCombatHelper"))

-- Configs --
export type BossId = WorldHelper.BossId
export type HitResult = WorldHelper.HitResult

type Target = WorldHelper.Target
type Gate = WorldHelper.Gate
type JanitorObject = WorldHelper.JanitorObject
type Sample = CombatHelper.Sample

-- Variables --
local CourseDirection = Vector3.new(-1, 0, 0)
local Started = false :: boolean

-- Tables --
const Targets = {} :: { [BossId]: Target }
const Gates = {} :: { [BossId]: Gate }
const HitLedger = {} :: { [Player]: { runId: number, bossId: BossId } }
const Samples = {} :: { [Player]: Sample }
const PendingReturns = {} :: { [Player]: { runId: number } }
const PlayerJanitors = {} :: { [Player]: JanitorObject }
const CharacterJanitors = {} :: { [Player]: JanitorObject }
const SledJanitors = {} :: { [Player]: JanitorObject }
const CharacterRefs = {} :: { [Player]: Model }
const SledRefs = {} :: { [Player]: BasePart }

const WorldRigContext: WorldHelper.WorldRigContext = {
	targets = Targets,
	gates = Gates,
	playerJanitors = PlayerJanitors,
	characterJanitors = CharacterJanitors,
	sledJanitors = SledJanitors,
	characterRefs = CharacterRefs,
	sledRefs = SledRefs,
}

const CombatContext: CombatHelper.CombatContext = {
	targets = Targets,
	gates = Gates,
	hitLedger = HitLedger,
	samples = Samples,
	pendingReturns = PendingReturns,
	getCourseDirection = function(): Vector3
		return CourseDirection
	end,
}

const Bosses = {}

-- Local Functions --
const function BindPlayer(TargetPlayer: Player)
	if PlayerJanitors[TargetPlayer] then
		return
	end
	const PlayerJanitor = Janitor.new()
	PlayerJanitors[TargetPlayer] = PlayerJanitor
	PlayerJanitor:Add(
		TargetPlayer.CharacterAdded:Connect(function(_Character: Model)
			WorldHelper.SyncPlayer(WorldRigContext, TargetPlayer, true)
		end),
		"Disconnect"
	)
	PlayerJanitor:Add(
		TargetPlayer.CharacterRemoving:Connect(function(Character: Model)
			if CharacterRefs[TargetPlayer] == Character then
				const OldCharJanitor = CharacterJanitors[TargetPlayer]
				if OldCharJanitor then
					OldCharJanitor:Destroy()
				end
				CharacterJanitors[TargetPlayer] = nil
				CharacterRefs[TargetPlayer] = nil
			end
		end),
		"Disconnect"
	)
	PlayerJanitor:Add(
		TargetPlayer:GetAttributeChangedSignal("BossesDefeated"):Connect(function()
			WorldHelper.SyncPlayer(WorldRigContext, TargetPlayer, true)
		end),
		"Disconnect"
	)
	WorldHelper.SyncPlayer(WorldRigContext, TargetPlayer, true)
end

const function UnbindPlayer(TargetPlayer: Player)
	HitLedger[TargetPlayer] = nil
	const PlayerJanitor = PlayerJanitors[TargetPlayer]
	if PlayerJanitor then
		PlayerJanitor:Destroy()
	end
	const CharJanitor = CharacterJanitors[TargetPlayer]
	if CharJanitor then
		CharJanitor:Destroy()
	end
	const SledJanitor = SledJanitors[TargetPlayer]
	if SledJanitor then
		SledJanitor:Destroy()
	end
	PlayerJanitors[TargetPlayer] = nil
	CharacterJanitors[TargetPlayer] = nil
	SledJanitors[TargetPlayer] = nil
	CharacterRefs[TargetPlayer] = nil
	SledRefs[TargetPlayer] = nil
	Samples[TargetPlayer] = nil
	PendingReturns[TargetPlayer] = nil
end

const function OnSledAdded(AddedInstance: Instance)
	if not AddedInstance:IsA("BasePart") or AddedInstance.Name ~= Sleds.SLED_NAME then
		return
	end
	for _, ConnectedPlayer: Player in Players:GetPlayers() do
		if WorldHelper.CurrentSled(ConnectedPlayer) == AddedInstance then
			WorldHelper.SyncPlayer(WorldRigContext, ConnectedPlayer, true)
			return
		end
	end
end

-- Functions --

-- ============================================================================
-- 1. BOSS COURSE STARTUP & POST-SIMULATION LOOP
-- ============================================================================

--[=[
	Loads Workspace.BossCourse, binds per-player gate NoCollisionConstraints, and
	starts the PostSimulation boss impact and gate-boundary enforcement loop.
]=]
function Bosses.start()
	if Started then
		return
	end
	const Loaded: boolean, LoadedDirection: Vector3 = WorldHelper.LoadWorld(Targets, Gates)
	if not Loaded then
		return
	end
	CourseDirection = LoadedDirection
	Started = true

	Players.PlayerAdded:Connect(BindPlayer)
	Players.PlayerRemoving:Connect(UnbindPlayer)
	Workspace.DescendantAdded:Connect(OnSledAdded)
	RunService.PostSimulation:Connect(function(DeltaTime: number)
		for _, ConnectedPlayer: Player in Players:GetPlayers() do
			WorldHelper.SyncPlayer(WorldRigContext, ConnectedPlayer, false)
			CombatHelper.StepPlayer(CombatContext, ConnectedPlayer, DeltaTime)
		end
	end)

	for _, ExistingPlayer: Player in Players:GetPlayers() do
		BindPlayer(ExistingPlayer)
	end
	print("[Bosses] ready")
end

return Bosses
