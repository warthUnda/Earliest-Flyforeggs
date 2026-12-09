--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const UtilitiesFolder = SharedFolder:WaitForChild("Utilities") :: Folder
const PackagesFolder = ReplicatedStorage:WaitForChild("Packages") :: Folder
const ObjectsFolder = script.Parent.Parent.Parent :: Folder
const ProgressionControllerFolder = ObjectsFolder:WaitForChild("Progression"):WaitForChild("Controller") :: Folder

-- Libraries --
const Charm = require(PackagesFolder:WaitForChild("Charm"))
const UpgradeEconomy = require(UtilitiesFolder.Economy.Core.UpgradeEconomy)
const Berths = require(script.Parent:WaitForChild("Berths"))
const StationButtons = require(script.Parent:WaitForChild("StationButtons"))
const RampExitRings = require(script.Parent:WaitForChild("RampExitRings"))
const DashPanelsGeometryHelper = require(script.Parent:WaitForChild("DashPanelsGeometryHelper"))
const BossProgress = require(ProgressionControllerFolder:WaitForChild("BossProgress"))

-- Configs --
const BUTTON_MODEL_NAME = "DashButton"
const BUTTON_PART_NAME = "Button"
const MAX_PANELS = DashPanelsGeometryHelper.MAX_PANELS
const MAX_UPGRADES = #UpgradeEconomy.Prices.dash
const CLICK_RANGE = 90
const PRESS_LOCKOUT = 0.75

-- Tables --
const CountsAtom = Charm.atom({} :: { [Instance]: number? })
const LastPressByRamp = {} :: { [Instance]: number }
const DashPanels = {}

-- Functions --
-- ============================================================================
-- 1. DASH TRACK STATE, MORPH HOOKS & UPGRADE HANDLERS
-- ============================================================================

const function SetCount(RampInstance: Instance, NextCount: number)
	CountsAtom(function(CurrentCounts: { [Instance]: number? })
		if (CurrentCounts[RampInstance] or 0) == NextCount then
			return CurrentCounts
		end
		const Updated = table.clone(CurrentCounts)
		Updated[RampInstance] = if NextCount == 0 then nil else NextCount
		return Updated
	end)
end

--[=[
	Returns the number of dash track upgrades (`0..6`) currently active on a ramp.
	@param RampInstance Instance -- Mega-ramp instance to query.
	@return number -- Earned dash upgrade count.
]=]
function DashPanels.countOf(RampInstance: Instance): number
	return CountsAtom()[RampInstance] or 0
end

const function RefreshRampPanels(RampInstance: Instance)
	const EarnedCount = DashPanels.countOf(RampInstance)
	for PanelIndex = 1, MAX_PANELS do
		const ExistingPanel = DashPanelsGeometryHelper.findPanel(RampInstance, PanelIndex)
		if PanelIndex <= EarnedCount then
			if not ExistingPanel then
				if DashPanelsGeometryHelper.templateOf(RampInstance, PanelIndex) then
					DashPanelsGeometryHelper.addPanel(RampInstance, PanelIndex)
				else
					warn(
						`[DashPanels] missing template for {DashPanelsGeometryHelper.panelName(PanelIndex)}, press ignored`
					)
					SetCount(RampInstance, PanelIndex - 1)
					return
				end
			end
		elseif ExistingPanel then
			ExistingPanel:Destroy()
		end
	end
	RampExitRings.refresh(RampInstance, EarnedCount)
end

--[=[
	Captures incoming panel templates and prunes unearned panels from a stage clone before height morphing.
	@param RampInstance Instance -- Target mega-ramp instance.
	@param IncomingClone Instance -- Aligned incoming stage clone.
]=]
function DashPanels.beginStage(RampInstance: Instance, IncomingClone: Instance)
	RampExitRings.beginHeight(RampInstance)
	DashPanelsGeometryHelper.rememberFrom(IncomingClone, RampInstance, true)
	DashPanelsGeometryHelper.recordSlotsFromClone(RampInstance, IncomingClone)

	const EarnedCount = DashPanels.countOf(RampInstance)
	for PanelIndex = 1, math.min(EarnedCount, MAX_PANELS) do
		const KeptPanel = IncomingClone:FindFirstChild(DashPanelsGeometryHelper.panelName(PanelIndex))
		if KeptPanel and KeptPanel:IsA("Model") then
			DashPanelsGeometryHelper.makeGhost(KeptPanel)
		end
	end
	for PanelIndex = EarnedCount + 1, MAX_PANELS do
		const IncomingPanel = IncomingClone:FindFirstChild(DashPanelsGeometryHelper.panelName(PanelIndex))
		if IncomingPanel then
			IncomingPanel:Destroy()
		end
		const StrayPanel = DashPanelsGeometryHelper.findPanel(RampInstance, PanelIndex)
		if StrayPanel then
			StrayPanel:Destroy()
		end
	end
end

--[=[
	Converges dash panels and exit rings onto the recorded count after a height morph completes.
	@param RampInstance Instance -- Mega-ramp finishing its height morph.
]=]
function DashPanels.onHeightFinished(RampInstance: Instance)
	RampExitRings.finishHeight(RampInstance)
	RefreshRampPanels(RampInstance)
end

const function ResetRamp(RampInstance: Instance)
	DashPanelsGeometryHelper.rememberFrom(RampInstance, RampInstance, false)
	DashPanelsGeometryHelper.ensureInitialSlots(RampInstance)
	SetCount(RampInstance, 0)
	LastPressByRamp[RampInstance] = nil
	DashPanelsGeometryHelper.clearPanels(RampInstance)
	RampExitRings.refresh(RampInstance, 0)
end

--[=[
	Resets dash upgrades and clears panels on the ramp assigned to a newly joined player.
	@param TargetPlayer Player -- Player whose berth is being reset.
]=]
function DashPanels.resetFor(TargetPlayer: Player)
	const BerthNumber = Berths.berthOf(TargetPlayer)
	const WorldRecord = if BerthNumber then Berths.worldOf(BerthNumber) else nil
	if not WorldRecord or not WorldRecord.ramp:IsA("Model") then
		return
	end
	ResetRamp(WorldRecord.ramp)
end

const function ApplyUpgradeFor(TargetPlayer: Player, ButtonInstance: Instance): boolean
	const WorldRecord = Berths.buttonWorldFor(TargetPlayer, ButtonInstance, BUTTON_MODEL_NAME, CLICK_RANGE)
	if not WorldRecord then
		return false
	end
	const BerthNumber = Berths.berthOf(TargetPlayer)
	const RampInstance = WorldRecord.ramp
	if not RampInstance:IsA("Model") then
		return false
	end

	const Now = os.clock()
	if Now - (LastPressByRamp[RampInstance] or 0) < PRESS_LOCKOUT then
		return false
	end
	LastPressByRamp[RampInstance] = Now

	const NextCount = DashPanels.countOf(RampInstance) + 1
	if NextCount > MAX_UPGRADES then
		return false
	end

	const TemplateModel = DashPanelsGeometryHelper.templateOf(RampInstance, NextCount)
	if NextCount <= MAX_PANELS and not DashPanelsGeometryHelper.findPanel(RampInstance, NextCount) and not TemplateModel then
		warn(
			`[DashPanels] berth {BerthNumber} has no template for {DashPanelsGeometryHelper.panelName(NextCount)}, press ignored`
		)
		return false
	end

	SetCount(RampInstance, NextCount)
	if not DashPanelsGeometryHelper.findPanel(RampInstance, NextCount) and TemplateModel then
		const AddedPanel = DashPanelsGeometryHelper.addPanel(RampInstance, NextCount)
		if AddedPanel then
			DashPanelsGeometryHelper.animatePanelIn(AddedPanel, AddedPanel:GetPivot())
		end
	end
	RefreshRampPanels(RampInstance)
	return true
end

--[=[
	Refreshes the `UpgradeCost` and `Maxed` attributes on a player's station `DashButton`.
	@param TargetPlayer Player -- Station owner to refresh.
]=]
function DashPanels.refreshFor(TargetPlayer: Player)
	const BerthNumber = Berths.berthOf(TargetPlayer)
	const WorldRecord = if BerthNumber then Berths.worldOf(BerthNumber) else nil
	const ButtonModel = if WorldRecord then WorldRecord.plate:FindFirstChild(BUTTON_MODEL_NAME) else nil
	if not WorldRecord or not ButtonModel then
		return
	end
	const NextCost = UpgradeEconomy.cost(
		"dash",
		DashPanels.countOf(WorldRecord.ramp) + 1,
		TargetPlayer:GetAttribute("OnboardingStage")
	)
	ButtonModel:SetAttribute("UpgradeCost", NextCost)
	ButtonModel:SetAttribute("Maxed", NextCost == nil)
end

--[=[
	Purchases and applies the next dash panel / exit ring upgrade for a player's ramp.
	@param TargetPlayer Player -- Player pressing their dash button.
	@param ButtonInstance Instance -- Station `DashButton` model.
	@return boolean -- True when the purchase succeeded.
]=]
function DashPanels.advanceFor(TargetPlayer: Player, ButtonInstance: Instance): boolean
	const BerthNumber = Berths.berthOf(TargetPlayer)
	const WorldRecord = if BerthNumber then Berths.worldOf(BerthNumber) else nil
	if not WorldRecord then
		return false
	end
	const WasUpgraded = BossProgress.purchaseUpgrade(
		TargetPlayer,
		"dash",
		DashPanels.countOf(WorldRecord.ramp) + 1,
		function(): boolean
			return ApplyUpgradeFor(TargetPlayer, ButtonInstance)
		end
	)
	DashPanels.refreshFor(TargetPlayer)
	return WasUpgraded
end

--[=[
	Restores a player's saved dash upgrade count onto their assigned station ramp.
	@param TargetPlayer Player -- Player whose persisted dash count is being restored.
	@return boolean -- True when the ramp converged on the saved count.
]=]
function DashPanels.restoreFor(TargetPlayer: Player): boolean
	const PlayerData = BossProgress.dataOf(TargetPlayer)
	if not PlayerData then
		return false
	end
	const BerthNumber = Berths.berthOf(TargetPlayer)
	const WorldRecord = if BerthNumber then Berths.worldOf(BerthNumber) else nil
	if not WorldRecord then
		return false
	end
	SetCount(WorldRecord.ramp, PlayerData.UpgradeProgress.dash)
	RefreshRampPanels(WorldRecord.ramp)
	DashPanels.refreshFor(TargetPlayer)
	return DashPanels.countOf(WorldRecord.ramp) == PlayerData.UpgradeProgress.dash
end

const function WatchButtonModel(ButtonModel: Instance)
	ButtonModel:SetAttribute("UpgradeCost", UpgradeEconomy.cost("dash", 1))
	ButtonModel:SetAttribute("Maxed", false)
	const ButtonPart = ButtonModel:FindFirstChild(BUTTON_PART_NAME)
	if not ButtonPart or not ButtonPart:IsA("BasePart") then
		return
	end
	StationButtons.bind(ButtonPart, CLICK_RANGE, "Upgrade boost", "Dash panels", function(TargetPlayer: Player): boolean
		return DashPanels.advanceFor(TargetPlayer, ButtonModel)
	end)
end

--[=[
	Initializes exit rings, binds all `DashButton` models, and clears authored panels on server boot.
]=]
function DashPanels.start()
	RampExitRings.start()
	local ButtonCount = 0
	for _, Descendant: Instance in ipairs(Workspace:GetDescendants()) do
		if Descendant:IsA("Model") and Descendant.Name == BUTTON_MODEL_NAME then
			WatchButtonModel(Descendant)
			ButtonCount += 1
		end
	end
	if ButtonCount == 0 then
		warn(
			`[DashPanels] no dash buttons in the world; expecting Model "{BUTTON_MODEL_NAME}" with Part "{BUTTON_PART_NAME}" under a plate`
		)
	else
		print(`[DashPanels] watching {ButtonCount} dash buttons`)
	end

	for _, Child: Instance in ipairs(Workspace:GetChildren()) do
		if Child:IsA("Model") and Child.Name:match("^MegaRamp%d+$") then
			ResetRamp(Child)
		end
	end

	Players.PlayerAdded:Connect(function(JoiningPlayer: Player)
		task.defer(DashPanels.resetFor, JoiningPlayer)
	end)
end

if RunService:IsStudio() then
	DashPanels.testAdvanceFor = ApplyUpgradeFor
end

return table.freeze(DashPanels)
