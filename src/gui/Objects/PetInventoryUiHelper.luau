--!strict
--!native
--!optimize 2

-- Services --
const UserInputService = game:GetService("UserInputService") :: UserInputService

-- Configs --
export type HotbarUi = {
	Gui: ScreenGui,
	Bar: Frame,
	List: ScrollingFrame,
	Layout: UIListLayout,
	Warning: TextLabel,
	PremiumButton: TextButton,
	PremiumQuantity: TextLabel,
}

-- Tables --
const PetInventoryUiHelper = {}

-- Functions --

-- ============================================================================
-- 1. HOTBAR SCREEN & RESPONSIVE BAR LAYOUT
-- ============================================================================

--[=[
	Constructs PetInventoryGui, the bottom PetBar ScrollingFrame, Warning banner, and RainbowEgg slot button.
	@param playerGui Target PlayerGui container.
	@param cleanup Owning Janitor.
	@param premiumIconAsset Premium Rainbow Egg icon rbxassetid.
	@return HotbarUi references.
]=]
function PetInventoryUiHelper.createHotbarUi(
	playerGui: PlayerGui,
	cleanup: any,
	premiumIconAsset: string
): HotbarUi
	const Gui = Instance.new("ScreenGui")
	Gui.Name, Gui.ResetOnSpawn, Gui.DisplayOrder = "PetInventoryGui", false, 35
	Gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	Gui:SetAttribute("RusticControls", true)
	Gui.Parent = playerGui
	cleanup:Add(Gui)

	const Bar = Instance.new("Frame")
	Bar.Active, Bar.Name, Bar.Visible = true, "PetBar", false
	Bar.AnchorPoint, Bar.Position, Bar.Size = Vector2.new(0.5, 1), UDim2.new(0.5, 0, 1, -18), UDim2.new(0.84, 0, 0, 92)
	Bar.BackgroundTransparency, Bar.BorderSizePixel, Bar.Parent = 1, 0, Gui

	const BarConstraint = Instance.new("UISizeConstraint")
	BarConstraint.MaxSize, BarConstraint.Parent = Vector2.new(752, 92), Bar

	const List = Instance.new("ScrollingFrame")
	List.Name, List.Position, List.Size = "Pets", UDim2.fromOffset(8, 4), UDim2.new(1, -16, 0, 84)
	List.BackgroundTransparency, List.BorderSizePixel = 1, 0
	List.CanvasSize, List.AutomaticCanvasSize = UDim2.new(), Enum.AutomaticSize.X
	List.ScrollingDirection, List.ScrollBarThickness = Enum.ScrollingDirection.X, 4
	List.ScrollBarImageColor3, List.Parent = Color3.fromRGB(210, 210, 210), Bar

	const Padding = Instance.new("UIPadding")
	Padding.PaddingTop, Padding.PaddingBottom = UDim.new(0, 8), UDim.new(0, 8)
	Padding.PaddingLeft, Padding.PaddingRight = UDim.new(0, 8), UDim.new(0, 8)
	Padding.Parent = List

	const Layout = Instance.new("UIListLayout")
	Layout.FillDirection, Layout.SortOrder = Enum.FillDirection.Horizontal, Enum.SortOrder.LayoutOrder
	Layout.Padding, Layout.HorizontalAlignment = UDim.new(0, 8), Enum.HorizontalAlignment.Center
	Layout.Parent = List

	const Warning = Instance.new("TextLabel")
	Warning.Name, Warning.Visible, Warning.BackgroundTransparency = "Warning", false, 1
	Warning.AnchorPoint, Warning.Position, Warning.Size = Vector2.new(0.5, 0), UDim2.new(0.5, 0, 0, 66), UDim2.new(0.9, 0, 0, 94)
	Warning.FontFace = Font.fromName("BuilderSans", Enum.FontWeight.ExtraBold)
	Warning.TextSize, Warning.TextColor3 = 38, Color3.fromRGB(255, 247, 218)
	Warning.TextWrapped, Warning.TextScaled, Warning.Parent = true, true, Gui

	const WarningStroke = Instance.new("UIStroke")
	WarningStroke.Color, WarningStroke.Thickness, WarningStroke.Parent = Color3.fromRGB(35, 24, 18), 2, Warning

	const WarningTextLimit = Instance.new("UITextSizeConstraint")
	WarningTextLimit.MinTextSize, WarningTextLimit.MaxTextSize, WarningTextLimit.Parent = 19, 38, Warning

	const WarningSizeLimit = Instance.new("UISizeConstraint")
	WarningSizeLimit.MaxSize, WarningSizeLimit.Parent = Vector2.new(980, 94), Warning

	const PremiumButton = Instance.new("TextButton")
	PremiumButton.Name, PremiumButton.Text, PremiumButton.Visible = "RainbowEgg", "", false
	PremiumButton.Size, PremiumButton.LayoutOrder = UDim2.fromOffset(64, 64), -1
	PremiumButton.BackgroundTransparency, PremiumButton.BorderSizePixel = 0.45, 0
	PremiumButton.BackgroundColor3, PremiumButton.Parent = Color3.fromRGB(15, 15, 15), List

	const PremiumCorner = Instance.new("UICorner")
	PremiumCorner.CornerRadius, PremiumCorner.Parent = UDim.new(0, 8), PremiumButton

	const PremiumIcon = Instance.new("ImageLabel")
	PremiumIcon.Name, PremiumIcon.Image, PremiumIcon.ScaleType = "Icon", premiumIconAsset, Enum.ScaleType.Fit
	PremiumIcon.BackgroundTransparency = 1
	PremiumIcon.Size, PremiumIcon.Position, PremiumIcon.Parent = UDim2.fromScale(0.86, 0.86), UDim2.fromScale(0.07, 0.07), PremiumButton

	const PremiumNumber = Instance.new("TextLabel")
	PremiumNumber.Name, PremiumNumber.Text, PremiumNumber.BackgroundTransparency = "SlotNumber", "1", 1
	PremiumNumber.Position, PremiumNumber.Size = UDim2.fromOffset(5, 2), UDim2.fromOffset(24, 18)
	PremiumNumber.FontFace = Font.fromName("BuilderSans", Enum.FontWeight.Bold)
	PremiumNumber.TextSize, PremiumNumber.TextColor3, PremiumNumber.ZIndex, PremiumNumber.Parent = 14, Color3.new(1, 1, 1), 3, PremiumButton

	const PremiumQuantity = PremiumNumber:Clone()
	PremiumQuantity.Name, PremiumQuantity.AnchorPoint = "Quantity", Vector2.new(1, 1)
	PremiumQuantity.Position, PremiumQuantity.Size = UDim2.new(1, -4, 1, -3), UDim2.fromOffset(56, 22)
	PremiumQuantity.FontFace = Font.fromName("BuilderSans", Enum.FontWeight.ExtraBold)
	PremiumQuantity.TextSize, PremiumQuantity.TextXAlignment, PremiumQuantity.Parent = 18, Enum.TextXAlignment.Right, PremiumButton

	const QuantityOutline = Instance.new("UIStroke")
	QuantityOutline.Color, QuantityOutline.Thickness, QuantityOutline.Parent = Color3.new(), 1.5, PremiumQuantity

	return {
		Gui = Gui,
		Bar = Bar,
		List = List,
		Layout = Layout,
		Warning = Warning,
		PremiumButton = PremiumButton,
		PremiumQuantity = PremiumQuantity,
	}
end

--[=[
	Updates responsive bottom offset and touch width for the PetBar container.
	@param ui HotbarUi references.
]=]
function PetInventoryUiHelper.layoutBar(ui: HotbarUi)
	const Available = ui.Gui.AbsoluteSize
	const IsCompact = math.min(Available.X, Available.Y) < 650 or UserInputService.TouchEnabled
	const BottomOffset = if IsCompact then (if Available.X >= 472 then -40 else -80) else -18
	ui.Bar.Position = UDim2.new(0.5, 0, 1, BottomOffset)
	ui.Bar.Size = if UserInputService.PreferredInput == Enum.PreferredInput.Touch
		then UDim2.fromOffset(math.min(752, Available.X * 0.44), 92)
		else UDim2.new(0.84, 0, 0, 92)
end

return PetInventoryUiHelper
