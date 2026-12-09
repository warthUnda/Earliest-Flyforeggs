--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const UserInputService = game:GetService("UserInputService") :: UserInputService

-- Libraries --
const BoosterCatalog = require(ReplicatedStorage.Shared.Utilities.Flight.Core.BoosterCatalog)
const RusticAssets = require(ReplicatedStorage.Shared.Utilities.UI.Core.RusticAssets)

-- Configs --
export type GaugeView = {
	gui: ScreenGui,
	fuelNeedle: ImageLabel,
	gaugeScale: UIScale,
	reminder: Frame,
	hintAction: TextLabel,
	hintControl: TextLabel,
	hintIcon: ImageLabel,
}

-- Local Functions --
const function CreateCaption(Parent: Instance, Name: string, Order: number): TextLabel
	const Label = Instance.new("TextLabel")
	Label.Name, Label.LayoutOrder, Label.BackgroundTransparency = Name, Order, 1
	Label.Font, Label.TextColor3 = Enum.Font.FredokaOne, Color3.fromRGB(255, 240, 180)
	Label.AutomaticSize, Label.Size, Label.Parent = Enum.AutomaticSize.X, UDim2.fromOffset(0, 44), Parent
	return Label
end

-- Tables --
const BoosterInputHelper = {}

-- Functions --
-- ============================================================================
-- 1. BOOSTER FUEL GAUGE & ONBOARDING REMINDER UI
-- ============================================================================

--[=[
	Builds the BoosterFuel ScreenGui containing the FirstBoostReminder banner and analog FuelGauge.
	@param BoosterEntry BoosterCatalog.Entry -- Active booster catalog entry.
	@return GaugeView -- Constructed UI references.
]=]
function BoosterInputHelper.CreateGaugeView(BoosterEntry: BoosterCatalog.Entry): GaugeView
	const Gui = Instance.new("ScreenGui")
	Gui.Name, Gui.ResetOnSpawn, Gui.DisplayOrder = "BoosterFuel", false, 40
	Gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets

	const HintFrame = Instance.new("Frame")
	HintFrame.Name = "FirstBoostReminder"
	HintFrame.AnchorPoint, HintFrame.Position = Vector2.new(0.5, 0), UDim2.new(0.5, 0, 0, 14)
	HintFrame.Size = UDim2.new(0.94, 0, 0, 52)
	HintFrame.BackgroundColor3, HintFrame.BackgroundTransparency = Color3.fromRGB(27, 35, 52), 0.12
	HintFrame.Visible, HintFrame.Parent = false, Gui

	const HintLimit = Instance.new("UISizeConstraint")
	HintLimit.MaxSize, HintLimit.Parent = Vector2.new(900, 52), HintFrame

	const Corner = Instance.new("UICorner")
	Corner.CornerRadius, Corner.Parent = UDim.new(0, 12), HintFrame

	const Outline = Instance.new("UIStroke")
	Outline.Color, Outline.Thickness, Outline.Parent = Color3.fromRGB(255, 222, 100), 2, HintFrame

	const Layout = Instance.new("UIListLayout")
	Layout.FillDirection = Enum.FillDirection.Horizontal
	Layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	Layout.VerticalAlignment = Enum.VerticalAlignment.Center
	Layout.SortOrder, Layout.Padding, Layout.Parent = Enum.SortOrder.LayoutOrder, UDim.new(0, 8), HintFrame

	const ActionLabel = CreateCaption(HintFrame, "Action", 1)
	const ControlLabel = CreateCaption(HintFrame, "Control", 3)

	const ButtonIcon = Instance.new("ImageLabel")
	ButtonIcon.Name, ButtonIcon.LayoutOrder, ButtonIcon.BackgroundTransparency = "ControllerButton", 2, 1
	ButtonIcon.ScaleType, ButtonIcon.Parent = Enum.ScaleType.Fit, HintFrame

	const Panel = Instance.new("Frame")
	Panel.Name, Panel.AnchorPoint = "FuelGauge", Vector2.new(0.5, 1)
	Panel.Position, Panel.Size = UDim2.new(0.5, 0, 1, -16), UDim2.fromOffset(256, 176)
	Panel.BackgroundTransparency, Panel.BorderSizePixel = 1, 0
	Panel.Parent = Gui

	const Scale = Instance.new("UIScale")
	Scale.Parent = Panel

	const Artwork = RusticAssets.FuelGauges[BoosterEntry.GaugeStyle]
	const Face = Instance.new("ImageLabel")
	Face.Name, Face.Image = "Face", Artwork.Dial
	Face.Size, Face.BackgroundTransparency = UDim2.fromScale(1, 1), 1
	Face.Parent = Panel

	const Needle = Instance.new("ImageLabel")
	Needle.Name, Needle.Image = "Needle", Artwork.Needle
	Needle.AnchorPoint, Needle.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 126 / 176)
	Needle.Size = UDim2.fromOffset(256, 256)
	Needle.BackgroundTransparency, Needle.ZIndex = 1, 2
	Needle.Parent = Panel

	return {
		gui = Gui,
		fuelNeedle = Needle,
		gaugeScale = Scale,
		reminder = HintFrame,
		hintAction = ActionLabel,
		hintControl = ControlLabel,
		hintIcon = ButtonIcon,
	}
end

--[=[
	Refreshes the first-boost reminder prompt copy and controller glyph for the active input mode.
	@param View GaugeView? -- Active gauge UI view, if mounted.
	@param Session Folder? -- Active GlideSession folder.
	@param JumpButton GuiButton? -- TouchGui JumpButton reference.
	@param FallbackButton GuiButton? -- ContextActionService fallback boost button.
]=]
function BoosterInputHelper.UpdateHint(
	View: GaugeView?,
	Session: Folder?,
	JumpButton: GuiButton?,
	FallbackButton: GuiButton?
)
	if not View then
		return
	end

	const Preference = UserInputService.PreferredInput
	const IsGamepad = Preference == Enum.PreferredInput.Gamepad or Preference == Enum.PreferredInput.MicroGamepad
	const ButtonImage = if IsGamepad then UserInputService:GetImageForKeyCode(Enum.KeyCode.ButtonR2) else ""
	View.hintIcon.Image, View.hintIcon.Visible = ButtonImage, ButtonImage ~= ""
	View.hintAction.Text = if Session and Session:GetAttribute("BoosterGroup") == "Oneshot" then "Press" else "Hold"

	if IsGamepad then
		View.hintControl.Text = if ButtonImage ~= ""
			then "to boost!"
			else UserInputService:GetStringForKeyCode(Enum.KeyCode.ButtonR2) .. " to boost!"
	elseif Preference == Enum.PreferredInput.Touch then
		const UsesJump = JumpButton ~= nil and (not FallbackButton or not FallbackButton.Visible)
		View.hintControl.Text = if UsesJump then "the jump button to boost!" else "the Boost button to boost!"
	else
		View.hintControl.Text = "Space / Left Mouse Button to boost!"
	end

	const FontSize = math.clamp(View.gui.AbsoluteSize.X / 35, 16, 28)
	View.hintAction.TextSize, View.hintControl.TextSize = FontSize, FontSize
	View.hintIcon.Size = UDim2.fromOffset(FontSize + 8, FontSize + 8)
end

return BoosterInputHelper
