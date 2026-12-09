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
const CoreFolder = script.Parent.Parent:WaitForChild("Core") :: Folder
const ObjectsFolder = script.Parent.Parent.Parent :: Folder
const FlightControllerFolder = ObjectsFolder:WaitForChild("Flight"):WaitForChild("Controller") :: Folder
const ProgressionControllerFolder = ObjectsFolder:WaitForChild("Progression"):WaitForChild("Controller") :: Folder

-- Libraries --
const UpgradeEconomy = require(UtilitiesFolder.Economy.Core.UpgradeEconomy)
const LipMath = require(CoreFolder:WaitForChild("LipMath"))
const Berths = require(script.Parent:WaitForChild("Berths"))
const StationButtons = require(script.Parent:WaitForChild("StationButtons"))
const RampExitRings = require(script.Parent:WaitForChild("RampExitRings"))
const LipStagesColliderHelper = require(script.Parent:WaitForChild("LipStagesColliderHelper"))
const LipStagesAnimationHelper = require(script.Parent:WaitForChild("LipStagesAnimationHelper"))
const Ride = require(FlightControllerFolder:WaitForChild("Ride"))
const BossProgress = require(ProgressionControllerFolder:WaitForChild("BossProgress"))

-- Configs --
const BUTTON_MODEL_NAME = "LipButton"
const BUTTON_PART_NAME = "Button"
const CLICK_RANGE = 90

-- Tables --
const StateStore: LipStagesAnimationHelper.Store = {
	bases = {},
	animations = {},
	heightRungs = {},
	heightLipStates = {},
	heightLipRetargeters = {},
	pendingHeightLip = {},
}
const LipStages = {}

-- Functions --
-- ============================================================================
-- 1. LIP STAGE LIFECYCLE, MORPH HOOKS & PLAYER UPGRADES
-- ============================================================================

const function RefreshRampLip(RampInstance: Instance)
	const ActiveLip = LipStagesColliderHelper.findLip(RampInstance)
	if not ActiveLip then
		return
	end
	if not StateStore.bases[RampInstance] then
		StateStore.bases[RampInstance] = LipStagesColliderHelper.snapshotShape(ActiveLip)
	end
	LipStagesColliderHelper.applyAbsolute(ActiveLip, StateStore.bases[RampInstance], Ride.lipRungOf(RampInstance))
	RampExitRings.invalidate(RampInstance)
end

--[=[
	Anchors the lip length track to an incoming stage clone prior to height morphing.
	@param RampInstance Instance -- Target mega-ramp instance.
	@param IncomingSource Instance -- Incoming stage clone (or live ramp when surfaces were substituted).
]=]
function LipStages.beginStage(RampInstance: Instance, IncomingSource: Instance)
	LipStagesAnimationHelper.stopAnimation(StateStore, RampInstance)
	const CurrentRung = Ride.lipRungOf(RampInstance)
	StateStore.heightRungs[RampInstance] = CurrentRung
	StateStore.heightLipStates[RampInstance] = nil

	const LipPart = LipStagesColliderHelper.findLip(IncomingSource)
	if not LipPart then
		return
	end
	const BaseShape = LipStagesColliderHelper.snapshotShape(LipPart)
	StateStore.bases[RampInstance] = BaseShape
	LipStagesColliderHelper.applyAbsolute(LipPart, BaseShape, CurrentRung)
	StateStore.heightLipStates[RampInstance] = { part = LipPart, baseSize = LipPart.Size, offset = 0, morphing = true }
end

--[=[
	Returns the rung-adjusted target size for a part participating in a height morph.
	@param RampInstance Instance -- Morphing mega-ramp instance.
	@param TargetPart BasePart -- Part being morphed.
	@param AuthoredSize Vector3 -- Stage-authored target size.
	@return Vector3 -- Adjusted target size carrying recorded lip length.
]=]
function LipStages.adjustedSizeFor(RampInstance: Instance, TargetPart: BasePart, AuthoredSize: Vector3): Vector3
	const BaseShape = StateStore.bases[RampInstance]
	if TargetPart.Name ~= LipStagesColliderHelper.LIP_PART_NAME or not BaseShape then
		return AuthoredSize
	end
	const GoalPoint = LipMath.goalSize(BaseShape.size, BaseShape.position, Ride.lipRungOf(RampInstance))
	return Vector3.new(GoalPoint.x, GoalPoint.y, GoalPoint.z)
end

--[=[
	Updates the height-morph baseline size of a lip part while preserving concurrent length spring offsets.
	@param RampInstance Instance -- Morphing mega-ramp instance.
	@param LipPart BasePart -- Active lip BasePart.
	@param BaseSize Vector3 -- Current height-morph interpolated base size.
]=]
function LipStages.setHeightBaseSize(RampInstance: Instance, LipPart: BasePart, BaseSize: Vector3)
	const HeightState = StateStore.heightLipStates[RampInstance]
	if HeightState and HeightState.part == LipPart then
		HeightState.baseSize = BaseSize
		LipStagesAnimationHelper.writeHeightLip(StateStore, RampInstance, HeightState)
	else
		LipPart.Size = BaseSize
		RampExitRings.invalidate(RampInstance)
	end
end

--[=[
	Finalizes lip geometry and collider scaling when a height morph settles.
	@param RampInstance Instance -- Mega-ramp finishing its height morph.
]=]
function LipStages.onHeightFinished(RampInstance: Instance)
	const ActiveLip = LipStagesColliderHelper.findLip(RampInstance)
	const HeightRung = StateStore.heightRungs[RampInstance]
	const PendingPlate = StateStore.pendingHeightLip[RampInstance]
	StateStore.heightRungs[RampInstance], StateStore.pendingHeightLip[RampInstance] = nil, nil

	if not ActiveLip then
		StateStore.bases[RampInstance], StateStore.heightLipStates[RampInstance] = nil, nil
		return
	end

	const BaseShape = StateStore.bases[RampInstance]
	const HeightState = StateStore.heightLipStates[RampInstance]
	if PendingPlate and HeightRung ~= nil and BaseShape and HeightState and HeightState.part == ActiveLip then
		const NewSize: LipMath.Point, NewPos: LipMath.Point = LipMath.target(BaseShape.size, BaseShape.position, HeightRung)
		HeightState.baseSize = Vector3.new(NewSize.x, NewSize.y, NewSize.z)
		if StateStore.heightLipRetargeters[RampInstance] and not HeightState.restoreCollision then
			HeightState.restoreCollision = LipStagesColliderHelper.suspendColliders(ActiveLip)
		end
		HeightState.morphing = false
		ActiveLip.CFrame = CFrame.new(Vector3.new(NewPos.x, NewPos.y, NewPos.z)) * BaseShape.rotation
		LipStagesAnimationHelper.writeHeightLip(StateStore, RampInstance, HeightState)
		if not StateStore.heightLipRetargeters[RampInstance] then
			StateStore.heightLipStates[RampInstance] = nil
			RefreshRampLip(RampInstance)
		end
		return
	end

	StateStore.heightLipStates[RampInstance] = nil
	RefreshRampLip(RampInstance)
end

--[=[
	Immediately sets and applies an exact lip rung without spring animation (used for deterministic test matrices).
	@param RampInstance Instance -- Target mega-ramp instance.
	@param Rung number -- Zero-based lip rung (`0..11`).
]=]
function LipStages.testSetRung(RampInstance: Instance, Rung: number)
	LipStagesAnimationHelper.stopAnimation(StateStore, RampInstance)
	StateStore.heightLipStates[RampInstance] = nil
	Ride.setLipRung(RampInstance, math.clamp(math.floor(Rung), 0, LipMath.MAX_RUNG))
	RefreshRampLip(RampInstance)
end

const function ResetForPlayer(TargetPlayer: Player)
	const BerthNumber = Berths.berthOf(TargetPlayer)
	const WorldRecord = if BerthNumber then Berths.worldOf(BerthNumber) else nil
	if not WorldRecord or not WorldRecord.ramp:IsA("Model") then
		return
	end

	const LiveRamp = WorldRecord.ramp
	Ride.setLipRung(LiveRamp, 0)
	StateStore.pendingHeightLip[LiveRamp] = nil
	LipStagesAnimationHelper.stopAnimation(StateStore, LiveRamp)

	const HeightState = StateStore.heightLipStates[LiveRamp]
	if HeightState and HeightState.morphing then
		HeightState.offset = 0
		LipStagesAnimationHelper.writeHeightLip(StateStore, LiveRamp, HeightState)
	end

	const ActiveLip = LipStagesColliderHelper.findLip(LiveRamp)
	if ActiveLip and not WorldRecord.plate:GetAttribute("Morphing") then
		StateStore.heightLipStates[LiveRamp] = nil
		LipStagesAnimationHelper.animateLipTo(StateStore, LiveRamp, ActiveLip, WorldRecord.plate, 0, RefreshRampLip)
	end
end

const function ApplyUpgradeFor(TargetPlayer: Player, ButtonInstance: Instance): boolean
	const WorldRecord = Berths.buttonWorldFor(TargetPlayer, ButtonInstance, BUTTON_MODEL_NAME, CLICK_RANGE)
	if not WorldRecord or not WorldRecord.ramp:IsA("Model") then
		return false
	end
	const BerthNumber = Berths.berthOf(TargetPlayer)
	const LiveRamp = WorldRecord.ramp
	const IsHeightMorphing = WorldRecord.plate:GetAttribute("Morphing") == true
	if WorldRecord.plate:GetAttribute("LipMorphing") and not IsHeightMorphing then
		return false
	end

	const ActiveLip = LipStagesColliderHelper.findLip(LiveRamp)
	if not ActiveLip then
		warn(`[LipStages] berth {BerthNumber} has no lip part, press ignored`)
		return false
	end
	if Ride.occupantOf(LiveRamp) then
		warn(`[LipStages] berth {BerthNumber} is riding, press ignored`)
		return false
	end

	const CurrentRung = Ride.lipRungOf(LiveRamp)
	if not LipMath.canAdvance(CurrentRung) then
		return false
	end
	if not StateStore.bases[LiveRamp] then
		StateStore.bases[LiveRamp] = LipStagesColliderHelper.snapshotShape(ActiveLip)
	end

	const NextRung = CurrentRung + 1
	Ride.setLipRung(LiveRamp, NextRung)
	if IsHeightMorphing then
		StateStore.pendingHeightLip[LiveRamp] = WorldRecord.plate
		LipStagesAnimationHelper.animateHeightLipTo(StateStore, LiveRamp, ActiveLip, WorldRecord.plate, NextRung, RefreshRampLip)
	else
		LipStagesAnimationHelper.animateLipTo(StateStore, LiveRamp, ActiveLip, WorldRecord.plate, NextRung, RefreshRampLip)
	end
	return true
end

--[=[
	Refreshes the `UpgradeCost` and `Maxed` attributes on a player's station `LipButton`.
	@param TargetPlayer Player -- Station owner whose length button should update.
]=]
function LipStages.refreshFor(TargetPlayer: Player)
	const BerthNumber = Berths.berthOf(TargetPlayer)
	const WorldRecord = if BerthNumber then Berths.worldOf(BerthNumber) else nil
	const ButtonModel = if WorldRecord then WorldRecord.plate:FindFirstChild(BUTTON_MODEL_NAME) else nil
	if not WorldRecord or not ButtonModel then
		return
	end
	const NextCost = UpgradeEconomy.cost("length", Ride.lipRungOf(WorldRecord.ramp) + 1, TargetPlayer:GetAttribute("OnboardingStage"))
	ButtonModel:SetAttribute("UpgradeCost", NextCost)
	ButtonModel:SetAttribute("Maxed", NextCost == nil)
end

--[=[
	Purchases and animates one lip length upgrade rung for the player's station ramp.
	@param TargetPlayer Player -- Player pressing their lip length button.
	@param ButtonInstance Instance -- Station `LipButton` model.
	@return boolean -- True when the purchase succeeded.
]=]
function LipStages.advanceFor(TargetPlayer: Player, ButtonInstance: Instance): boolean
	const BerthNumber = Berths.berthOf(TargetPlayer)
	const WorldRecord = if BerthNumber then Berths.worldOf(BerthNumber) else nil
	if not WorldRecord then
		return false
	end
	const NextLevel = Ride.lipRungOf(WorldRecord.ramp) + 1
	const WasUpgraded = BossProgress.purchaseUpgrade(TargetPlayer, "length", NextLevel, function(): boolean
		return ApplyUpgradeFor(TargetPlayer, ButtonInstance)
	end)
	LipStages.refreshFor(TargetPlayer)
	return WasUpgraded
end

--[=[
	Restores a player's saved lip length upgrade rung onto their assigned station ramp.
	@param TargetPlayer Player -- Player whose persisted lip rung is being restored.
	@return boolean -- True when restoration completed cleanly.
]=]
function LipStages.restoreFor(TargetPlayer: Player): boolean
	const PlayerData = BossProgress.dataOf(TargetPlayer)
	const BerthNumber = if PlayerData then Berths.berthOf(TargetPlayer) else nil
	const WorldRecord = if BerthNumber then Berths.worldOf(BerthNumber) else nil
	if not PlayerData or not WorldRecord or WorldRecord.plate:GetAttribute("Morphing") or WorldRecord.plate:GetAttribute("LipMorphing") then
		return false
	end

	const ActiveLip = LipStagesColliderHelper.findLip(WorldRecord.ramp)
	if not ActiveLip then
		return false
	end
	if not StateStore.bases[WorldRecord.ramp] then
		StateStore.bases[WorldRecord.ramp] = LipStagesColliderHelper.snapshotShape(ActiveLip)
	end
	Ride.setLipRung(WorldRecord.ramp, PlayerData.UpgradeProgress.length)
	RefreshRampLip(WorldRecord.ramp)
	LipStages.refreshFor(TargetPlayer)
	return true
end

const function WatchButtonModel(ButtonModel: Instance)
	ButtonModel:SetAttribute("UpgradeCost", UpgradeEconomy.cost("length", 1))
	ButtonModel:SetAttribute("Maxed", false)
	const ButtonPart = ButtonModel:FindFirstChild(BUTTON_PART_NAME)
	if ButtonPart and ButtonPart:IsA("BasePart") then
		StationButtons.bind(ButtonPart, CLICK_RANGE, "Upgrade length", "Ramp", function(TargetPlayer: Player): boolean
			return LipStages.advanceFor(TargetPlayer, ButtonModel)
		end)
	end
end

--[=[
	Binds all `LipButton` models in Workspace and wires berth reset handlers for joining players.
]=]
function LipStages.start()
	local ButtonCount = 0
	for _, Descendant: Instance in ipairs(Workspace:GetDescendants()) do
		if Descendant:IsA("Model") and Descendant.Name == BUTTON_MODEL_NAME then
			WatchButtonModel(Descendant)
			ButtonCount += 1
		end
	end
	if ButtonCount == 0 then
		warn(`[LipStages] no lip buttons in the world; expecting Model "{BUTTON_MODEL_NAME}"`)
	else
		print(`[LipStages] watching {ButtonCount} lip buttons`)
	end
	Players.PlayerAdded:Connect(function(JoiningPlayer: Player)
		task.defer(ResetForPlayer, JoiningPlayer)
	end)
	for _, PresentPlayer: Player in ipairs(Players:GetPlayers()) do
		task.defer(ResetForPlayer, PresentPlayer)
	end
end

return table.freeze(LipStages)
