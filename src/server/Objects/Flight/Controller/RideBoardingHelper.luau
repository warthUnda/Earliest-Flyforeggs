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
const PackagesFolder = ReplicatedStorage:WaitForChild("Packages") :: Folder
const ObjectsFolder = script.Parent.Parent.Parent :: Folder
const StationControllerFolder = ObjectsFolder:WaitForChild("Station"):WaitForChild("Controller") :: Folder
const EggsPetsControllerFolder = ObjectsFolder:WaitForChild("EggsPets"):WaitForChild("Controller") :: Folder
const ProgressionControllerFolder = ObjectsFolder:WaitForChild("Progression"):WaitForChild("Controller") :: Folder

-- Libraries --
const Charm = require(PackagesFolder:WaitForChild("Charm"))
const GliderNetwork = require(UtilitiesFolder.Network.Controller.GliderNetwork)
const RunTrace = require(UtilitiesFolder.Flight.Core.RunTrace)
const Berths = require(StationControllerFolder:WaitForChild("Berths"))
const Stations = require(StationControllerFolder:WaitForChild("Stations"))
const Sleds = require(StationControllerFolder:WaitForChild("Sleds"))
const GliderEquipment = require(script.Parent:WaitForChild("GliderEquipment"))
const SledEquipment = require(script.Parent:WaitForChild("SledEquipment"))
const BoosterEquipment = require(script.Parent:WaitForChild("BoosterEquipment"))
const RideStoreHelper = require(script.Parent:WaitForChild("RideStoreHelper"))
const RideGeometryHelper = require(script.Parent:WaitForChild("RideGeometryHelper"))
const RideAttachmentHelper = require(script.Parent:WaitForChild("RideAttachmentHelper"))
const RideLifecycleHelper = require(script.Parent:WaitForChild("RideLifecycleHelper"))
const RideStudioHooksHelper = require(script.Parent:WaitForChild("RideStudioHooksHelper"))
const NestSpawns = require(EggsPetsControllerFolder:WaitForChild("SpawnerService"):WaitForChild("NestSpawns"))
const BossProgress = require(ProgressionControllerFolder:WaitForChild("BossProgress"))

-- Configs --
const BUTTON_MODEL_NAME = "GoButton"
const BUTTON_PART_NAME = "Button"
const CLICK_RANGE = 90
const GO_PRESS_DELAY = 0.3

-- Tables --
const RideBoardingHelper = {
	BUTTON_MODEL_NAME = BUTTON_MODEL_NAME,
	BUTTON_PART_NAME = BUTTON_PART_NAME,
	CLICK_RANGE = CLICK_RANGE,
}

-- Functions --
-- ============================================================================
-- 1. SLED BOARDING, RAMP RESERVATIONS & GO BUTTON DISPATCH
-- ============================================================================

--[=[
	Spawns a fresh sled at the start deck, welds and poses the player onto it, and transitions to `readied`.
	@param RideScript Instance -- Authoritative `Ride` ModuleScript.
	@param TargetPlayer Player -- Boarding player.
	@param BerthNumber number -- Station berth index.
	@param RampModel Model -- Mega-ramp model.
	@return boolean -- True when the player was boarded and readied.
]=]
function RideBoardingHelper.boardPlayer(RideScript: Instance, TargetPlayer: Player, BerthNumber: number, RampModel: Model): boolean
	if TargetPlayer:GetAttribute("OnboardingRestoring") == true then
		return false
	end
	const PlayerData = BossProgress.dataOf(TargetPlayer)
	if PlayerData and PlayerData.EggPets.pendingApex then
		GliderNetwork.packets.StationNotice.sendTo("Place your Apex egg at your base before launching again.", TargetPlayer)
		return false
	end

	const WorldRecord = Berths.worldOf(BerthNumber)
	if not WorldRecord or WorldRecord.plate:GetAttribute("Morphing") or WorldRecord.plate:GetAttribute("LipMorphing") then
		return false
	end

	const ExistingSled = Sleds.of(RampModel)
	const CurrentOccupant = if ExistingSled then RideStoreHelper.OccupancyAtom()[ExistingSled] else nil
	const OccupiedByOther = CurrentOccupant ~= nil and CurrentOccupant ~= TargetPlayer
	if OccupiedByOther or RideStoreHelper.RampReservations[RampModel] ~= nil or not Stations.allowed(TargetPlayer, BerthNumber) then
		GliderNetwork.packets.StationNotice.sendTo("Ramp is busy.", TargetPlayer)
		return false
	end

	const Character = TargetPlayer.Character
	const Humanoid = if Character then Character:FindFirstChildOfClass("Humanoid") else nil
	if not Character or not Humanoid or Humanoid.Health <= 0 then
		return false
	end

	const function ResumeReserved(FreedRamp: Model)
		RideBoardingHelper.tryReservedBoard(RideScript, FreedRamp)
	end

	RideLifecycleHelper.setIdle(TargetPlayer, nil, "new boarding", ResumeReserved)
	RunTrace.begin(TargetPlayer)
	if RunTrace.enabled() then
		RunTrace.write(TargetPlayer, "ride.board.begin", { berth = BerthNumber, ramp = RampModel })
	end

	const BerthOwner = Berths.ownerOf(BerthNumber)
	RampModel:SetAttribute("EquippedSledId", SledEquipment.selectedOf(BerthOwner or TargetPlayer))
	Sleds.despawn(RampModel)
	Sleds.prepare(RampModel)

	const SpawnedSled = Sleds.spawn(RampModel)
	if not SpawnedSled then
		warn(`[Ride] berth {BerthNumber} has no sled to start a run on`)
		return false
	end
	SpawnedSled:SetAttribute("RunTraceId", TargetPlayer:GetAttribute("RunTraceId"))
	RideGeometryHelper.placeAtStart(BerthNumber, RampModel, SpawnedSled, Character)

	const GliderId, BoosterId = GliderEquipment.selectedOf(TargetPlayer), BoosterEquipment.selectedOf(TargetPlayer)
	const UndoAttach, DetachRider, RestoreControl = RideAttachmentHelper.attach(TargetPlayer, SpawnedSled, GliderId, BoosterId)
	if not UndoAttach then
		return false
	end

	RideStoreHelper.RideBerths[TargetPlayer], RideStoreHelper.RideSleds[TargetPlayer] = BerthNumber, SpawnedSled
	RideStoreHelper.RunGliders[TargetPlayer] = GliderId
	RideStoreHelper.Detachers[TargetPlayer], RideStoreHelper.Restorers[TargetPlayer] = DetachRider, RestoreControl

	local IsWatchActive = true
	const DiedConn = Humanoid.Died:Connect(function()
		if IsWatchActive then
			RideLifecycleHelper.setIdle(TargetPlayer, nil, "humanoid died", ResumeReserved)
		end
	end)
	RideStoreHelper.Cleanups[TargetPlayer] = function()
		IsWatchActive = false
		DiedConn:Disconnect()
		RideAttachmentHelper.destroyPrompt(SpawnedSled)
		UndoAttach()
	end

	RideAttachmentHelper.ensurePrompt(RampModel, SpawnedSled, function(PromptPlayer: Player, PromptRamp: Model, PromptSled: BasePart)
		RideLifecycleHelper.onPrompt(RideScript, PromptPlayer, PromptRamp, PromptSled, ResumeReserved)
	end)

	Charm.batch(function()
		const NextRuns = table.clone(RideStoreHelper.RunsAtom())
		NextRuns[TargetPlayer] = "readied"
		RideStoreHelper.RunsAtom(NextRuns)
		const NextOcc = table.clone(RideStoreHelper.OccupancyAtom())
		NextOcc[SpawnedSled] = TargetPlayer
		RideStoreHelper.OccupancyAtom(NextOcc)
	end)

	const Step = if PlayerData and PlayerData.Onboarding then PlayerData.Onboarding.step else nil
	if Step == "LaunchFirst" or Step == "FlyFirst" then
		NestSpawns.ensureStarter(TargetPlayer, SpawnedSled.CFrame)
		const BoardedChar = Character
		task.delay(5, function()
			if TargetPlayer.Character == BoardedChar and RideStoreHelper.OccupancyAtom()[SpawnedSled] == TargetPlayer and RideStoreHelper.RunsAtom()[TargetPlayer] == "readied" then
				RideLifecycleHelper.onPrompt(RideScript, TargetPlayer, RampModel, SpawnedSled, ResumeReserved)
			end
		end)
	end

	if RunTrace.enabled() then
		RunTrace.write(TargetPlayer, "ride.phase.readied", { sled = SpawnedSled, berth = BerthNumber })
	end
	return true
end

--[=[
	Attempts to fulfill a pending `GoButton` boarding reservation once its delay expires and the ramp is free.
	@param RideScript Instance -- Authoritative `Ride` ModuleScript.
	@param RampModel Model -- Mega-ramp whose reservation should be checked.
]=]
function RideBoardingHelper.tryReservedBoard(RideScript: Instance, RampModel: Model)
	const Request = RideStoreHelper.RampReservations[RampModel]
	if not Request or not Request.ready then
		return
	end
	const TargetPlayer, BerthNumber = Request.player, Request.berth
	const WorldRecord = Berths.worldOf(BerthNumber)
	const Humanoid = Request.character:FindFirstChildOfClass("Humanoid")

	if
		TargetPlayer.Parent ~= Players
		or TargetPlayer.Character ~= Request.character
		or not Humanoid
		or Humanoid.Health <= 0
		or Stations.currentOf(TargetPlayer) ~= BerthNumber
		or not Stations.allowed(TargetPlayer, BerthNumber)
		or not WorldRecord
		or WorldRecord.ramp ~= RampModel
		or (Request.ownerOnly and Berths.ownerOf(BerthNumber) ~= TargetPlayer)
	then
		RideStoreHelper.RampReservations[RampModel], RideStoreHelper.PendingBoards[TargetPlayer] = nil, nil
		return
	end

	if WorldRecord.plate:GetAttribute("Morphing") or WorldRecord.plate:GetAttribute("LipMorphing") then
		if Berths.ownerOf(BerthNumber) == TargetPlayer then
			Request.ownerOnly = true
		else
			RideStoreHelper.RampReservations[RampModel], RideStoreHelper.PendingBoards[TargetPlayer] = nil, nil
			GliderNetwork.packets.StationNotice.sendTo("Ramp is busy.", TargetPlayer)
		end
		return
	end

	const ActiveSled = Sleds.of(RampModel)
	const Occupant = if ActiveSled then RideStoreHelper.OccupancyAtom()[ActiveSled] else nil
	if ActiveSled and Occupant and Occupant ~= TargetPlayer then
		if Berths.ownerOf(BerthNumber) == TargetPlayer and RideStoreHelper.RunsAtom()[Occupant] == "readied" then
			RideLifecycleHelper.onPrompt(RideScript, Occupant, RampModel, ActiveSled, function(FreedRamp: Model)
				RideBoardingHelper.tryReservedBoard(RideScript, FreedRamp)
			end)
		end
		return
	end

	RideStoreHelper.RampReservations[RampModel], RideStoreHelper.PendingBoards[TargetPlayer] = nil, nil
	RideBoardingHelper.boardPlayer(RideScript, TargetPlayer, BerthNumber, RampModel)
end

--[=[
	Validates a `GoButton` press and queues a short feedback-delayed sled boarding reservation.
	@param RideScript Instance -- Authoritative `Ride` ModuleScript.
	@param TargetPlayer Player -- Player pressing `GoButton`.
	@param ButtonInstance Instance -- Station `GoButton` model.
	@param StudioDistanceBypass boolean? -- Optional Studio test range bypass.
	@return boolean -- True when a boarding reservation was accepted.
]=]
function RideBoardingHelper.pressGo(RideScript: Instance, TargetPlayer: Player, ButtonInstance: Instance, StudioDistanceBypass: boolean?): boolean
	if RideStoreHelper.RunsAtom()[TargetPlayer] ~= nil then
		return false
	end
	const Now = os.clock()
	if Now - (RideStoreHelper.BoardingAt[TargetPlayer] or -math.huge) < 0.35 then
		return false
	end
	RideStoreHelper.BoardingAt[TargetPlayer] = Now
	if TargetPlayer:GetAttribute("OnboardingRestoring") == true or RideStoreHelper.PendingBoards[TargetPlayer] then
		return false
	end

	const BerthNumber = Stations.currentOf(TargetPlayer)
	const WorldRecord = if BerthNumber then Berths.worldOf(BerthNumber) else nil
	if not BerthNumber or not WorldRecord or not WorldRecord.ramp:IsA("Model") or not Stations.allowed(TargetPlayer, BerthNumber) then
		return false
	end

	const EffectiveRange = if StudioDistanceBypass and RunService:IsStudio() then math.huge else CLICK_RANGE
	const GuardedWorld = Berths.buttonWorldFor(TargetPlayer, ButtonInstance, BUTTON_MODEL_NAME, EffectiveRange, BerthNumber)
	if not GuardedWorld or GuardedWorld.plate ~= WorldRecord.plate or GuardedWorld.ramp ~= WorldRecord.ramp then
		return false
	end

	const RampModel, BerthOwner = WorldRecord.ramp, Berths.ownerOf(BerthNumber)
	const IsUpgrading = WorldRecord.plate:GetAttribute("Morphing") == true or WorldRecord.plate:GetAttribute("LipMorphing") == true
	if IsUpgrading and BerthOwner ~= TargetPlayer then
		GliderNetwork.packets.StationNotice.sendTo("Ramp is busy.", TargetPlayer)
		return false
	end

	const ExistingSled = Sleds.of(RampModel)
	const Occupant = if ExistingSled then RideStoreHelper.OccupancyAtom()[ExistingSled] else nil
	const ExistingReservation = RideStoreHelper.RampReservations[RampModel]
	if (Occupant ~= nil and Occupant ~= TargetPlayer) or ExistingReservation ~= nil then
		if BerthOwner ~= TargetPlayer or Occupant == BerthOwner then
			GliderNetwork.packets.StationNotice.sendTo("Ramp is busy.", TargetPlayer)
			return false
		end
	end
	if ExistingReservation then
		RideStoreHelper.PendingBoards[ExistingReservation.player] = nil
		GliderNetwork.packets.StationNotice.sendTo("Ramp is busy.", ExistingReservation.player)
	end

	const NewRequest: RideStoreHelper.BoardRequest = {
		player = TargetPlayer,
		character = TargetPlayer.Character :: Model,
		berth = BerthNumber,
		ramp = RampModel,
		ready = false,
		ownerOnly = IsUpgrading,
	}
	RideStoreHelper.PendingBoards[TargetPlayer], RideStoreHelper.RampReservations[RampModel] = NewRequest, NewRequest
	task.delay(GO_PRESS_DELAY, function()
		if RideStoreHelper.RampReservations[RampModel] == NewRequest then
			NewRequest.ready = true
			RideBoardingHelper.tryReservedBoard(RideScript, RampModel)
		end
	end)
	return true
end

--[=[
	Installs Studio-only `TestLaunch`, `TestBoard`, `TestRide`, `TestReset`, and `TestExit` BindableEvents under `Ride`.
	@param RideScript Instance -- Authoritative `Ride` ModuleScript parent for test BindableEvents.
]=]
function RideBoardingHelper.installStudioHooks(RideScript: Instance)
	RideStudioHooksHelper.install(RideScript, {
		buttonModelName = BUTTON_MODEL_NAME,
		boardPlayer = RideBoardingHelper.boardPlayer,
		tryReservedBoard = RideBoardingHelper.tryReservedBoard,
		pressGo = RideBoardingHelper.pressGo,
	})
end

return table.freeze(RideBoardingHelper)
