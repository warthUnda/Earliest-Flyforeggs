--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const UtilitiesFolder = SharedFolder:WaitForChild("Utilities") :: Folder
const PackagesFolder = ReplicatedStorage:WaitForChild("Packages") :: Folder
const CoreFolder = script.Parent.Parent:WaitForChild("Core") :: Folder
const ObjectsFolder = script.Parent.Parent.Parent :: Folder
const FlightControllerFolder = ObjectsFolder:WaitForChild("Flight"):WaitForChild("Controller") :: Folder
const ProgressionControllerFolder = ObjectsFolder:WaitForChild("Progression"):WaitForChild("Controller") :: Folder

-- Libraries --
const Charm = require(PackagesFolder:WaitForChild("Charm"))
const UpgradeEconomy = require(UtilitiesFolder.Economy.Core.UpgradeEconomy)
const CloneGeometry = require(CoreFolder:WaitForChild("CloneGeometry"))
const Berths = require(script.Parent:WaitForChild("Berths"))
const StationButtons = require(script.Parent:WaitForChild("StationButtons"))
const DashPanels = require(script.Parent:WaitForChild("DashPanels"))
const LipStages = require(script.Parent:WaitForChild("LipStages"))
const Sleds = require(script.Parent:WaitForChild("Sleds"))
const RampStagesLadderHelper = require(script.Parent:WaitForChild("RampStagesLadderHelper"))
const RampStagesMorphHelper = require(script.Parent:WaitForChild("RampStagesMorphHelper"))
const Ride = require(FlightControllerFolder:WaitForChild("Ride"))
const BossProgress = require(ProgressionControllerFolder:WaitForChild("BossProgress"))

-- Configs --
const CLICK_RANGE = 90

-- Tables --
const MorphingByRamp = {} :: { [Instance]: boolean }
const PendingResetByRamp = {} :: { [Instance]: Player }
const StageOfAtom = Charm.atom({} :: { [Instance]: string? })
const RampStages = {}

-- Functions --
-- ============================================================================
-- 1. RAMP HEIGHT MORPHING, UPGRADES & RESET ORCHESTRATION
-- ============================================================================

const function SetStageName(RampInstance: Instance, StageName: string?)
	StageOfAtom(function(CurrentStages: { [Instance]: string? })
		if CurrentStages[RampInstance] == StageName then
			return CurrentStages
		end
		const NextStages = table.clone(CurrentStages)
		NextStages[RampInstance] = StageName
		return NextStages
	end)
end

--[=[
	Refreshes the `UpgradeCost` and `Maxed` attributes on a player's station `RampButton`.
	@param TargetPlayer Player -- Station owner whose height button should update.
]=]
function RampStages.refreshFor(TargetPlayer: Player)
	const BerthNumber = Berths.berthOf(TargetPlayer)
	const WorldRecord = if BerthNumber then Berths.worldOf(BerthNumber) else nil
	const ButtonModel = if WorldRecord then WorldRecord.plate:FindFirstChild("RampButton") else nil
	if not WorldRecord or not ButtonModel then
		return
	end
	const Stages = RampStagesLadderHelper.ladder()
	const CurrentRung = RampStagesLadderHelper.rungOf(Stages, StageOfAtom()[WorldRecord.ramp])
	const NextLevel = math.max(0, CurrentRung - RampStagesLadderHelper.defaultRung(Stages)) + 1
	const NextCost = if Stages[CurrentRung + 1]
		then UpgradeEconomy.cost("height", NextLevel, TargetPlayer:GetAttribute("OnboardingStage"))
		else nil
	ButtonModel:SetAttribute("UpgradeCost", NextCost)
	ButtonModel:SetAttribute("Maxed", NextCost == nil)
end

const function MorphRampToStage(InitiatingPlayer: Player?, LiveRamp: Model, TargetStage: Model, PlatePart: BasePart?): boolean
	if MorphingByRamp[LiveRamp] then
		return false
	end

	const IncomingClone = CloneGeometry(TargetStage) :: Model
	RampStagesLadderHelper.stripGenerator(IncomingClone)
	RampStagesLadderHelper.alignToBaseOf(IncomingClone, LiveRamp)
	MorphingByRamp[LiveRamp] = true
	if PlatePart then
		PlatePart:SetAttribute("Morphing", true)
	end

	const OldParts = RampStagesMorphHelper.captureOldParts(LiveRamp)
	RampStagesLadderHelper.stripGenerator(LiveRamp)
	const RetainedGenerated = RampStagesLadderHelper.retainSurface(IncomingClone, LiveRamp)

	LipStages.beginStage(LiveRamp, if RetainedGenerated then LiveRamp else IncomingClone)
	DashPanels.beginStage(LiveRamp, IncomingClone)

	const Moves, DeferredColliders = RampStagesMorphHelper.collectMoves(LiveRamp, IncomingClone, RetainedGenerated, OldParts)
	RampStagesMorphHelper.swapRampChildren(LiveRamp, IncomingClone)

	const function FinishMorph()
		if LiveRamp.Parent then
			RampStagesMorphHelper.restoreCollidersChunked(DeferredColliders)
			if LiveRamp.Parent then
				LipStages.onHeightFinished(LiveRamp)
				DashPanels.onHeightFinished(LiveRamp)
				Sleds.prepare(LiveRamp)
				const OwnerBerth = if InitiatingPlayer then Berths.berthOf(InitiatingPlayer) else nil
				const OwnerWorld = if OwnerBerth then Berths.worldOf(OwnerBerth) else nil
				if InitiatingPlayer and InitiatingPlayer.Parent == Players and OwnerWorld and OwnerWorld.ramp == LiveRamp then
					Sleds.spawn(LiveRamp)
				end
			end
		end

		MorphingByRamp[LiveRamp] = nil
		if PlatePart then
			PlatePart:SetAttribute("Morphing", nil)
		end

		const WaitingPlayer = PendingResetByRamp[LiveRamp]
		PendingResetByRamp[LiveRamp] = nil
		if WaitingPlayer then
			const WaitingBerth = Berths.berthOf(WaitingPlayer)
			const WaitingWorld = if WaitingBerth then Berths.worldOf(WaitingBerth) else nil
			if WaitingWorld and WaitingWorld.ramp == LiveRamp then
				RampStages.resetToDefault(WaitingPlayer)
			end
		end
	end

	RampStagesMorphHelper.runWaveSprings(LiveRamp, TargetStage.Name, Moves, FinishMorph)
	return true
end

const function GoToStage(TargetPlayer: Player, LiveRamp: Model, TargetStage: Model, PlatePart: BasePart?): boolean
	if StageOfAtom()[LiveRamp] == TargetStage.Name or not MorphRampToStage(TargetPlayer, LiveRamp, TargetStage, PlatePart) then
		return false
	end
	SetStageName(LiveRamp, TargetStage.Name)
	return true
end

const function ApplyUpgradeFor(TargetPlayer: Player, ButtonInstance: Instance): boolean
	const WorldRecord = Berths.buttonWorldFor(TargetPlayer, ButtonInstance, "RampButton", CLICK_RANGE)
	if not WorldRecord or not WorldRecord.ramp:IsA("Model") then
		return false
	end
	const LiveRamp = WorldRecord.ramp
	if Ride.occupantOf(LiveRamp) then
		warn(`[RampStages] berth {Berths.berthOf(TargetPlayer)} is riding, upgrade ignored`)
		return false
	end

	const Stages = RampStagesLadderHelper.ladder()
	if #Stages == 0 then
		warn(`[RampStages] nothing in {RampStagesLadderHelper.STAGE_FOLDER} to grow a ramp into`)
		return false
	end
	const NextStage = Stages[RampStagesLadderHelper.rungOf(Stages, StageOfAtom()[LiveRamp]) + 1]
	return if NextStage then GoToStage(TargetPlayer, LiveRamp, NextStage, WorldRecord.plate) else false
end

--[=[
	Purchases and morphs the player's ramp one rung up the height stage ladder.
	@param TargetPlayer Player -- Player pressing their ramp height button.
	@param ButtonInstance Instance -- Station `RampButton` model.
	@return boolean -- True when the purchase and morph started.
]=]
function RampStages.upgradeFor(TargetPlayer: Player, ButtonInstance: Instance): boolean
	const BerthNumber = Berths.berthOf(TargetPlayer)
	const WorldRecord = if BerthNumber then Berths.worldOf(BerthNumber) else nil
	if not WorldRecord then
		return false
	end
	const Stages = RampStagesLadderHelper.ladder()
	const CurrentRung = RampStagesLadderHelper.rungOf(Stages, StageOfAtom()[WorldRecord.ramp])
	const NextLevel = math.max(0, CurrentRung - RampStagesLadderHelper.defaultRung(Stages)) + 1
	const WasUpgraded = BossProgress.purchaseUpgrade(TargetPlayer, "height", NextLevel, function(): boolean
		return ApplyUpgradeFor(TargetPlayer, ButtonInstance)
	end)
	RampStages.refreshFor(TargetPlayer)
	return WasUpgraded
end

--[=[
	Resets a newly assigned player's station ramp back to `MegaRampDefault`.
	@param TargetPlayer Player -- Player whose berth ramp is being reset.
]=]
function RampStages.resetToDefault(TargetPlayer: Player)
	const BerthNumber = Berths.berthOf(TargetPlayer)
	const WorldRecord = if BerthNumber then Berths.worldOf(BerthNumber) else nil
	if not WorldRecord or not WorldRecord.ramp:IsA("Model") then
		return
	end
	const LiveRamp = WorldRecord.ramp
	if MorphingByRamp[LiveRamp] then
		PendingResetByRamp[LiveRamp] = TargetPlayer
		return
	end

	const Stages = RampStagesLadderHelper.ladder()
	local DefaultStage: Model? = nil
	for _, StageModel: Model in ipairs(Stages) do
		if StageModel.Name == RampStagesLadderHelper.DEFAULT_STAGE_NAME then
			DefaultStage = StageModel
			break
		end
	end
	if not DefaultStage then
		SetStageName(LiveRamp, nil)
		return
	end
	if StageOfAtom()[LiveRamp] == DefaultStage.Name then
		Sleds.spawn(LiveRamp)
		return
	end
	if MorphRampToStage(TargetPlayer, LiveRamp, DefaultStage, WorldRecord.plate) then
		SetStageName(LiveRamp, DefaultStage.Name)
	end
end

--[=[
	Restores a player's saved ramp height stage progression onto their assigned station ramp.
	@param TargetPlayer Player -- Player whose persisted ramp height is being restored.
	@return boolean -- True when the ramp is at or morphing into the saved stage.
]=]
function RampStages.restoreFor(TargetPlayer: Player): boolean
	const PlayerData = BossProgress.dataOf(TargetPlayer)
	const BerthNumber = if PlayerData then Berths.berthOf(TargetPlayer) else nil
	const WorldRecord = if BerthNumber then Berths.worldOf(BerthNumber) else nil
	if not PlayerData or not WorldRecord or not WorldRecord.ramp:IsA("Model") or MorphingByRamp[WorldRecord.ramp] then
		return false
	end

	const Stages = RampStagesLadderHelper.ladder()
	const BaseRung = RampStagesLadderHelper.defaultRung(Stages)
	if BaseRung == 0 and PlayerData.UpgradeProgress.height == 0 then
		RampStages.refreshFor(TargetPlayer)
		return true
	end
	const TargetStage = Stages[BaseRung + PlayerData.UpgradeProgress.height]
	if not TargetStage then
		return false
	end
	const Restored = StageOfAtom()[WorldRecord.ramp] == TargetStage.Name
		or GoToStage(TargetPlayer, WorldRecord.ramp, TargetStage, WorldRecord.plate)
	RampStages.refreshFor(TargetPlayer)
	return Restored
end

const function WatchButtonModel(ButtonModel: Instance)
	ButtonModel:SetAttribute("UpgradeCost", UpgradeEconomy.cost("height", 1))
	ButtonModel:SetAttribute("Maxed", false)
	const ButtonPart = ButtonModel:FindFirstChild("Button")
	if ButtonPart and ButtonPart:IsA("BasePart") then
		StationButtons.bind(ButtonPart, CLICK_RANGE, "Upgrade height", "Ramp", function(TargetPlayer: Player): boolean
			return RampStages.upgradeFor(TargetPlayer, ButtonModel)
		end)
	end
end

--[=[
	Builds missing default ramps at boot, binds all `RampButton` models, and wires berth reset listeners.
]=]
function RampStages.start()
	const Stages = RampStagesLadderHelper.ladder()
	const DefaultStage = Stages[RampStagesLadderHelper.defaultRung(Stages)]
	if DefaultStage then
		for BerthNumber = 1, Berths.stationCount do
			const WorldRecord = Berths.worldOf(BerthNumber)
			if not WorldRecord or not WorldRecord.ramp:IsA("Model") then
				continue
			end
			const GeneratedFolder = WorldRecord.ramp:FindFirstChild("Generated")
			const RampShape = if GeneratedFolder then GeneratedFolder:FindFirstChild("MegaRamp") else nil
			if RampShape and RampShape:FindFirstChild("base") and RampShape:FindFirstChild("slope") and RampShape:FindFirstChild("lip") then
				continue
			end
			if MorphRampToStage(nil, WorldRecord.ramp, DefaultStage, WorldRecord.plate) then
				SetStageName(WorldRecord.ramp, DefaultStage.Name)
			end
		end
	end

	for _, Descendant: Instance in ipairs(Workspace:GetDescendants()) do
		if Descendant:IsA("Model") and Descendant.Name == "RampButton" then
			WatchButtonModel(Descendant)
		end
	end

	Players.PlayerAdded:Connect(function(JoiningPlayer: Player)
		task.defer(RampStages.resetToDefault, JoiningPlayer)
	end)
	for _, PresentPlayer: Player in ipairs(Players:GetPlayers()) do
		task.defer(RampStages.resetToDefault, PresentPlayer)
	end
	print(`[RampStages] {#Stages} stages, bottom is {if Stages[1] then Stages[1].Name else "none"}`)
end

return table.freeze(RampStages)
