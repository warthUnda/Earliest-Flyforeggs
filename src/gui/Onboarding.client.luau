--!strict
--!native
--!optimize 2

-- Services --
const CollectionService = game:GetService("CollectionService") :: CollectionService
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService
const UserInputService = game:GetService("UserInputService") :: UserInputService
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const LocalPlayer = Players.LocalPlayer
const PlayerGui = LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui
const Packages = ReplicatedStorage:WaitForChild("Packages") :: Folder
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const EconomyCore = Shared:WaitForChild("Utilities"):WaitForChild("Economy"):WaitForChild("Core") :: Folder
const GuiObjects = script.Parent:WaitForChild("Objects") :: Folder

-- Libraries --
const Janitor = require(Packages:WaitForChild("Janitor"))
const OnboardingRules = require(EconomyCore:WaitForChild("OnboardingRules"))
const OnboardingSpotlight = require(GuiObjects:WaitForChild("OnboardingSpotlight"))
const OnboardingWorldHelper = require(GuiObjects:WaitForChild("OnboardingWorldHelper"))
const OnboardingRenderHelper = require(GuiObjects:WaitForChild("OnboardingRenderHelper"))

-- Configs --
const WATCHED_PLAYER_ATTRIBUTES = table.freeze({
	"OnboardingStage", "OnboardingComplete", "PlayerDataReady", "UiRunPhase", "NestCaptureState",
	"OnboardingEggId", "OnboardingNestPosition", "OnboardingNestFrame", "OnboardingNestRadius", "EquippedBoosterId",
})

-- Variables --
local CurrentStage = ""
local ActiveStation: Instance? = nil
local ActiveTarget: BasePart? = nil
local TargetPosition: Vector3? = nil
local TargetArrowOffset = Vector3.new(0, 5, 0)
local IsStopped, IsRefreshQueued = false, false
local RenderConnection: RBXScriptConnection? = nil
local LayoutSize = Vector2.zero
local ObservedNestTemplate: Instance? = nil

-- Tables --
const Cleanup = Janitor.new()
const Spotlight = OnboardingSpotlight.new(PlayerGui)
Cleanup:Add(Spotlight, "Destroy")

const Ui = OnboardingWorldHelper.createOnboardingUi(PlayerGui, Cleanup)
const HiddenInstances = {} :: { [Instance]: any }
const UiArrows = {} :: { [GuiObject]: ImageLabel }
const NestState: OnboardingWorldHelper.NestVisualState = {
	privateNest = nil, privateFrame = nil, ring = nil, ringRadius = nil, ringPosition = nil,
}

script.Destroying:Connect(function()
	Cleanup:Destroy()
end)

-- Local Functions --
const function IsOnboardingActive(): boolean
	return not IsStopped and LocalPlayer:GetAttribute("PlayerDataReady") == true and OnboardingRules.Order[CurrentStage] ~= nil and CurrentStage ~= "Complete"
end

const function ApplyStationVisibility(Candidate: Instance)
	if not ActiveStation then
		return
	end
	local Ancestor: Instance? = Candidate
	while Ancestor and Ancestor.Parent ~= ActiveStation do
		Ancestor = Ancestor.Parent
	end
	if Ancestor then
		const ShouldHide = not IsStopped and LocalPlayer:GetAttribute("OnboardingComplete") ~= true and not OnboardingRules.buttonsVisible(CurrentStage, Ancestor.Name)
		OnboardingWorldHelper.setHidden(HiddenInstances, Candidate, ShouldHide)
	end
end

const function UpdateDirectionsText()
	const Preferred = UserInputService.PreferredInput
	const ActionVerb = if Preferred == Enum.PreferredInput.Touch
		then "Tap on"
		elseif Preferred == Enum.PreferredInput.Gamepad or Preferred == Enum.PreferredInput.MicroGamepad then "Activate"
		else "Click on"

	const TemplateDirections = OnboardingRules.Directions[CurrentStage] or ""
	Ui.Directions.Text = TemplateDirections:gsub("^Click on", ActionVerb)

	const RunPhase = LocalPlayer:GetAttribute("UiRunPhase")
	Ui.Directions.Visible = CurrentStage ~= "Boost" and RunPhase ~= "landed"
	if (CurrentStage == "LaunchFirst" or CurrentStage == "FlyFirst") and RunPhase == "sliding" then
		Ui.Directions.Text = "Your first run is starting!"
	elseif RunPhase == "readied" then
		Ui.Directions.Text = "Start your first run!"
	end
end

const function AddUiArrowTarget(Candidate: Instance)
	if Candidate:IsA("GuiObject") and not UiArrows[Candidate] then
		const Indicator = OnboardingWorldHelper.createArrow(Ui.Gui, "ControlArrow")
		Indicator.Visible = false
		UiArrows[Candidate] = Indicator
		UpdateDirectionsText()
	end
end

const function RenderGuidanceFrame()
	LayoutSize = OnboardingRenderHelper.renderGuidanceFrame(
		LocalPlayer, PlayerGui, Ui, Spotlight, UiArrows, CurrentStage, TargetPosition, TargetArrowOffset, LayoutSize
	)
end

local RefreshOnboarding: () -> ()
const function QueueRefresh()
	if IsRefreshQueued or IsStopped then
		return
	end
	IsRefreshQueued = true
	task.defer(function()
		IsRefreshQueued = false
		if not IsStopped then
			RefreshOnboarding()
		end
	end)
end

const function WatchStation()
	Cleanup:Remove("Station")
	OnboardingWorldHelper.restoreAllHidden(HiddenInstances)

	const SpawnLoc = LocalPlayer.RespawnLocation
	ActiveStation = if SpawnLoc then SpawnLoc.Parent else nil
	if not ActiveStation then
		return
	end

	const StationOwner = Janitor.new()
	Cleanup:Add(StationOwner, "Destroy", "Station")
	StationOwner:Add(ActiveStation.DescendantAdded:Connect(function(Added: Instance)
		ApplyStationVisibility(Added)
		if Added:IsA("Model") or Added:IsA("BasePart") then
			QueueRefresh()
		end
	end))
	StationOwner:Add(ActiveStation.DescendantRemoving:Connect(function(Removed: Instance)
		OnboardingWorldHelper.setHidden(HiddenInstances, Removed, false)
		if Removed == ActiveTarget then
			QueueRefresh()
		end
	end))

	const BerthNumber = string.match(ActiveStation.Name, "^PlayerPlate(%d+)$")
	const MegaRamp = if BerthNumber then Workspace:FindFirstChild("MegaRamp" .. BerthNumber) else nil
	if MegaRamp then
		StationOwner:Add(MegaRamp.DescendantAdded:Connect(function(Added: Instance)
			if Added.Name == "SlidePrompt" then
				QueueRefresh()
			end
		end))
	end
	QueueRefresh()
end

RefreshOnboarding = function()
	const RawStage = LocalPlayer:GetAttribute("OnboardingStage")
	CurrentStage = if type(RawStage) == "string" then RawStage else ""
	if CurrentStage == "Complete" then
		Cleanup:Destroy()
		return
	end

	const CurrentlyActive = IsOnboardingActive()
	Ui.Gui.Enabled = CurrentlyActive
	if not CurrentlyActive then
		Spotlight.update({})
	end

	OnboardingWorldHelper.syncStarterNest(LocalPlayer, Ui.GuidanceFolder, CurrentlyActive, CurrentStage, NestState)
	ActiveTarget, TargetPosition, TargetArrowOffset = OnboardingRenderHelper.resolveObjectiveTarget(
		LocalPlayer, Ui, CurrentlyActive, CurrentStage, ActiveStation, NestState
	)
	UpdateDirectionsText()

	if ActiveStation then
		for _, Descendant: Instance in ipairs(ActiveStation:GetDescendants()) do
			ApplyStationVisibility(Descendant)
		end
	end
	for _, ChildGui: Instance in ipairs(PlayerGui:GetChildren()) do
		if ChildGui:IsA("SurfaceGui") then
			ApplyStationVisibility(ChildGui)
		end
	end

	if CurrentlyActive and not RenderConnection then
		RenderConnection = RunService.RenderStepped:Connect(RenderGuidanceFrame)
	elseif not CurrentlyActive and RenderConnection then
		RenderConnection:Disconnect()
		RenderConnection = nil
		for _, ArmPart: BasePart in ipairs(Ui.Chevrons) do
			ArmPart.Transparency = 1
		end
		Ui.TargetBillboard.Enabled, Ui.EdgeArrow.Visible = false, false
	end
end

-- Functions --
-- ============================================================================
-- 1. EVENT BINDINGS & STARTUP
-- ============================================================================
Cleanup:Add(CollectionService:GetInstanceAddedSignal("OnboardingArrowTarget"):Connect(AddUiArrowTarget))
Cleanup:Add(CollectionService:GetInstanceRemovedSignal("OnboardingArrowTarget"):Connect(function(Removed: Instance)
	if Removed:IsA("GuiObject") and UiArrows[Removed] then
		UiArrows[Removed]:Destroy()
		UiArrows[Removed] = nil
		UpdateDirectionsText()
	end
end))
for _, Tagged: Instance in ipairs(CollectionService:GetTagged("OnboardingArrowTarget")) do
	AddUiArrowTarget(Tagged)
end

Cleanup:Add(UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(UpdateDirectionsText))
Cleanup:Add(UserInputService.GamepadConnected:Connect(UpdateDirectionsText))
Cleanup:Add(UserInputService.LastInputTypeChanged:Connect(function(Kind: Enum.UserInputType)
	if Kind.Name:sub(1, 7) == "Gamepad" then
		UpdateDirectionsText()
	end
end))
Cleanup:Add(UserInputService.GamepadDisconnected:Connect(UpdateDirectionsText))
Cleanup:Add(LocalPlayer:GetPropertyChangedSignal("RespawnLocation"):Connect(WatchStation))

const function WatchCharacter(Character: Model)
	Cleanup:Remove("Character")
	Cleanup:Add(Character.DescendantAdded:Connect(function(Added: Instance)
		if Added.Name == "SledRiderWeld" or Added.Name == "SlidePrompt" then
			QueueRefresh()
		end
	end), "Disconnect", "Character")
	QueueRefresh()
end

Cleanup:Add(LocalPlayer.CharacterAdded:Connect(WatchCharacter))
if LocalPlayer.Character then
	WatchCharacter(LocalPlayer.Character)
end

Cleanup:Add(PlayerGui.ChildAdded:Connect(function(Child: Instance)
	if Child:IsA("SurfaceGui") then
		ApplyStationVisibility(Child)
	end
end))

const function WatchNestTemplate(Candidate: Instance)
	if Candidate == ObservedNestTemplate or Candidate.Name ~= "OnboardingNestTemplate" or not Candidate:IsA("Model") then
		return
	end
	Cleanup:Remove("NestTemplate")
	ObservedNestTemplate = Candidate
	const Owner = Janitor.new()
	Cleanup:Add(Owner, "Destroy", "NestTemplate")
	Owner:Add(Candidate.DescendantAdded:Connect(QueueRefresh))
	Owner:Add(Candidate.DescendantRemoving:Connect(QueueRefresh))
	Owner:Add(Candidate:GetAttributeChangedSignal("FlightWarmupDescendantCount"):Connect(QueueRefresh))
	QueueRefresh()
end

Cleanup:Add(ReplicatedStorage.ChildAdded:Connect(WatchNestTemplate))
Cleanup:Add(ReplicatedStorage.ChildRemoved:Connect(function(Removed: Instance)
	if Removed == ObservedNestTemplate then
		ObservedNestTemplate = nil
		Cleanup:Remove("NestTemplate")
		QueueRefresh()
	end
end))

const ExistingNestTemplate = ReplicatedStorage:FindFirstChild("OnboardingNestTemplate")
if ExistingNestTemplate then
	WatchNestTemplate(ExistingNestTemplate)
end

for _, AttributeName: string in ipairs(WATCHED_PLAYER_ATTRIBUTES) do
	Cleanup:Add(LocalPlayer:GetAttributeChangedSignal(AttributeName):Connect(QueueRefresh))
end

Cleanup:Add(function()
	IsStopped = true
	if RenderConnection then
		RenderConnection:Disconnect()
		RenderConnection = nil
	end
	OnboardingWorldHelper.restoreAllHidden(HiddenInstances)
end, true)

if not IsStopped then
	WatchStation()
	RefreshOnboarding()
end
