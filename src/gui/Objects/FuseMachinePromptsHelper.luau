--!strict
--!native
--!optimize 2

-- Services --
const GuiService = game:GetService("GuiService") :: GuiService
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const TweenService = game:GetService("TweenService") :: TweenService
const UserInputService = game:GetService("UserInputService") :: UserInputService
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const Packages = ReplicatedStorage:WaitForChild("Packages") :: Folder

-- Libraries --
const Janitor = require(Packages:WaitForChild("Janitor"))
const FuseMachineWidgetsHelper = require(script.Parent:WaitForChild("FuseMachineWidgetsHelper"))

-- Configs --
const PAPER_COLOR = FuseMachineWidgetsHelper.PAPER_COLOR
const TEAL_COLOR = FuseMachineWidgetsHelper.TEAL_COLOR

-- Tables --
const FuseMachinePromptsHelper = {}

-- Functions --

-- ============================================================================
-- 1. WORLD FUSE MACHINE BILLBOARD PROMPTS
-- ============================================================================

--[=[
	Mounts FuseMachinePrompts ScreenGui and binds custom hold-progress BillboardGuis onto all FuseMachine models in Workspace.
	@param player LocalPlayer.
	@param playerGui Target PlayerGui container.
	@param fuseGui FuseMachineGui ScreenGui (disables prompts while open).
	@param cleanup Owning Janitor.
]=]
function FuseMachinePromptsHelper.mountWorldPrompts(
	player: Player,
	playerGui: PlayerGui,
	fuseGui: ScreenGui,
	cleanup: any
)
	const PromptsGui = cleanup:Add(Instance.new("ScreenGui")) :: ScreenGui
	PromptsGui.Name = "FuseMachinePrompts"
	PromptsGui.ResetOnSpawn = false
	PromptsGui.DisplayOrder = 40
	PromptsGui.Parent = playerGui

	const function BindPrompt(Candidate: Instance, Owner: any)
		if not Candidate:IsA("ProximityPrompt") or Candidate.Name ~= "FuseMachinePrompt" or Owner:Get(Candidate) then
			return
		end

		const Scope = Janitor.new()
		Owner:Add(Scope, "Destroy", Candidate)

		const Billboard = Scope:Add(Instance.new("BillboardGui")) :: BillboardGui
		Billboard.Name = "FusePrompt"
		Billboard.Adornee = Candidate.Parent
		Billboard.Active = true
		Billboard.Enabled = false
		Billboard.Size = UDim2.fromOffset(190, 65)
		Billboard.StudsOffsetWorldSpace = Vector3.new(0, 2, 0)
		Billboard.AlwaysOnTop = true
		Billboard.Parent = PromptsGui

		const HoldButton = Instance.new("TextButton")
		HoldButton.Name = "Hold"
		HoldButton.Size = UDim2.fromScale(1, 1)
		HoldButton.BorderSizePixel = 0
		HoldButton.ZIndex = 1
		HoldButton.Text = ""
		HoldButton.Active = true
		HoldButton.Parent = Billboard
		FuseMachineWidgetsHelper.applyRounded(HoldButton, PAPER_COLOR)

		const KeyLabel = FuseMachineWidgetsHelper.createText(HoldButton, "Key", "Hold to fuse", 8, 7, 174, 39, 22)
		const KeyIcon = FuseMachineWidgetsHelper.createImage(HoldButton, "GamepadKey", "", 10, 11, 30, 30)
		KeyIcon.Visible = false

		const ProgressBar = FuseMachineWidgetsHelper.createFrame(
			"Progress",
			HoldButton,
			UDim2.fromOffset(8, 52),
			UDim2.fromOffset(0, 5)
		)
		ProgressBar.BackgroundColor3 = TEAL_COLOR
		ProgressBar.BackgroundTransparency = 0

		local HeldInput: InputObject? = nil

		const function ResetProgress()
			Scope:Remove("Tween")
			ProgressBar.Size = UDim2.fromOffset(0, 5)
		end

		const function ReleaseHold()
			if HeldInput then
				HeldInput = nil
				if Candidate.Parent then
					Candidate:InputHoldEnd()
				end
			end
			ResetProgress()
		end

		const function RefreshEligibility()
			Candidate.Enabled = Candidate:GetAttribute("OwnerUserId") == player.UserId
				and not fuseGui.Enabled
				and not GuiService.MenuIsOpen
				and UserInputService:GetFocusedTextBox() == nil
				and player:GetAttribute("UiAtStation") == true
				and player:GetAttribute("PlayerDataReady") == true
			if not Candidate.Enabled then
				ReleaseHold()
			end
		end

		const function UpdateHint()
			const Preferred = UserInputService.PreferredInput
			const IsGamepad = Preferred == Enum.PreferredInput.Gamepad
			const KeyCode = if IsGamepad then Candidate.GamepadKeyCode else Candidate.KeyboardKeyCode
			KeyIcon.Visible = IsGamepad
			KeyIcon.Image = if IsGamepad then UserInputService:GetImageForKeyCode(KeyCode) else ""
			KeyLabel.Position = UDim2.fromOffset(if IsGamepad then 44 else 8, 7)
			KeyLabel.Size = UDim2.fromOffset(if IsGamepad then 138 else 174, 39)
			KeyLabel.Text = if Preferred == Enum.PreferredInput.Touch
				then "Hold to fuse"
				elseif IsGamepad then "Fuse pets"
				else `[{UserInputService:GetStringForKeyCode(KeyCode)}] Fuse pets`
		end

		Scope:Add(Candidate:GetAttributeChangedSignal("OwnerUserId"):Connect(RefreshEligibility))
		Scope:Add(Candidate:GetPropertyChangedSignal("Enabled"):Connect(RefreshEligibility))
		Scope:Add(player:GetAttributeChangedSignal("UiAtStation"):Connect(RefreshEligibility))
		Scope:Add(player:GetAttributeChangedSignal("PlayerDataReady"):Connect(RefreshEligibility))
		Scope:Add(fuseGui:GetPropertyChangedSignal("Enabled"):Connect(RefreshEligibility))

		Scope:Add(Candidate.PromptShown:Connect(function()
			Billboard.Enabled = Candidate.Enabled
			UpdateHint()
		end))
		Scope:Add(Candidate.PromptHidden:Connect(function()
			Billboard.Enabled = false
			ReleaseHold()
		end))
		Scope:Add(Candidate.PromptButtonHoldBegan:Connect(function()
			ResetProgress()
			const HoldTween = TweenService:Create(
				ProgressBar,
				TweenInfo.new(Candidate.HoldDuration, Enum.EasingStyle.Linear),
				{ Size = UDim2.new(1, -16, 0, 5) }
			)
			Scope:Add(HoldTween, "Cancel", "Tween")
			HoldTween:Play()
		end))
		Scope:Add(Candidate.PromptButtonHoldEnded:Connect(ResetProgress))
		Scope:Add(Candidate.Triggered:Connect(ResetProgress))

		Scope:Add(HoldButton.InputBegan:Connect(function(Input: InputObject)
			if
				not HeldInput
				and Candidate.Enabled
				and not GuiService.MenuIsOpen
				and UserInputService:GetFocusedTextBox() == nil
				and Input.UserInputState ~= Enum.UserInputState.Change
				and (
					Input.UserInputType == Enum.UserInputType.Touch
					or Input.UserInputType == Enum.UserInputType.MouseButton1
					or Input.KeyCode == Enum.KeyCode.ButtonA
				)
			then
				HeldInput = Input
				Candidate:InputHoldBegin()
			end
		end))
		Scope:Add(UserInputService.InputEnded:Connect(function(Input: InputObject)
			if
				Input == HeldInput
				or (HeldInput and Input.KeyCode == Enum.KeyCode.ButtonA and HeldInput.KeyCode == Input.KeyCode)
			then
				ReleaseHold()
			end
		end))
		Scope:Add(UserInputService.WindowFocusReleased:Connect(ReleaseHold))
		Scope:Add(UserInputService.GamepadDisconnected:Connect(function()
			ReleaseHold()
			UpdateHint()
		end))
		Scope:Add(GuiService.MenuOpened:Connect(function()
			ReleaseHold()
			RefreshEligibility()
		end))
		Scope:Add(GuiService.MenuClosed:Connect(RefreshEligibility))
		Scope:Add(UserInputService.TextBoxFocused:Connect(function()
			ReleaseHold()
			RefreshEligibility()
		end))
		Scope:Add(UserInputService.TextBoxFocusReleased:Connect(RefreshEligibility))
		Scope:Add(UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(function()
			ReleaseHold()
			UpdateHint()
		end))
		Scope:Add(UserInputService.GamepadConnected:Connect(UpdateHint))
		Scope:Add(UserInputService.LastInputTypeChanged:Connect(function(Kind: Enum.UserInputType)
			if Kind.Name:sub(1, 7) == "Gamepad" then
				UpdateHint()
			end
		end))
		Scope:Add(ReleaseHold, true)
		Scope:Add(Candidate.Destroying:Connect(function()
			Owner:Remove(Candidate)
		end))
		RefreshEligibility()
	end

	const function WatchMachine(Machine: Instance, Owner: any)
		if Machine.Name ~= "FuseMachine" or not Machine:IsA("Model") or Owner:Get(Machine) then
			return
		end
		const Scope = Janitor.new()
		Owner:Add(Scope, "Destroy", Machine)
		Scope:Add(Machine.DescendantAdded:Connect(function(Added: Instance)
			BindPrompt(Added, Scope)
		end))
		Scope:Add(Machine.DescendantRemoving:Connect(function(Removed: Instance)
			Scope:Remove(Removed)
		end))
		Scope:Add(Machine.Destroying:Connect(function()
			Owner:Remove(Machine)
		end))
		for _, Descendant: Instance in ipairs(Machine:GetDescendants()) do
			BindPrompt(Descendant, Scope)
		end
	end

	const function WatchPlate(Plate: Instance)
		if not string.match(Plate.Name, "^PlayerPlate%d+$") or cleanup:Get(Plate) then
			return
		end
		const Scope = Janitor.new()
		cleanup:Add(Scope, "Destroy", Plate)
		Scope:Add(Plate.ChildAdded:Connect(function(Child: Instance)
			WatchMachine(Child, Scope)
		end))
		Scope:Add(Plate.ChildRemoved:Connect(function(Removed: Instance)
			Scope:Remove(Removed)
		end))
		Scope:Add(Plate.Destroying:Connect(function()
			cleanup:Remove(Plate)
		end))
		for _, Child: Instance in ipairs(Plate:GetChildren()) do
			WatchMachine(Child, Scope)
		end
	end

	cleanup:Add(Workspace.ChildAdded:Connect(WatchPlate))
	cleanup:Add(Workspace.ChildRemoved:Connect(function(RemovedPlate: Instance)
		cleanup:Remove(RemovedPlate)
	end))
	for _, ChildPlate: Instance in ipairs(Workspace:GetChildren()) do
		WatchPlate(ChildPlate)
	end
end

return FuseMachinePromptsHelper
