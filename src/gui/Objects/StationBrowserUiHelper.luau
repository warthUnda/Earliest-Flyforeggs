--!strict
--!native
--!optimize 2

-- Services --
const TweenService = game:GetService("TweenService") :: TweenService
const UserInputService = game:GetService("UserInputService") :: UserInputService

-- Libraries --
const StationBrowserNoticeHelper = require(script.Parent:WaitForChild("StationBrowserNoticeHelper"))

-- Configs --
export type NoticeController = StationBrowserNoticeHelper.NoticeController

export type BrowserUi = {
	Gui: ScreenGui,
	View: Frame,
	Title: TextLabel,
	Rail: Frame,
	Scale: UIScale,
	OwnerText: TextLabel,
	LeftButton: TextButton,
	EnterButton: TextButton,
	RightButton: TextButton,
	BackButton: TextButton,
	CancelButton: TextButton,
	Notice: TextLabel,
	NoticeStroke: UIStroke,
	NoticeScale: UIScale,
	NoticeGradient: UIGradient,
}

const PANEL_GRADIENT = ColorSequence.new(Color3.fromRGB(255, 239, 194), Color3.fromRGB(226, 204, 154))
const RED_FACE_GRADIENT = ColorSequence.new(Color3.fromRGB(255, 116, 93), Color3.fromRGB(210, 54, 46))
const GOLD_FACE_GRADIENT = ColorSequence.new(Color3.fromRGB(255, 231, 144), Color3.fromRGB(238, 157, 55))
const APEX_NOTICE_GRADIENT = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 215, 83)),
	ColorSequenceKeypoint.new(0.55, Color3.fromRGB(255, 250, 219)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(109, 231, 255)),
})

-- Tables --
const StationBrowserUiHelper = {
	createNoticeController = StationBrowserNoticeHelper.createNoticeController,
}

-- Local Functions --
const function CreateLabel(Parent: Instance, Name: string, TextSize: number): TextLabel
	const Text = Instance.new("TextLabel")
	Text.Name, Text.BackgroundTransparency, Text.BorderSizePixel = Name, 1, 0
	Text.FontFace = Font.fromName("BuilderSans", Enum.FontWeight.ExtraBold)
	Text.TextSize, Text.TextColor3, Text.TextWrapped = TextSize, Color3.fromRGB(255, 247, 218), true

	const Stroke = Instance.new("UIStroke")
	Stroke.Color, Stroke.Thickness, Stroke.Parent = Color3.fromRGB(47, 30, 18), 2.5, Text

	Text.Parent = Parent
	return Text
end

const function CreateBrowserButton(
	Lifetime: any,
	Parent: Instance,
	Name: string,
	CaptionText: string,
	Position: UDim2,
	SizeVec: Vector2,
	IsRed: boolean?
): TextButton
	const Action = Instance.new("TextButton")
	Action.Name, Action.Text = Name, ""
	Action.AnchorPoint, Action.Position, Action.Size = Vector2.new(0.5, 0.5), Position, UDim2.fromOffset(SizeVec.X, SizeVec.Y)
	Action.BackgroundColor3 = if IsRed then Color3.fromRGB(116, 35, 29) else Color3.fromRGB(126, 75, 31)
	Action.BorderSizePixel, Action.AutoButtonColor, Action.Parent = 0, false, Parent

	const Corner = Instance.new("UICorner")
	Corner.CornerRadius, Corner.Parent = UDim.new(0, 6), Action

	const Stroke = Instance.new("UIStroke")
	Stroke.ApplyStrokeMode, Stroke.Color, Stroke.Thickness, Stroke.Parent =
		Enum.ApplyStrokeMode.Border, Color3.fromRGB(47, 30, 18), 2.5, Action

	const Face = Instance.new("Frame")
	Face.Name, Face.Size = "Face", UDim2.new(1, 0, 1, -6)
	Face.BackgroundColor3, Face.BorderSizePixel, Face.Parent = Color3.new(1, 1, 1), 0, Action

	const FaceCorner = Instance.new("UICorner")
	FaceCorner.CornerRadius, FaceCorner.Parent = UDim.new(0, 6), Face

	const Gradient = Instance.new("UIGradient")
	Gradient.Color, Gradient.Rotation, Gradient.Parent = if IsRed then RED_FACE_GRADIENT else GOLD_FACE_GRADIENT, 90, Face

	const Highlight = Instance.new("Frame")
	Highlight.Name, Highlight.BackgroundTransparency, Highlight.BorderSizePixel = "InnerHighlight", 1, 0
	Highlight.Position, Highlight.Size, Highlight.Parent = UDim2.fromOffset(3, 3), UDim2.new(1, -6, 1, -6), Face

	const HighlightCorner = Instance.new("UICorner")
	HighlightCorner.CornerRadius, HighlightCorner.Parent = UDim.new(0, 4), Highlight

	const HighlightStroke = Instance.new("UIStroke")
	HighlightStroke.Color = if IsRed then Color3.fromRGB(255, 197, 176) else Color3.fromRGB(255, 244, 191)
	HighlightStroke.Thickness, HighlightStroke.Transparency, HighlightStroke.Parent = 1, 0.3, Highlight

	const Caption = CreateLabel(Face, "Caption", if SizeVec.X < 90 then 40 else 28)
	Caption.Text, Caption.Size = CaptionText, UDim2.fromScale(1, 1)

	const InteractionScale = Instance.new("UIScale")
	InteractionScale.Parent = Action

	local IsHovered, IsPressed = false, false
	const function AnimateButton()
		const TargetScale = if IsPressed then 0.97 elseif IsHovered then 1.035 else 1
		const Tween = TweenService:Create(InteractionScale, TweenInfo.new(0.12), { Scale = TargetScale })
		Lifetime:Add(Tween, "Cancel", Action)
		Tween:Play()
	end
	const function SetHover(Hovered: boolean)
		IsHovered, IsPressed = Hovered, false
		AnimateButton()
	end

	Lifetime:Add(Action.MouseEnter:Connect(function()
		SetHover(true)
	end))
	Lifetime:Add(Action.MouseLeave:Connect(function()
		SetHover(false)
	end))
	Lifetime:Add(Action.SelectionGained:Connect(function()
		SetHover(true)
	end))
	Lifetime:Add(Action.SelectionLost:Connect(function()
		SetHover(false)
	end))
	Lifetime:Add(Action.InputBegan:Connect(function(Input: InputObject)
		if Input.UserInputType == Enum.UserInputType.MouseButton1 or Input.UserInputType == Enum.UserInputType.Touch or Input.KeyCode == Enum.KeyCode.ButtonA then
			IsPressed = true
			AnimateButton()
		end
	end))
	Lifetime:Add(Action.InputEnded:Connect(function(Input: InputObject)
		if Input.UserInputType == Enum.UserInputType.MouseButton1 or Input.UserInputType == Enum.UserInputType.Touch or Input.KeyCode == Enum.KeyCode.ButtonA then
			IsPressed = false
			AnimateButton()
		end
	end))

	return Action
end

-- Functions --

-- ============================================================================
-- 1. STATION BROWSER CONTROLS & RESPONSIVE RAIL
-- ============================================================================

--[=[
	Constructs StationBrowserGui, its bottom base-navigation rail, and the top server announcement Notice banner.
	@param playerGui Target PlayerGui container.
	@param lifetime Owning Janitor.
	@return BrowserUi references.
]=]
function StationBrowserUiHelper.createBrowserUi(playerGui: PlayerGui, lifetime: any): BrowserUi
	const Gui = Instance.new("ScreenGui")
	Gui.Name, Gui.ResetOnSpawn, Gui.DisplayOrder = "StationBrowserGui", false, 95
	Gui.ScreenInsets, Gui.ZIndexBehavior = Enum.ScreenInsets.CoreUISafeInsets, Enum.ZIndexBehavior.Sibling
	Gui.Parent = playerGui
	lifetime:Add(Gui)

	const View = Instance.new("Frame")
	View.Active, View.Name, View.Visible = true, "Browser", false
	View.BackgroundTransparency, View.Size, View.Parent = 1, UDim2.fromScale(1, 1), Gui

	const Title = CreateLabel(View, "Title", 32)
	Title.Text, Title.AnchorPoint = "Choose a base to visit", Vector2.new(0.5, 0)
	Title.Position, Title.Size = UDim2.new(0.5, 0, 0, 55), UDim2.new(0.9, 0, 0, 48)

	const Rail = Instance.new("Frame")
	Rail.Name, Rail.AnchorPoint = "Navigation", Vector2.new(0.5, 1)
	Rail.Position, Rail.Size = UDim2.new(0.5, 0, 1, -30), UDim2.fromOffset(540, 138)
	Rail.BackgroundColor3, Rail.BorderSizePixel, Rail.Parent = Color3.fromRGB(113, 71, 40), 0, View

	const RailCorner = Instance.new("UICorner")
	RailCorner.CornerRadius, RailCorner.Parent = UDim.new(0, 12), Rail

	const RailBorder = Instance.new("UIStroke")
	RailBorder.Color, RailBorder.Thickness, RailBorder.Parent = Color3.fromRGB(66, 43, 26), 3, Rail

	const Panel = Instance.new("Frame")
	Panel.Name, Panel.Position, Panel.Size = "Inset", UDim2.fromOffset(4, 4), UDim2.new(1, -8, 1, -14)
	Panel.BackgroundColor3, Panel.BorderSizePixel, Panel.Parent = Color3.new(1, 1, 1), 0, Rail

	const PanelCorner = Instance.new("UICorner")
	PanelCorner.CornerRadius, PanelCorner.Parent = UDim.new(0, 9), Panel

	const PanelGradient = Instance.new("UIGradient")
	PanelGradient.Color, PanelGradient.Rotation, PanelGradient.Parent = PANEL_GRADIENT, 90, Panel

	const PanelHighlight = Instance.new("UIStroke")
	PanelHighlight.Color, PanelHighlight.Thickness, PanelHighlight.Parent = Color3.fromRGB(255, 247, 218), 1, Panel

	const Scale = Instance.new("UIScale")
	Scale.Parent = Rail

	const OwnerText = CreateLabel(Rail, "Owner", 22)
	OwnerText.TextColor3 = Color3.fromRGB(98, 67, 41)
	OwnerText.Position, OwnerText.Size = UDim2.fromOffset(20, 13), UDim2.fromOffset(500, 30)
	const OwnerStroke = OwnerText:FindFirstChildOfClass("UIStroke")
	if OwnerStroke then
		OwnerStroke.Thickness = 0
	end

	const LeftButton = CreateBrowserButton(lifetime, Rail, "Previous", "‹", UDim2.fromOffset(55, 85), Vector2.new(74, 54), false)
	const EnterButton = CreateBrowserButton(lifetime, Rail, "Enter", "Enter", UDim2.fromOffset(270, 85), Vector2.new(316, 54), false)
	const RightButton = CreateBrowserButton(lifetime, Rail, "Next", "›", UDim2.fromOffset(485, 85), Vector2.new(74, 54), false)
	const BackButton = CreateBrowserButton(lifetime, Rail, "BackToBase", "Back to Base", UDim2.fromOffset(270, -55), Vector2.new(276, 54), true)
	const CancelButton = CreateBrowserButton(lifetime, View, "Close", "×", UDim2.new(1, -46, 0, 44), Vector2.new(48, 48), true)

	LeftButton.NextSelectionRight, EnterButton.NextSelectionLeft = EnterButton, LeftButton
	EnterButton.NextSelectionRight, RightButton.NextSelectionLeft = RightButton, EnterButton
	EnterButton.NextSelectionUp, BackButton.NextSelectionDown = BackButton, EnterButton
	LeftButton.NextSelectionUp, RightButton.NextSelectionUp = BackButton, BackButton
	BackButton.NextSelectionUp, CancelButton.NextSelectionDown = CancelButton, BackButton

	const Notice = CreateLabel(Gui, "Notice", 30)
	Notice.AnchorPoint, Notice.Visible = Vector2.new(0.5, 0), false
	Notice.Position, Notice.Size = UDim2.new(0.5, 0, 0, 110), UDim2.new(0.9, 0, 0, 70)

	const NoticeStroke = Notice:FindFirstChildOfClass("UIStroke") :: UIStroke
	const NoticeScale = Instance.new("UIScale")
	NoticeScale.Name, NoticeScale.Parent = "AnnouncementScale", Notice

	const NoticeGradient = Instance.new("UIGradient")
	NoticeGradient.Color, NoticeGradient.Enabled, NoticeGradient.Parent = APEX_NOTICE_GRADIENT, false, Notice

	const NoticeTextLimit = Instance.new("UITextSizeConstraint")
	NoticeTextLimit.MinTextSize, NoticeTextLimit.MaxTextSize, NoticeTextLimit.Parent = 22, 44, Notice

	return {
		Gui = Gui,
		View = View,
		Title = Title,
		Rail = Rail,
		Scale = Scale,
		OwnerText = OwnerText,
		LeftButton = LeftButton,
		EnterButton = EnterButton,
		RightButton = RightButton,
		BackButton = BackButton,
		CancelButton = CancelButton,
		Notice = Notice,
		NoticeStroke = NoticeStroke,
		NoticeScale = NoticeScale,
		NoticeGradient = NoticeGradient,
	}
end

--[=[
	Resizes the StationBrowserGui bottom navigation rail and top title for compact or desktop viewports.
	@param ui BrowserUi references.
]=]
function StationBrowserUiHelper.resizeRail(ui: BrowserUi)
	const GuiSize = ui.Gui.AbsoluteSize
	const IsCompact = math.min(GuiSize.X, GuiSize.Y) < 650
	const MinDesktopScale = if UserInputService.TouchEnabled then 1 else 0.52
	ui.Scale.Scale = if IsCompact then 1 else math.clamp(math.min(GuiSize.X / 1050, GuiSize.Y / 620), MinDesktopScale, 1.18)

	const RailWidth = if IsCompact then math.min(540, GuiSize.X - 24) else 540
	ui.Rail.Size = UDim2.fromOffset(RailWidth, 138)
	ui.Rail.Position = UDim2.new(0.5, 0, 1, if IsCompact then -12 else -30)
	ui.OwnerText.Size, ui.OwnerText.TextScaled = UDim2.fromOffset(RailWidth - 40, 30), IsCompact

	ui.LeftButton.Position, ui.RightButton.Position = UDim2.fromOffset(47, 85), UDim2.fromOffset(RailWidth - 47, 85)
	ui.LeftButton.Size, ui.RightButton.Size = UDim2.fromOffset(58, 54), UDim2.fromOffset(58, 54)
	ui.EnterButton.Position, ui.EnterButton.Size = UDim2.fromOffset(RailWidth / 2, 85), UDim2.fromOffset(RailWidth - 180, 54)
	ui.BackButton.Position, ui.BackButton.Size = UDim2.fromOffset(RailWidth / 2, -42), UDim2.fromOffset(math.min(276, RailWidth - 24), 54)

	if not IsCompact then
		ui.LeftButton.Position, ui.RightButton.Position = UDim2.fromOffset(55, 85), UDim2.fromOffset(485, 85)
		ui.LeftButton.Size, ui.RightButton.Size = UDim2.fromOffset(74, 54), UDim2.fromOffset(74, 54)
		ui.EnterButton.Size, ui.BackButton.Position = UDim2.fromOffset(316, 54), UDim2.fromOffset(270, -55)
	end

	ui.Title.Position = UDim2.new(0.5, 0, 0, if IsCompact then 8 else 55)
	ui.Title.Size = if IsCompact then UDim2.new(1, -150, 0, 48) else UDim2.new(0.9, 0, 0, 48)
	ui.Title.TextScaled = IsCompact
	ui.CancelButton.Position = UDim2.new(1, if IsCompact then -36 else -46, 0, if IsCompact then 32 else 44)
end

return StationBrowserUiHelper
