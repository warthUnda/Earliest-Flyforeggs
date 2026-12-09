--!strict
--!native
--!optimize 2

-- Configs --
export type SlideStartUi = {
	Gui: ScreenGui,
	CenterButton: TextButton,
	CenterScale: UIScale,
	CenterText: TextLabel,
	AutomaticLabel: TextLabel,
	InputText: TextLabel,
	InputImage: ImageLabel,
}

const RIM_TRANSPARENCIES = table.freeze({ 0.25, 0.45, 0.8 })
const GOLD_GRADIENT = ColorSequence.new(Color3.fromRGB(255, 225, 125), Color3.fromRGB(239, 158, 57))

-- Tables --
const SlideStartUiHelper = {}

-- Local Functions --
const function CreateStyledLabel(Parent: Instance, Name: string, MaxTextSize: number): TextLabel
	const Text = Instance.new("TextLabel")
	Text.Name = Name
	Text.BackgroundTransparency = 1
	Text.FontFace = Font.fromName("BuilderSans", Enum.FontWeight.ExtraBold)
	Text.TextSize = MaxTextSize
	Text.TextColor3 = Color3.fromRGB(255, 247, 218)
	Text.TextWrapped = true
	Text.TextScaled = true
	Text.BorderSizePixel = 0

	const Stroke = Instance.new("UIStroke")
	Stroke.Color = Color3.fromRGB(35, 24, 18)
	Stroke.Thickness = 2
	Stroke.Parent = Text

	const Constraint = Instance.new("UITextSizeConstraint")
	Constraint.MinTextSize = 19
	Constraint.MaxTextSize = MaxTextSize
	Constraint.Parent = Text

	Text.Parent = Parent
	return Text
end

-- Functions --

-- ============================================================================
-- 1. SLIDE START BUTTON CONSTRUCTION
-- ============================================================================

--[=[
	Constructs SlideStartGui and its centered gold Start Sliding button with keyboard/touch/gamepad keycaps.
	@param playerGui Target PlayerGui container.
	@param cleanup Owning Janitor.
	@return SlideStartUi references.
]=]
function SlideStartUiHelper.createUi(playerGui: PlayerGui, cleanup: any): SlideStartUi
	const Gui = Instance.new("ScreenGui")
	Gui.Name = "SlideStartGui"
	Gui.ResetOnSpawn = false
	Gui.DisplayOrder = 90
	Gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	Gui.Parent = playerGui
	cleanup:Add(Gui)

	const CenterButton = Instance.new("TextButton")
	CenterButton.Name = "Slide"
	CenterButton.Text = ""
	CenterButton.AnchorPoint = Vector2.new(0.5, 0.5)
	CenterButton.Position = UDim2.fromScale(0.5, 0.5)
	CenterButton.Size = UDim2.fromOffset(330, 86)
	CenterButton.BackgroundColor3 = Color3.new(1, 1, 1)
	CenterButton.BorderSizePixel = 0
	CenterButton.Visible = false
	CenterButton.AutoButtonColor = false
	CenterButton.Parent = Gui

	const CenterStroke = Instance.new("UIStroke")
	CenterStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	CenterStroke.Color = Color3.fromRGB(47, 30, 18)
	CenterStroke.Thickness = 3
	CenterStroke.Parent = CenterButton

	const CenterGradient = Instance.new("UIGradient")
	CenterGradient.Color = GOLD_GRADIENT
	CenterGradient.Rotation = 90
	CenterGradient.Parent = CenterButton

	const Bevel = Instance.new("Frame")
	Bevel.Name = "Bevel"
	Bevel.BorderSizePixel = 0
	Bevel.BackgroundColor3 = Color3.fromRGB(126, 75, 31)
	Bevel.Position = UDim2.fromScale(0, 1)
	Bevel.Size = UDim2.new(1, 0, 0, 6)
	Bevel.Parent = CenterButton

	const Pattern = Instance.new("ImageLabel")
	Pattern.Name = "Checkerboard"
	Pattern.BackgroundTransparency = 1
	Pattern.Image = "rbxassetid://385956923"
	Pattern.Size = UDim2.fromScale(1, 1)
	Pattern.ScaleType = Enum.ScaleType.Tile
	Pattern.TileSize = UDim2.fromOffset(19, 19)
	Pattern.ImageColor3 = Color3.new(0, 0, 0)
	Pattern.Parent = CenterButton

	const PatternFade = Instance.new("UIGradient")
	PatternFade.Rotation = 90
	PatternFade.Transparency = NumberSequence.new(0.94, 0.84)
	PatternFade.Parent = Pattern

	for Index, TransparencyValue: number in ipairs(RIM_TRANSPARENCIES) do
		const Rim = Instance.new("Frame")
		Rim.Name = `InnerHighlight{Index}`
		Rim.BackgroundTransparency = 1
		Rim.AnchorPoint = Vector2.new(0.5, 0.5)
		Rim.Position = UDim2.fromScale(0.5, 0.5)
		Rim.Size = UDim2.new(1, -Index * 2, 1, -Index * 2)
		Rim.Parent = CenterButton

		const RimStroke = Instance.new("UIStroke")
		RimStroke.Color = Color3.new(1, 1, 1)
		RimStroke.Thickness = 1
		RimStroke.Transparency = TransparencyValue
		RimStroke.Parent = Rim
	end

	const CenterText = CreateStyledLabel(CenterButton, "Caption", 32)
	CenterText.Position = UDim2.fromOffset(88, 15)
	CenterText.Size = UDim2.new(1, -103, 0, 56)
	CenterText.ZIndex = 3

	const AutomaticLabel = CreateStyledLabel(CenterButton, "Automatic", 18)
	AutomaticLabel.Text = "Auto-starts in 5 seconds"
	AutomaticLabel.Position = UDim2.new(0, 0, 1, 16)
	AutomaticLabel.Size = UDim2.new(1, 0, 0, 26)
	const AutomaticLimit = AutomaticLabel:FindFirstChildOfClass("UITextSizeConstraint")
	if AutomaticLimit then
		AutomaticLimit.MinTextSize = 14
	end

	const KeyBackground = Instance.new("Frame")
	KeyBackground.Name = "KeyBackground"
	KeyBackground.BackgroundColor3 = Color3.fromRGB(255, 247, 218)
	KeyBackground.BorderSizePixel = 0
	KeyBackground.Position = UDim2.fromOffset(17, 16)
	KeyBackground.Size = UDim2.fromOffset(54, 54)
	KeyBackground.ZIndex = 2
	KeyBackground.Parent = CenterButton

	const KeyCorner = Instance.new("UICorner")
	KeyCorner.CornerRadius = UDim.new(0, 6)
	KeyCorner.Parent = KeyBackground

	const KeyBorder = Instance.new("UIStroke")
	KeyBorder.Color = Color3.fromRGB(98, 67, 41)
	KeyBorder.Thickness = 2
	KeyBorder.Parent = KeyBackground

	const InputText = CreateStyledLabel(CenterButton, "Key", 34)
	InputText.Position = UDim2.fromOffset(21, 19)
	InputText.Size = UDim2.fromOffset(46, 46)
	InputText.ZIndex = 3
	InputText.TextColor3 = Color3.fromRGB(98, 67, 41)
	const InputStroke = InputText:FindFirstChildOfClass("UIStroke")
	if InputStroke then
		InputStroke.Thickness = 1
	end

	const InputImage = Instance.new("ImageLabel")
	InputImage.Name = "GamepadKey"
	InputImage.BackgroundTransparency = 1
	InputImage.ScaleType = Enum.ScaleType.Fit
	InputImage.Position = InputText.Position
	InputImage.Size = InputText.Size
	InputImage.ZIndex = 3
	InputImage.ImageColor3 = Color3.fromRGB(47, 30, 18)
	InputImage.Parent = CenterButton

	const CenterScale = Instance.new("UIScale")
	CenterScale.Parent = CenterButton

	return {
		Gui = Gui,
		CenterButton = CenterButton,
		CenterScale = CenterScale,
		CenterText = CenterText,
		AutomaticLabel = AutomaticLabel,
		InputText = InputText,
		InputImage = InputImage,
	}
end

return SlideStartUiHelper
