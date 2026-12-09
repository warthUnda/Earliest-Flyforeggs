--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const UtilitiesFolder = SharedFolder:WaitForChild("Utilities") :: Folder
const ObjectsFolder = script.Parent.Parent.Parent :: Folder
const StationControllerFolder = ObjectsFolder:WaitForChild("Station"):WaitForChild("Controller") :: Folder
const ProgressionControllerFolder = ObjectsFolder:WaitForChild("Progression"):WaitForChild("Controller") :: Folder

-- Libraries --
const GliderNetwork = require(UtilitiesFolder.Network.Controller.GliderNetwork)
const Berths = require(StationControllerFolder:WaitForChild("Berths"))
const Stations = require(StationControllerFolder:WaitForChild("Stations"))
const Sleds = require(StationControllerFolder:WaitForChild("Sleds"))
const RideStoreHelper = require(script.Parent:WaitForChild("RideStoreHelper"))
const RideLifecycleHelper = require(script.Parent:WaitForChild("RideLifecycleHelper"))
const BossProgress = require(ProgressionControllerFolder:WaitForChild("BossProgress"))

-- Configs --
export type BoardingCallbacks = {
	buttonModelName: string,
	boardPlayer: (Instance, Player, number, Model) -> boolean,
	tryReservedBoard: (Instance, Model) -> (),
	pressGo: (Instance, Player, Instance, boolean?) -> boolean,
}

-- Tables --
const RideStudioHooksHelper = {}

-- Functions --
-- ============================================================================
-- 1. STUDIO TROUBLESHOOTING & ACCEPTANCE HARNESS BINDABLE HOOKS
-- ============================================================================

const function ResetStudioRun(
	RideScript: Instance,
	TargetPlayer: Player,
	RampModel: Model,
	Callbacks: BoardingCallbacks
): boolean
	const function ResumeReserved(FreedRamp: Model)
		Callbacks.tryReservedBoard(RideScript, FreedRamp)
	end
	const PlayerData = BossProgress.dataOf(TargetPlayer)
	if PlayerData and PlayerData.EggPets.pendingApex then
		return RideLifecycleHelper.onExitPrompt(TargetPlayer, nil, nil, ResumeReserved)
	end
	const BerthNumber = RideStoreHelper.RideBerths[TargetPlayer] or Stations.currentOf(TargetPlayer)
	const WorldRecord = if BerthNumber then Berths.worldOf(BerthNumber) else nil
	if not BerthNumber or not WorldRecord or WorldRecord.ramp ~= RampModel or not Stations.allowed(TargetPlayer, BerthNumber) then
		return false
	end
	const ExistingSled = Sleds.of(RampModel)
	const Occupant = if ExistingSled then RideStoreHelper.OccupancyAtom()[ExistingSled] else nil
	const OccupiedByOther = Occupant ~= nil and Occupant ~= TargetPlayer
	if OccupiedByOther or RideStoreHelper.RampReservations[RampModel] ~= nil then
		GliderNetwork.packets.StationNotice.sendTo("Ramp is busy.", TargetPlayer)
		return false
	end
	return Callbacks.boardPlayer(RideScript, TargetPlayer, BerthNumber, RampModel)
end

--[=[
	Installs Studio-only `TestLaunch`, `TestBoard`, `TestRide`, `TestReset`, and `TestExit` BindableEvents under `Ride`.
	@param RideScript Instance -- Authoritative `Ride` ModuleScript parent for test BindableEvents.
	@param Callbacks BoardingCallbacks -- Boarding and reservation operations.
]=]
function RideStudioHooksHelper.install(RideScript: Instance, Callbacks: BoardingCallbacks)
	if not RunService:IsStudio() then
		return
	end

	const function ResumeReserved(FreedRamp: Model)
		Callbacks.tryReservedBoard(RideScript, FreedRamp)
	end

	const function ResolveTestRig(Requested: Player?): (Player?, BasePart?, Model?)
		const TargetPlayer = Requested or Players:GetPlayers()[1]
		if not TargetPlayer then
			return nil, nil, nil
		end
		const BerthNumber = RideStoreHelper.RideBerths[TargetPlayer] or Stations.currentOf(TargetPlayer)
		const WorldRecord = if BerthNumber then Berths.worldOf(BerthNumber) else nil
		if not WorldRecord or not WorldRecord.ramp:IsA("Model") then
			return TargetPlayer, nil, nil
		end
		return TargetPlayer, Sleds.of(WorldRecord.ramp), WorldRecord.ramp
	end

	const function MakeHook(HookName: string, Callback: (Player?) -> ())
		const HookEvent = Instance.new("BindableEvent")
		HookEvent.Name = HookName
		HookEvent.Parent = RideScript
		HookEvent.Event:Connect(Callback)
	end

	MakeHook("TestLaunch", function(Requested: Player?)
		const TargetPlayer, ActiveSled, RampModel = ResolveTestRig(Requested)
		if TargetPlayer and ActiveSled and RampModel and RideStoreHelper.OccupancyAtom()[ActiveSled] == TargetPlayer and RideStoreHelper.RunsAtom()[TargetPlayer] == "readied" then
			RideLifecycleHelper.launch(RideScript, TargetPlayer, RampModel, ActiveSled, ResumeReserved)
		end
	end)

	MakeHook("TestBoard", function(Requested: Player?)
		const TargetPlayer = Requested or Players:GetPlayers()[1]
		const BerthNumber = if TargetPlayer then Stations.currentOf(TargetPlayer) else nil
		const WorldRecord = if BerthNumber then Berths.worldOf(BerthNumber) else nil
		const GoButton = if WorldRecord then WorldRecord.plate:FindFirstChild(Callbacks.buttonModelName) else nil
		if TargetPlayer and WorldRecord and WorldRecord.ramp:IsA("Model") and GoButton then
			Callbacks.pressGo(RideScript, TargetPlayer, GoButton, true)
		end
	end)

	MakeHook("TestRide", function(Requested: Player?)
		const TargetPlayer = Requested or Players:GetPlayers()[1]
		const BerthNumber = if TargetPlayer then Stations.currentOf(TargetPlayer) else nil
		const WorldRecord = if BerthNumber then Berths.worldOf(BerthNumber) else nil
		if not TargetPlayer or not BerthNumber or not WorldRecord or not WorldRecord.ramp:IsA("Model") then
			return
		end
		RideLifecycleHelper.setIdle(TargetPlayer, nil, nil, ResumeReserved)
		Callbacks.boardPlayer(RideScript, TargetPlayer, BerthNumber, WorldRecord.ramp)
		const SpawnedSled = Sleds.of(WorldRecord.ramp)
		if SpawnedSled and RideStoreHelper.OccupancyAtom()[SpawnedSled] == TargetPlayer then
			RideLifecycleHelper.launch(RideScript, TargetPlayer, WorldRecord.ramp, SpawnedSled, ResumeReserved)
		end
	end)

	MakeHook("TestReset", function(Requested: Player?)
		const TargetPlayer, _, RampModel = ResolveTestRig(Requested)
		if TargetPlayer and RampModel then
			ResetStudioRun(RideScript, TargetPlayer, RampModel, Callbacks)
		end
	end)

	MakeHook("TestExit", function(Requested: Player?)
		const TargetPlayer = Requested or Players:GetPlayers()[1]
		if TargetPlayer then
			RideLifecycleHelper.onExitPrompt(TargetPlayer, nil, nil, ResumeReserved)
		end
	end)
end

return table.freeze(RideStudioHooksHelper)
