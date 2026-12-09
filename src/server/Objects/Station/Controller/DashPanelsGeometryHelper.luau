--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const PackagesFolder = ReplicatedStorage:WaitForChild("Packages") :: Folder
const CoreFolder = script.Parent.Parent:WaitForChild("Core") :: Folder

-- Libraries --
const Ripple = require(PackagesFolder:WaitForChild("Ripple"))
const CloneGeometry = require(CoreFolder:WaitForChild("CloneGeometry"))

-- Configs --
const PANEL_PREFIX = "Dash Panel"
const MAX_PANELS = 3
const PANEL_DAMPING_RATIO = 0.6
const PANEL_FREQUENCY = 0.9
const PANEL_RISE_DISTANCE = 6

-- Tables --
const TemplatesByRamp = {} :: { [Instance]: { [number]: Model } }
const SlotsByRamp = {} :: { [Instance]: { [number]: CFrame } }

const DashPanelsGeometryHelper = {
	PANEL_PREFIX = PANEL_PREFIX,
	MAX_PANELS = MAX_PANELS,
}

-- Functions --
-- ============================================================================
-- 1. DASH PANEL TEMPLATE BANK, GHOSTING & SPRING EMERGENCE
-- ============================================================================

--[=[
	Returns the canonical child model name for a numbered dash panel (`1..3`).
	@param PanelIndex number -- One-based panel index.
	@return string -- Child model name (`"Dash Panel1"`, etc.).
]=]
function DashPanelsGeometryHelper.panelName(PanelIndex: number): string
	return `{PANEL_PREFIX}{PanelIndex}`
end

--[=[
	Finds a live dash panel model under a ramp by its 1-based slot index.
	@param RampInstance Instance -- Mega-ramp instance.
	@param PanelIndex number -- One-based panel index.
	@return Model? -- Live panel model or nil.
]=]
function DashPanelsGeometryHelper.findPanel(RampInstance: Instance, PanelIndex: number): Model?
	const FoundChild = RampInstance:FindFirstChild(DashPanelsGeometryHelper.panelName(PanelIndex))
	return if FoundChild and FoundChild:IsA("Model") then FoundChild else nil
end

--[=[
	Returns the cached parentless template model for a ramp and panel slot, if captured.
	@param RampInstance Instance -- Mega-ramp instance.
	@param PanelIndex number -- One-based panel index.
	@return Model? -- Cached panel template model or nil.
]=]
function DashPanelsGeometryHelper.templateOf(RampInstance: Instance, PanelIndex: number): Model?
	const Bank = TemplatesByRamp[RampInstance]
	return if Bank then Bank[PanelIndex] else nil
end

--[=[
	Captures parentless geometry copies of dash panels `1..3` from an authored ramp or incoming stage clone.
	@param SourceContainer Instance -- Source ramp or aligned stage clone.
	@param RampInstance Instance -- Owning mega-ramp key.
	@param ShouldOverwrite boolean? -- Whether to replace already-cached templates.
]=]
function DashPanelsGeometryHelper.rememberFrom(
	SourceContainer: Instance,
	RampInstance: Instance,
	ShouldOverwrite: boolean?
)
	local Bank = TemplatesByRamp[RampInstance]
	if not Bank then
		Bank = {}
		TemplatesByRamp[RampInstance] = Bank
	end

	for PanelIndex = 1, MAX_PANELS do
		if not ShouldOverwrite and Bank[PanelIndex] then
			continue
		end
		const SourcePanel = SourceContainer:FindFirstChild(DashPanelsGeometryHelper.panelName(PanelIndex))
		if SourcePanel and SourcePanel:IsA("Model") then
			const ClonedCopy = CloneGeometry(SourcePanel)
			if ClonedCopy:IsA("Model") then
				if Bank[PanelIndex] then
					Bank[PanelIndex]:Destroy()
				end
				Bank[PanelIndex] = ClonedCopy
			end
		end
	end
end

--[=[
	Records world-space panel pivot slots from an aligned stage clone prior to height morphing.
	@param RampInstance Instance -- Owning mega-ramp key.
	@param AlignedClone Instance -- Aligned incoming stage clone.
]=]
function DashPanelsGeometryHelper.recordSlotsFromClone(RampInstance: Instance, AlignedClone: Instance)
	local SlotBank = SlotsByRamp[RampInstance]
	if not SlotBank then
		SlotBank = {}
		SlotsByRamp[RampInstance] = SlotBank
	end
	for PanelIndex = 1, MAX_PANELS do
		const IncomingPanel = AlignedClone:FindFirstChild(DashPanelsGeometryHelper.panelName(PanelIndex))
		if IncomingPanel and IncomingPanel:IsA("Model") then
			SlotBank[PanelIndex] = IncomingPanel:GetPivot()
		end
	end
end

--[=[
	Records initial panel pivot slots from the authored ramp once at boot if none are stored yet.
	@param RampInstance Instance -- Authored mega-ramp instance.
]=]
function DashPanelsGeometryHelper.ensureInitialSlots(RampInstance: Instance)
	if SlotsByRamp[RampInstance] then
		return
	end
	const SlotBank = {} :: { [number]: CFrame }
	SlotsByRamp[RampInstance] = SlotBank
	for PanelIndex = 1, MAX_PANELS do
		const ExistingPanel = DashPanelsGeometryHelper.findPanel(RampInstance, PanelIndex)
		if ExistingPanel then
			SlotBank[PanelIndex] = ExistingPanel:GetPivot()
		end
	end
end

--[=[
	Destroys all live dash panel models (`1..3`) currently parented under a ramp.
	@param RampInstance Instance -- Mega-ramp instance to clear.
]=]
function DashPanelsGeometryHelper.clearPanels(RampInstance: Instance)
	for PanelIndex = 1, MAX_PANELS do
		const ExistingPanel = DashPanelsGeometryHelper.findPanel(RampInstance, PanelIndex)
		if ExistingPanel then
			ExistingPanel:Destroy()
		end
	end
end

--[=[
	Disables `CanCollide` and `CanQuery` on all parts of a dash panel so sled runners and ground rays ignore it.
	@param PanelModel Model -- Dash panel model to ghost.
]=]
function DashPanelsGeometryHelper.makeGhost(PanelModel: Model)
	for _, Descendant: Instance in ipairs(PanelModel:GetDescendants()) do
		if Descendant:IsA("BasePart") then
			Descendant.CanCollide = false
			Descendant.CanQuery = false
		end
	end
end

--[=[
	Clones a ghosted dash panel onto its ramp and seats it at the recorded slot CFrame.
	@param RampInstance Instance -- Target mega-ramp instance.
	@param PanelIndex number -- One-based panel index (`1..3`).
	@return Model? -- Newly added panel model or nil.
]=]
function DashPanelsGeometryHelper.addPanel(RampInstance: Instance, PanelIndex: number): Model?
	const TemplateModel = DashPanelsGeometryHelper.templateOf(RampInstance, PanelIndex)
	if not TemplateModel then
		return nil
	end
	const ClonedPanel = CloneGeometry(TemplateModel)
	if not ClonedPanel:IsA("Model") then
		return nil
	end
	DashPanelsGeometryHelper.makeGhost(ClonedPanel)
	ClonedPanel.Parent = RampInstance

	const SlotBank = SlotsByRamp[RampInstance]
	const SlotFrame = if SlotBank then SlotBank[PanelIndex] else nil
	if SlotFrame then
		ClonedPanel:PivotTo(SlotFrame)
	end
	return ClonedPanel
end

--[=[
	Animates a newly earned dash panel rising up out of the ramp surface on an underdamped spring.
	@param PanelModel Model -- Newly parented dash panel model.
	@param TargetFrame CFrame -- Final resting world pivot CFrame.
]=]
function DashPanelsGeometryHelper.animatePanelIn(PanelModel: Model, TargetFrame: CFrame)
	const StartFrame = TargetFrame * CFrame.new(0, -PANEL_RISE_DISTANCE, 0)
	PanelModel:PivotTo(StartFrame)

	const RiseSpring = Ripple.createSpring(0, {
		dampingRatio = PANEL_DAMPING_RATIO,
		frequency = PANEL_FREQUENCY,
	})
	RiseSpring:onChange(function(Value: any)
		const Progress = Value :: number
		if PanelModel.Parent then
			PanelModel:PivotTo(StartFrame:Lerp(TargetFrame, Progress))
		end
	end)
	RiseSpring:onComplete(function()
		RiseSpring:destroy()
		if PanelModel.Parent then
			PanelModel:PivotTo(TargetFrame)
		end
	end)
	RiseSpring:setGoal(1)
	RiseSpring:start()
end

return table.freeze(DashPanelsGeometryHelper)
