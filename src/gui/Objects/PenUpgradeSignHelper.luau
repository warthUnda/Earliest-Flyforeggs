--!strict
--!native
--!optimize 2

-- Services --
const GuiService = game:GetService("GuiService") :: GuiService
const UserInputService = game:GetService("UserInputService") :: UserInputService

-- Configs --
export type SignBinding = {
	gui: SurfaceGui,
	button: TextButton,
	lockButton: TextButton,
	lockIcon: ImageLabel,
	titleLabel: TextLabel,
	levelLabel: TextLabel,
	capacityLabel: TextLabel?,
	costLabel: TextLabel,
	part: BasePart,
	source: SurfaceGui,
	sourceEnabled: boolean,
	connections: { RBXScriptConnection },
}

const LOCK_GRADIENT = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(165, 180, 205))

-- Tables --
const PenUpgradeSignHelper = {}

-- Functions --

-- ============================================================================
-- 1. MODAL INPUT GATING & SURFACE GUI CLONING
-- ============================================================================

--[=[
	Checks whether an active modal ScreenGui, core menu, or controller cursor blocks 3D SurfaceGui clicks.
	@param playerGui Target PlayerGui container.
	@return True when SurfaceGui sign actions must be ignored.
]=]
function PenUpgradeSignHelper.isInputBlocked(playerGui: PlayerGui): boolean
	if
		GuiService.MenuIsOpen
		or UserInputService:GetFocusedTextBox() ~= nil
		or playerGui:GetAttribute("ControllerUiActive") == true
	then
		return true
	end

	for _, Screen: Instance in ipairs(playerGui:GetChildren()) do
		if not Screen:IsA("ScreenGui") or not Screen.Enabled or Screen.Name == "GuiScripts" then
			continue
		end
		if Screen.Name == "StationBrowserGui" or Screen.Name == "StationOverviewGui" then
			const PanelName = if Screen.Name == "StationBrowserGui" then "Browser" else "Drawer"
			const Panel = Screen:FindFirstChild(PanelName)
			if Panel and Panel:IsA("GuiObject") and Panel.Visible then
				return true
			end
		elseif
			Screen.Name == "FuseMachineGui"
			or Screen.Name == "RunResultsGui"
			or (Screen:GetAttribute("Rustic") == true and Screen.Name ~= "GameUiNavigation")
		then
			return true
		end
	end

	return false
end

--[=[
	Disconnects a bound pen sign SurfaceGui, restores the world template SurfaceGui, and destroys the PlayerGui clone.
	@param bindings Active Model-to-SignBinding map.
	@param sign UpgradeSign Model being released.
]=]
function PenUpgradeSignHelper.releaseBinding(bindings: { [Model]: SignBinding }, sign: Model)
	const Binding = bindings[sign]
	if not Binding then
		return
	end
	bindings[sign] = nil

	if GuiService.SelectedObject == Binding.button or GuiService.SelectedObject == Binding.lockButton then
		GuiService.SelectedObject = nil
	end
	for _, Connection: RBXScriptConnection in ipairs(Binding.connections) do
		Connection:Disconnect()
	end
	if Binding.source.Parent then
		Binding.source.Enabled = Binding.sourceEnabled
	end
	Binding.gui:Destroy()
end

--[=[
	Clones a world DisplayPart SurfaceGui into PlayerGui and attaches the PenLockButton control.
	@param playerGui Owning PlayerGui.
	@param plate Owning PlayerPlate1..6 Instance.
	@param part DisplayPart BasePart adornee.
	@param source Original world SurfaceGui.
	@return Initialized SignBinding record or nil if required labels are absent.
]=]
function PenUpgradeSignHelper.createSignBinding(
	playerGui: PlayerGui,
	plate: Instance,
	part: BasePart,
	source: SurfaceGui
): SignBinding?
	if
		not source:FindFirstChild("Title", true)
		or not source:FindFirstChild("Level", true)
		or not source:FindFirstChild("UpgradeButton", true)
		or not source:FindFirstChild("Cost", true)
	then
		return nil
	end

	const Gui = source:Clone()
	Gui.Name = plate.Name .. "PenUpgradeSign"
	Gui.Adornee = part
	Gui.Face = Enum.NormalId.Front
	Gui.AlwaysOnTop = false
	Gui.LightInfluence = 0
	Gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	Gui.CanvasSize = Vector2.new(900, 450)
	Gui.ResetOnSpawn = false
	Gui.Enabled = false
	Gui.Active = true
	Gui.Parent = playerGui

	const SourceEnabled = source.Enabled
	source.Enabled = false

	const TitleLabel = Gui:FindFirstChild("Title", true) :: TextLabel
	const LevelLabel = Gui:FindFirstChild("Level", true) :: TextLabel
	const CapacityNode = Gui:FindFirstChild("Capacity", true)
	const CapacityLabel: TextLabel? = if CapacityNode and CapacityNode:IsA("TextLabel") then CapacityNode else nil
	const UpgradeButton = Gui:FindFirstChild("UpgradeButton", true) :: TextButton
	const CostLabel = Gui:FindFirstChild("Cost", true) :: TextLabel

	const LockButton = Instance.new("TextButton")
	LockButton.Name = "PenLockButton"
	LockButton.Text = ""
	LockButton.AnchorPoint = Vector2.new(1, 0)
	LockButton.Position = UDim2.fromScale(0.945, 0.065)
	LockButton.Size = UDim2.fromOffset(80, 80)
	LockButton.BorderSizePixel = 0
	LockButton.ZIndex = 5
	LockButton.Parent = TitleLabel.Parent

	const Border = Instance.new("UIStroke")
	Border.Color = Color3.fromRGB(9, 15, 28)
	Border.Thickness = 4
	Border.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	Border.Parent = LockButton

	const Gradient = Instance.new("UIGradient")
	Gradient.Color = LOCK_GRADIENT
	Gradient.Rotation = 90
	Gradient.Parent = LockButton

	const LockIcon = Instance.new("ImageLabel")
	LockIcon.Name = "LockIcon"
	LockIcon.BackgroundTransparency = 1
	LockIcon.ScaleType = Enum.ScaleType.Fit
	LockIcon.Position = UDim2.fromOffset(5, 5)
	LockIcon.Size = UDim2.new(1, -10, 1, -10)
	LockIcon.ZIndex = 6
	LockIcon.Parent = LockButton

	UpgradeButton.NextSelectionUp = LockButton
	LockButton.NextSelectionDown = UpgradeButton

	return {
		gui = Gui,
		button = UpgradeButton,
		lockButton = LockButton,
		lockIcon = LockIcon,
		titleLabel = TitleLabel,
		levelLabel = LevelLabel,
		capacityLabel = CapacityLabel,
		costLabel = CostLabel,
		part = part,
		source = source,
		sourceEnabled = SourceEnabled,
		connections = {},
	}
end

return PenUpgradeSignHelper
