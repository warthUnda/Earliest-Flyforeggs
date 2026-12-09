--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const ObjectsFolder = script.Parent.Parent.Parent :: Folder
const StationControllerFolder = ObjectsFolder:WaitForChild("Station"):WaitForChild("Controller") :: Folder

-- Libraries --
const Berths = require(StationControllerFolder:WaitForChild("Berths"))
const StationButtons = require(StationControllerFolder:WaitForChild("StationButtons"))
const Sleds = require(StationControllerFolder:WaitForChild("Sleds"))
const RideState = require(script.Parent:WaitForChild("RideState"))
const RideStoreHelper = require(script.Parent:WaitForChild("RideStoreHelper"))
const RideGeometryHelper = require(script.Parent:WaitForChild("RideGeometryHelper"))
const RideCalibrationHelper = require(script.Parent:WaitForChild("RideCalibrationHelper"))
const RideLifecycleHelper = require(script.Parent:WaitForChild("RideLifecycleHelper"))
const RideBoardingHelper = require(script.Parent:WaitForChild("RideBoardingHelper"))

-- Configs --
export type Phase = RideState.Phase
export type Flight = RideState.Flight

-- Tables --
const Ride = {
	phaseOf = RideStoreHelper.phaseOf,
	runIdOf = RideStoreHelper.runIdOf,
	flightOf = RideStoreHelper.flightOf,
	setLipRung = RideStoreHelper.setLipRung,
	lipRungOf = RideStoreHelper.lipRungOf,
	boostFor = RideCalibrationHelper.boostFor,
}

-- Functions --
-- ============================================================================
-- 1. PUBLIC RIDE FACADE, BUTTON BINDINGS & PLAYER LIFECYCLE
-- ============================================================================

const function ResumeReservedForRamp(RampModel: Model)
	RideBoardingHelper.tryReservedBoard(script, RampModel)
end

--[=[
	Returns the player currently occupying the spawned sled on a ramp, or nil when unoccupied.
	@param RampInstance Instance -- Mega-ramp instance to query.
	@return Player? -- Current sled occupant or nil.
]=]
function Ride.occupantOf(RampInstance: Instance): Player?
	const ActiveSled = Sleds.of(RampInstance)
	if not ActiveSled then
		return nil
	end
	return RideStoreHelper.OccupancyAtom()[ActiveSled]
end

--[=[
	Returns the rider to their home or visited station spawn when `ExpectedRunId` matches their active run.
	@param TargetPlayer Player -- Returning player.
	@param ExpectedRunId number -- Run ID requesting the return.
	@param DestinationBerth number? -- Optional explicit destination berth.
	@return boolean -- True when the player was returned to station.
]=]
function Ride.returnToStation(
	TargetPlayer: Player,
	ExpectedRunId: number,
	DestinationBerth: number?
): boolean
	return RideLifecycleHelper.returnToStation(
		TargetPlayer,
		ExpectedRunId,
		DestinationBerth,
		ResumeReservedForRamp
	)
end

--[=[
	Cancels any active ride, slide, or glide session for a player (e.g., when station access is revoked).
	@param TargetPlayer Player -- Player whose run should be cancelled.
]=]
function Ride.cancel(TargetPlayer: Player)
	RideLifecycleHelper.setIdle(TargetPlayer, nil, "station access revoked", ResumeReservedForRamp)
end

--[=[
	Computes the calibrated target peak rise above the lip tip for a given ramp model.
	@param RampModel Model -- Mega-ramp model to evaluate.
	@return number -- Target peak rise above lip in studs.
]=]
function Ride.takeoffTargetFor(RampModel: Model): number
	return RideCalibrationHelper.takeoffTargetForHeight(RideGeometryHelper.rampHeight(RampModel))
end

const function WatchGoButton(ButtonModel: Instance)
	const ButtonPart = ButtonModel:FindFirstChild(RideBoardingHelper.BUTTON_PART_NAME)
	if not ButtonPart or not ButtonPart:IsA("BasePart") then
		return
	end
	StationButtons.bind(
		ButtonPart,
		RideBoardingHelper.CLICK_RANGE,
		"Board sled",
		"Launch",
		function(TargetPlayer: Player): boolean
			return RideBoardingHelper.pressGo(script, TargetPlayer, ButtonModel, false)
		end
	)
end

const function WatchPlayer(TargetPlayer: Player)
	TargetPlayer.CharacterRemoving:Connect(function()
		RideLifecycleHelper.setIdle(TargetPlayer, nil, "character removing", ResumeReservedForRamp)
	end)
end

--[=[
	Binds all `GoButton` models, morphing reservation listeners, and player cleanup handlers across all stations.
]=]
function Ride.start()
	for BerthNumber = 1, Berths.stationCount do
		const WorldRecord = Berths.worldOf(BerthNumber)
		if WorldRecord then
			const function OnMorphChanged()
				const LatestWorld = Berths.worldOf(BerthNumber)
				if LatestWorld and LatestWorld.ramp:IsA("Model") then
					task.defer(ResumeReservedForRamp, LatestWorld.ramp)
				end
			end
			WorldRecord.plate:GetAttributeChangedSignal("Morphing"):Connect(OnMorphChanged)
			WorldRecord.plate:GetAttributeChangedSignal("LipMorphing"):Connect(OnMorphChanged)
		end
	end

	local ButtonCount = 0
	for _, Descendant: Instance in ipairs(Workspace:GetDescendants()) do
		if Descendant:IsA("Model") and Descendant.Name == RideBoardingHelper.BUTTON_MODEL_NAME then
			WatchGoButton(Descendant)
			ButtonCount += 1
		end
	end
	if ButtonCount == 0 then
		warn(
			`[Ride] no go buttons in the world; expecting Model "{RideBoardingHelper.BUTTON_MODEL_NAME}" with Part "{RideBoardingHelper.BUTTON_PART_NAME}" under a plate`
		)
	else
		print(`[Ride] watching {ButtonCount} go buttons`)
	end

	Players.PlayerAdded:Connect(WatchPlayer)
	Players.PlayerRemoving:Connect(function(LeavingPlayer: Player)
		RideStoreHelper.BoardingAt[LeavingPlayer] = nil
		RideLifecycleHelper.setIdle(LeavingPlayer, nil, "player departed", ResumeReservedForRamp)
	end)
	for _, PresentPlayer: Player in ipairs(Players:GetPlayers()) do
		WatchPlayer(PresentPlayer)
	end
end

RideBoardingHelper.installStudioHooks(script)
RideState.bind({
	phaseOf = Ride.phaseOf,
	flightOf = Ride.flightOf,
	cancel = Ride.cancel,
})

return table.freeze(Ride)
