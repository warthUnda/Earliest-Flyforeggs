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
const ObjectsFolder = script.Parent.Parent.Parent :: Folder
const StationControllerFolder = ObjectsFolder:WaitForChild("Station"):WaitForChild("Controller") :: Folder
const EggsPetsControllerFolder = ObjectsFolder:WaitForChild("EggsPets"):WaitForChild("Controller") :: Folder
const ProgressionControllerFolder = ObjectsFolder:WaitForChild("Progression"):WaitForChild("Controller") :: Folder

-- Libraries --
const Charm = require(PackagesFolder:WaitForChild("Charm"))
const SledCatalog = require(UtilitiesFolder.Flight.Core.SledCatalog)
const LandingGround = require(UtilitiesFolder.Flight.Core.LandingGround)
const RunTrace = require(UtilitiesFolder.Flight.Core.RunTrace)
const Berths = require(StationControllerFolder:WaitForChild("Berths"))
const Stations = require(StationControllerFolder:WaitForChild("Stations"))
const GlideSession = require(script.Parent:WaitForChild("GlideSession"))
const RideStoreHelper = require(script.Parent:WaitForChild("RideStoreHelper"))
const RideGeometryHelper = require(script.Parent:WaitForChild("RideGeometryHelper"))
const RideAttachmentHelper = require(script.Parent:WaitForChild("RideAttachmentHelper"))
const RideHeadingHelper = require(script.Parent:WaitForChild("RideHeadingHelper"))
const NestCapture = require(EggsPetsControllerFolder:WaitForChild("NestCapture"))
const EggPets = require(EggsPetsControllerFolder:WaitForChild("EggPets"))
const BossProgress = require(ProgressionControllerFolder:WaitForChild("BossProgress"))

-- Tables --
const RideLifecycleHelper = {}

-- Functions --
-- ============================================================================
-- 1. UNIFIED RUN CLEANUP, LAUNCH EXECUTION & STATION RETURN
-- ============================================================================

--[=[
	Clears all run state, reservations, welds, and constraints for a player through one idempotent exit path.
	@param TargetPlayer Player -- Player returning to idle.
	@param PreserveCaptureReturn boolean? -- True during station return after landing capture/celebration.
	@param Reason string? -- Diagnostic cleanup reason.
	@param OnTryReservedBoard (Model) -> () -- Callback resuming queued boarding on the freed ramp.
]=]
function RideLifecycleHelper.setIdle(
	TargetPlayer: Player,
	PreserveCaptureReturn: boolean?,
	Reason: string?,
	OnTryReservedBoard: (Model) -> ()
)
	if RunTrace.enabled() then
		RunTrace.write(TargetPlayer, "ride.cleanup", {
			reason = Reason or "idle",
			phase = RideStoreHelper.RunsAtom()[TargetPlayer],
			preserveCaptureReturn = PreserveCaptureReturn,
			state = RunTrace.snapshot(TargetPlayer),
		})
	end

	const PendingReq = RideStoreHelper.PendingBoards[TargetPlayer]
	RideStoreHelper.PendingBoards[TargetPlayer] = nil
	if PendingReq and RideStoreHelper.RampReservations[PendingReq.ramp] == PendingReq then
		RideStoreHelper.RampReservations[PendingReq.ramp] = nil
	end

	const OldBerth, OldSled = RideStoreHelper.RideBerths[TargetPlayer], RideStoreHelper.RideSleds[TargetPlayer]
	RideStoreHelper.RideBerths[TargetPlayer], RideStoreHelper.RideSleds[TargetPlayer] = nil, nil

	if not PreserveCaptureReturn then
		NestCapture.cancelPending(TargetPlayer)
	end
	GlideSession.stop(TargetPlayer)
	if RideStoreHelper.RunsAtom()[TargetPlayer] == nil then
		return
	end

	RideStoreHelper.RunIds[TargetPlayer] = nil
	RideStoreHelper.FlightSeeds[TargetPlayer] = nil
	RideStoreHelper.RunGliders[TargetPlayer] = nil

	const UndoCallback = RideStoreHelper.Cleanups[TargetPlayer]
	RideStoreHelper.Cleanups[TargetPlayer] = nil
	RideStoreHelper.Detachers[TargetPlayer] = nil
	RideStoreHelper.Restorers[TargetPlayer] = nil

	Charm.batch(function()
		RideStoreHelper.RunsAtom(function(CurrentRuns)
			const Updated = table.clone(CurrentRuns)
			Updated[TargetPlayer] = nil
			return Updated
		end)
		RideStoreHelper.OccupancyAtom(function(CurrentOccupancy)
			const Updated = table.clone(CurrentOccupancy)
			for SledKey: Instance, Rider: Player in pairs(CurrentOccupancy) do
				if Rider == TargetPlayer then
					Updated[SledKey] = nil
				end
			end
			return Updated
		end)
		if UndoCallback then
			UndoCallback()
		end
	end)

	if OldSled then
		OldSled:Destroy()
	end
	task.defer(EggPets.restoreApex, TargetPlayer)

	const OldWorld = if OldBerth then Berths.worldOf(OldBerth) else nil
	if OldWorld and OldWorld.ramp:IsA("Model") then
		task.defer(OnTryReservedBoard, OldWorld.ramp)
	end
end

--[=[
	Teleports an active or landed rider back to their home or visited station spawn and restores character ownership.
	@param TargetPlayer Player -- Returning player.
	@param PlaceStanding boolean? -- True to raycast exact standing height on the spawn plate.
	@param DestinationBerth number? -- Optional explicit berth override.
	@param OnTryReservedBoard (Model) -> () -- Queued boarding resume callback.
	@return boolean -- True when teleported back to a station.
]=]
function RideLifecycleHelper.onExitPrompt(
	TargetPlayer: Player,
	PlaceStanding: boolean?,
	DestinationBerth: number?,
	OnTryReservedBoard: (Model) -> ()
): boolean
	const CurrentPhase = RideStoreHelper.RunsAtom()[TargetPlayer]
	if CurrentPhase ~= "readied" and CurrentPhase ~= "sliding" and CurrentPhase ~= "gliding" and CurrentPhase ~= "landed" then
		return false
	end

	const PlayerData = BossProgress.dataOf(TargetPlayer)
	const HasPendingApex = PlayerData ~= nil and PlayerData.EggPets.pendingApex ~= nil
	const TargetBerth = if HasPendingApex
		then Stations.returnOf(TargetPlayer, true)
		else DestinationBerth or Stations.returnOf(TargetPlayer, false)
	const WorldRecord = if TargetBerth then Berths.worldOf(TargetBerth) else nil
	const Character = TargetPlayer.Character
	const RootPart = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
	if not WorldRecord or not Character or not RootPart or not RootPart:IsA("BasePart") or not RootPart:IsDescendantOf(Workspace) then
		return false
	end

	RideLifecycleHelper.setIdle(TargetPlayer, PlaceStanding, if PlaceStanding then "station return" else "exit prompt", OnTryReservedBoard)
	RootPart:SetNetworkOwner(nil)
	RootPart.AssemblyLinearVelocity, RootPart.AssemblyAngularVelocity = Vector3.zero, Vector3.zero

	local DestinationFrame = WorldRecord.spawn.CFrame * CFrame.new(0, 5, 0)
	const Humanoid = Character:FindFirstChildOfClass("Humanoid")
	if PlaceStanding and Humanoid then
		const GroundHit = Workspace:Raycast(
			WorldRecord.spawn.Position + Vector3.yAxis * 10,
			-Vector3.yAxis * 30,
			RideGeometryHelper.groundParams({ Character })
		)
		if GroundHit then
			const StandY = GroundHit.Position.Y + LandingGround.standHeight(Character, RootPart, Humanoid)
			DestinationFrame = CFrame.new(WorldRecord.spawn.Position.X, StandY, WorldRecord.spawn.Position.Z) * WorldRecord.spawn.CFrame.Rotation
		end
	end

	Character:PivotTo(DestinationFrame)
	task.delay(0.5, function()
		if RootPart.Parent and TargetPlayer.Character == Character and RideStoreHelper.RunsAtom()[TargetPlayer] == nil then
			RootPart:SetNetworkOwnershipAuto()
		end
	end)

	if not PlaceStanding then
		BossProgress.onboardingEvent(TargetPlayer, "Returned")
	end
	if HasPendingApex then
		task.defer(EggPets.restoreApex, TargetPlayer)
	end
	return true
end

--[=[
	Validates `ExpectedRunId` and returns the rider to their station spawn.
	@param TargetPlayer Player -- Returning player.
	@param ExpectedRunId number -- Run ID that requested the return.
	@param DestinationBerth number? -- Optional destination berth override.
	@param OnTryReservedBoard (Model) -> () -- Queued boarding resume callback.
	@return boolean -- True when the return matched the active run and succeeded.
]=]
function RideLifecycleHelper.returnToStation(
	TargetPlayer: Player,
	ExpectedRunId: number,
	DestinationBerth: number?,
	OnTryReservedBoard: (Model) -> ()
): boolean
	if RideStoreHelper.RunIds[TargetPlayer] ~= ExpectedRunId then
		return false
	end
	return RideLifecycleHelper.onExitPrompt(TargetPlayer, true, DestinationBerth, OnTryReservedBoard)
end

--[=[
	Unanchors a readied sled, installs `holdHeading` constraints, applies the launch push, and enters `sliding`.
	@param RideScript Instance -- Authoritative `Ride` ModuleScript.
	@param TargetPlayer Player -- Readied rider launching down the ramp.
	@param RampModel Model -- Active mega-ramp model.
	@param SledPart BasePart -- Readied physics sled part.
	@param OnTryReservedBoard (Model) -> () -- Queued boarding resume callback.
]=]
function RideLifecycleHelper.launch(
	RideScript: Instance,
	TargetPlayer: Player,
	RampModel: Model,
	SledPart: BasePart,
	OnTryReservedBoard: (Model) -> ()
)
	const RunId = RideStoreHelper.allocateRunId(TargetPlayer)
	TargetPlayer:SetAttribute("RunTraceRunId", RunId)
	SledPart:SetAttribute("RunTraceRunId", RunId)
	RideStoreHelper.FlightSeeds[TargetPlayer] = nil

	const GeneratedFolder = RampModel:FindFirstChild("Generated")
	const RampGeometry = if GeneratedFolder then GeneratedFolder:FindFirstChild("MegaRamp") else nil
	const BasePart = if RampGeometry then RampGeometry:FindFirstChild("base", true) else nil
	const LipPart = RideGeometryHelper.findTakeoffLip(RampModel)
	SledPart:SetAttribute("SlideCameraBase", if BasePart and BasePart:IsA("BasePart") then BasePart.Position else nil)
	SledPart:SetAttribute("SlideCameraLip", if LipPart then LipPart.Position else nil)

	const Height = RideGeometryHelper.rampHeight(RampModel)
	const SledId = SledPart:GetAttribute("SledId")
	const CatalogItem = if type(SledId) == "string" then SledCatalog.Entries[SledId] else nil
	const SledSpeed = (CatalogItem or SledCatalog.Entries[SledCatalog.DefaultId]).Speed
	const SpeedScale = SledCatalog.speedScale(SledSpeed)
	SledPart:SetAttribute("SledSpeed", SledSpeed)
	SledPart:SetAttribute("SledSpeedScale", SpeedScale)

	const PushSpeed = RideGeometryHelper.launchSpeedFor(RampModel, SledPart, Height) * math.min(SpeedScale, 1)
	const Heading = RideGeometryHelper.sledForward(SledPart.CFrame)
	const ZoomStart = if BasePart and BasePart:IsA("BasePart")
		then BasePart.Position:Dot(Heading) - RideGeometryHelper.halfExtentAlong(BasePart.Size, BasePart.CFrame, Heading)
		else nil
	SledPart:SetAttribute("SlideCameraZoomStart", ZoomStart)

	local PushDir = Heading
	const SurfaceHit = Workspace:Raycast(
		SledPart.Position + Vector3.new(0, 2, 0),
		Vector3.new(0, -20, 0),
		RideGeometryHelper.groundParams({ SledPart })
	)
	if SurfaceHit then
		const Tangent = Heading - SurfaceHit.Normal * Heading:Dot(SurfaceHit.Normal)
		if Tangent.Magnitude > 1e-3 then
			PushDir = Tangent.Unit
		end
	end

	const PreviousCleanup = RideStoreHelper.Cleanups[TargetPlayer]
	const StopHeading = RideHeadingHelper.holdHeading(
		RideScript,
		TargetPlayer,
		RampModel,
		SledPart,
		Height,
		SpeedScale,
		function(ReturningPlayer: Player, ExpectedId: number, DestBerth: number?): boolean
			return RideLifecycleHelper.returnToStation(ReturningPlayer, ExpectedId, DestBerth, OnTryReservedBoard)
		end,
		OnTryReservedBoard
	)
	RideStoreHelper.Cleanups[TargetPlayer] = function()
		StopHeading()
		if PreviousCleanup then
			PreviousCleanup()
		end
	end

	SledPart.Anchored = false
	RideGeometryHelper.push(SledPart, PushDir, PushSpeed)
	RideStoreHelper.setPhase(TargetPlayer, "sliding")
	RideAttachmentHelper.destroyPrompt(SledPart)
	if RunTrace.enabled() then
		RunTrace.write(TargetPlayer, "ride.phase.sliding")
	end
end

--[=[
	Handles `SlidePrompt` triggers on a readied sled, launching the current occupant.
	@param RideScript Instance -- Authoritative `Ride` ModuleScript.
	@param TargetPlayer Player -- Player triggering the prompt.
	@param RampModel Model -- Active mega-ramp model.
	@param SledPart BasePart -- Parked physics sled part.
	@param OnTryReservedBoard (Model) -> () -- Queued boarding resume callback.
]=]
function RideLifecycleHelper.onPrompt(
	RideScript: Instance,
	TargetPlayer: Player,
	RampModel: Model,
	SledPart: BasePart,
	OnTryReservedBoard: (Model) -> ()
)
	if SledPart.Parent == nil or RideStoreHelper.OccupancyAtom()[SledPart] ~= TargetPlayer then
		return
	end
	if RideStoreHelper.RunsAtom()[TargetPlayer] == "readied" then
		RideLifecycleHelper.launch(RideScript, TargetPlayer, RampModel, SledPart, OnTryReservedBoard)
	end
end

return table.freeze(RideLifecycleHelper)
