--!strict
--!native
--!optimize 2

-- Services --
const GuiService = game:GetService("GuiService") :: GuiService
const Players = game:GetService("Players") :: Players
const ProximityPromptService = game:GetService("ProximityPromptService") :: ProximityPromptService
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const UserInputService = game:GetService("UserInputService") :: UserInputService

-- Static References --
const LocalPlayer = Players.LocalPlayer
const PlayerGui = LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui
const Packages = ReplicatedStorage:WaitForChild("Packages") :: Folder
const GuiObjects = script.Parent:WaitForChild("Objects") :: Folder

-- Libraries --
const Janitor = require(Packages:WaitForChild("Janitor"))
const SlideStartUiHelper = require(GuiObjects:WaitForChild("SlideStartUiHelper"))

-- Variables --
local IsStopped = false
local ActiveSlidePrompt: ProximityPrompt? = nil
local HeldPointer: InputObject? = nil

-- Tables --
const Cleanup = Janitor.new()
const Ui = SlideStartUiHelper.createUi(PlayerGui, Cleanup)

script.Destroying:Connect(function()
	Cleanup:Destroy()
end)

-- Local Functions --
const function ReleasePointer()
	if HeldPointer and ActiveSlidePrompt and ActiveSlidePrompt.Parent then
		ActiveSlidePrompt:InputHoldEnd()
	end
	HeldPointer = nil
end

const function UpdateInputHint()
	const Preference = UserInputService.PreferredInput
	const IsGamepad = Preference == Enum.PreferredInput.Gamepad or Preference == Enum.PreferredInput.MicroGamepad
	Ui.InputImage.Visible = IsGamepad
	Ui.InputText.Visible = not IsGamepad
	if IsGamepad then
		Ui.InputImage.Image = UserInputService:GetImageForKeyCode(Enum.KeyCode.ButtonX)
	end
	Ui.InputText.Text = if Preference == Enum.PreferredInput.Touch then "TAP" else "E"
	Ui.CenterText.Text = "Start sliding"

	const ViewSize = Ui.Gui.AbsoluteSize
	const IsCompact = math.min(ViewSize.X, ViewSize.Y) < 650
	Ui.CenterScale.Scale = if IsCompact
		then math.min(1, math.max(0.1, ViewSize.X - 32) / 330)
		else math.clamp(math.min(ViewSize.X / 1050, ViewSize.Y / 620), 0.72, 1.1)
	Ui.CenterButton.Position = UDim2.fromScale(0.5, if IsCompact and ViewSize.Y < 400 then 0.6 else 0.5)
end

const function RefreshPromptState()
	if IsStopped then
		return
	end
	const Character = LocalPlayer.Character
	const RootPart = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
	const RiderWeld = if RootPart then RootPart:FindFirstChild("SledRiderWeld") else nil
	const SledPart = if RiderWeld and RiderWeld:IsA("WeldConstraint") then RiderWeld.Part0 else nil
	const FoundPrompt = if SledPart then SledPart:FindFirstChild("SlidePrompt") else nil
	const NextPrompt: ProximityPrompt? = if PlayerGui:GetAttribute("ControllerUiActive") ~= true
			and LocalPlayer:GetAttribute("UiRunPhase") == "readied"
			and FoundPrompt
			and FoundPrompt:IsA("ProximityPrompt")
			and FoundPrompt.Enabled
		then FoundPrompt
		else nil

	if NextPrompt ~= ActiveSlidePrompt then
		ReleasePointer()
		ActiveSlidePrompt = NextPrompt
	end
	Ui.CenterButton.Visible = NextPrompt ~= nil
	const Stage = LocalPlayer:GetAttribute("OnboardingStage")
	Ui.AutomaticLabel.Visible = Stage == "LaunchFirst" or Stage == "FlyFirst"
	UpdateInputHint()
end

-- Functions --

-- ============================================================================
-- 1. INPUT & SLED PROMPT SYNCHRONIZATION
-- ============================================================================

Cleanup:Add(Ui.CenterButton.InputBegan:Connect(function(Input: InputObject)
	if
		Ui.CenterButton.Visible
		and ActiveSlidePrompt
		and not HeldPointer
		and not GuiService.MenuIsOpen
		and PlayerGui:GetAttribute("ControllerUiActive") ~= true
		and UserInputService:GetFocusedTextBox() == nil
		and (
			Input.UserInputType == Enum.UserInputType.Touch
			or Input.UserInputType == Enum.UserInputType.MouseButton1
			or Input.KeyCode == Enum.KeyCode.ButtonA
		)
	then
		HeldPointer = Input
		ActiveSlidePrompt:InputHoldBegin()
	end
end))
Cleanup:Add(UserInputService.InputEnded:Connect(function(Input: InputObject)
	if HeldPointer == Input then
		ReleasePointer()
	end
end))
Cleanup:Add(UserInputService.WindowFocusReleased:Connect(ReleasePointer))
Cleanup:Add(GuiService.MenuOpened:Connect(ReleasePointer))
Cleanup:Add(UserInputService.TextBoxFocused:Connect(ReleasePointer))
Cleanup:Add(UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(function()
	ReleasePointer()
	UpdateInputHint()
end))
Cleanup:Add(UserInputService.GamepadConnected:Connect(UpdateInputHint))
Cleanup:Add(UserInputService.LastInputTypeChanged:Connect(function(Kind: Enum.UserInputType)
	if Kind.Name:sub(1, 7) == "Gamepad" then
		UpdateInputHint()
	end
end))
Cleanup:Add(UserInputService.GamepadDisconnected:Connect(function()
	ReleasePointer()
	UpdateInputHint()
end))
Cleanup:Add(PlayerGui:GetAttributeChangedSignal("ControllerUiActive"):Connect(RefreshPromptState))
Cleanup:Add(Ui.Gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(UpdateInputHint))
Cleanup:Add(LocalPlayer:GetAttributeChangedSignal("UiRunPhase"):Connect(RefreshPromptState))
Cleanup:Add(LocalPlayer:GetAttributeChangedSignal("OnboardingStage"):Connect(RefreshPromptState))
Cleanup:Add(ProximityPromptService.PromptShown:Connect(function(Prompt: ProximityPrompt)
	if Prompt.Name == "SlidePrompt" then
		RefreshPromptState()
	end
end))
Cleanup:Add(ProximityPromptService.PromptHidden:Connect(function(Prompt: ProximityPrompt)
	if Prompt == ActiveSlidePrompt then
		ReleasePointer()
		ActiveSlidePrompt = nil
		Ui.CenterButton.Visible = false
	end
end))

const function WatchCharacter(Character: Model)
	Cleanup:Remove("Character")
	const CharacterOwner = Janitor.new()
	Cleanup:Add(CharacterOwner, "Destroy", "Character")
	CharacterOwner:Add(Character.DescendantAdded:Connect(function(Added: Instance)
		if Added.Name == "SledRiderWeld" then
			task.defer(RefreshPromptState)
		end
	end))
	CharacterOwner:Add(Character.DescendantRemoving:Connect(function(Removed: Instance)
		if Removed.Name == "SledRiderWeld" then
			task.defer(RefreshPromptState)
		end
	end))
	RefreshPromptState()
end

Cleanup:Add(LocalPlayer.CharacterAdded:Connect(WatchCharacter))
Cleanup:Add(function()
	IsStopped = true
	ReleasePointer()
end, true)

if LocalPlayer.Character then
	WatchCharacter(LocalPlayer.Character)
end
RefreshPromptState()
