--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const Utilities = Shared:WaitForChild("Utilities") :: Folder

-- Libraries --
const NumberFormat = require(Utilities:WaitForChild("Economy"):WaitForChild("Core"):WaitForChild("NumberFormat"))
const RewardHandoff = require(Utilities:WaitForChild("UI"):WaitForChild("Controller"):WaitForChild("RewardHandoff"))
const RusticAssets = require(Utilities:WaitForChild("UI"):WaitForChild("Core"):WaitForChild("RusticAssets"))
const GameUiCommonHelper = require(script.Parent:WaitForChild("GameUiCommonHelper"))

-- Configs --
type ActionButton = GameUiCommonHelper.ActionButton
type StatRowUi = GameUiCommonHelper.StatRowUi

export type EquipmentNodes = {
	Screen: ScreenGui,
	Frame: Frame,
	Root: Frame,
	Holder: Frame,
	List: ScrollingFrame,
	Template: Instance,
	CloseFrame: Frame,
	Close: GuiButton,
	ActionFrame: Frame,
	PreviewFrame: GuiObject,
	Preview: ImageLabel,
	Details: GuiObject,
	Title: TextLabel,
	Cost: TextLabel,
	Count: TextLabel,
	Grid: UIGridLayout,
	Tabs: Frame,
}

export type SavedArtwork = {
	image: string,
	scaleType: Enum.ScaleType,
	center: Rect,
	scale: number,
}

export type ChromeWidgets = {
	Action: ActionButton,
	SetActionState: (available: boolean) -> (),
	EmptyLabel: TextLabel,
	StatRows: { StatRowUi },
	ModeHint: TextLabel,
	Artwork: ImageLabel?,
	Plaque: GuiObject?,
	SavedArtworkStyle: SavedArtwork?,
	MobileTitle: ImageLabel,
	CashFrame: Frame,
	MobilePanels: { [string]: ImageLabel },
	PreviewBorder: UIStroke,
}

const AVAILABLE_GRADIENT = ColorSequence.new(Color3.fromRGB(181, 241, 109), Color3.fromRGB(99, 177, 64))
const UNAVAILABLE_GRADIENT = ColorSequence.new(Color3.fromRGB(224, 222, 209), Color3.fromRGB(164, 169, 151))
const MOBILE_PANEL_NAMES = table.freeze({ "CatalogPanel", "SelectedPanel" })

-- Tables --
const GameUiEquipmentChromeHelper = {}

-- Functions --

-- ============================================================================
-- 1. EQUIPMENT CHROME WIDGET CONSTRUCTION
-- ============================================================================

--[=[
	Constructs the action button, stat bars, mobile title/panels, and cash counter widgets for an equipment screen.
	@param nodes Validated EquipmentNodes hierarchy.
	@param scope Screen Janitor.
	@param isGearShop True when binding GearShopGui rather than WeaponsGui.
	@return ChromeWidgets handle.
]=]
function GameUiEquipmentChromeHelper.buildChromeWidgets(
	nodes: EquipmentNodes,
	scope: any,
	isGearShop: boolean
): ChromeWidgets
	if isGearShop then
		const Plaque = scope:Add(Instance.new("ImageLabel")) :: ImageLabel
		Plaque.Name, Plaque.Image, Plaque.BackgroundTransparency = "BuyGearTitle", RusticAssets.BuyGearTitle, 1
		Plaque.Position, Plaque.Size, Plaque.ZIndex, Plaque.Parent = UDim2.fromOffset(32, 0), UDim2.fromOffset(186, 53), 8, nodes.Frame
	end

	nodes.Close.Size, nodes.Close.AnchorPoint, nodes.Close.Position = UDim2.fromOffset(40, 40), Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
	nodes.Screen.Enabled = false

	for _, Child: Instance in ipairs(nodes.List:GetChildren()) do
		if Child:IsA("GuiObject") then
			Child.Visible = false
		end
	end
	for _, Child: Instance in ipairs(nodes.ActionFrame:GetChildren()) do
		if Child:IsA("GuiObject") then
			Child.Visible = false
		end
	end

	nodes.Grid.SortOrder = Enum.SortOrder.LayoutOrder
	nodes.List.AutomaticCanvasSize = Enum.AutomaticSize.Y

	const ListInset = scope:Add(Instance.new("UIPadding")) :: UIPadding
	ListInset.Name = "CatalogInset"
	ListInset.PaddingTop, ListInset.PaddingBottom = UDim.new(0, 8), UDim.new(0, 8)
	ListInset.PaddingLeft, ListInset.PaddingRight = UDim.new(0, 8), UDim.new(0, 8)
	ListInset.Parent = nodes.List

	const Action = scope:Add(GameUiCommonHelper.createButton(nodes.ActionFrame, "Action", "Unavailable", true)) :: ActionButton
	Action.Size, Action.AnchorPoint, Action.Position = UDim2.new(1, -12, 1, -10), Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
	Action.Image, Action.HoverImage, Action.PressedImage = "", "", ""
	Action.BackgroundTransparency, Action.BackgroundColor3, Action.BorderSizePixel = 0, Color3.new(1, 1, 1), 0

	const ActionCorner = Instance.new("UICorner")
	ActionCorner.CornerRadius, ActionCorner.Parent = UDim.new(0, 7), Action

	const ActionBorder = Instance.new("UIStroke")
	ActionBorder.Color, ActionBorder.Thickness, ActionBorder.Parent = Color3.fromRGB(92, 60, 39), 2, Action

	const ActionGradient = Instance.new("UIGradient")
	ActionGradient.Rotation, ActionGradient.Parent = 90, Action

	const ActionBevel = Instance.new("Frame")
	ActionBevel.Name, ActionBevel.BorderSizePixel = "Bevel", 0
	ActionBevel.Position, ActionBevel.Size = UDim2.new(0, 6, 1, -5), UDim2.new(1, -12, 0, 3)
	ActionBevel.ZIndex, ActionBevel.Parent = Action.ZIndex + 1, Action

	const ActionHighlight = Instance.new("Frame")
	ActionHighlight.Name, ActionHighlight.BackgroundTransparency = "InnerHighlight", 1
	ActionHighlight.Position, ActionHighlight.Size = UDim2.fromOffset(4, 3), UDim2.new(1, -8, 1, -8)
	ActionHighlight.ZIndex, ActionHighlight.Parent = Action.ZIndex + 1, Action

	const HighlightCorner = Instance.new("UICorner")
	HighlightCorner.CornerRadius, HighlightCorner.Parent = UDim.new(0, 4), ActionHighlight

	const HighlightStroke = Instance.new("UIStroke")
	HighlightStroke.Color, HighlightStroke.Transparency, HighlightStroke.Parent = Color3.fromRGB(255, 247, 208), 0.4, ActionHighlight

	Action.Caption.ZIndex = Action.ZIndex + 2

	const function SetActionState(Available: boolean)
		ActionGradient.Color = if Available then AVAILABLE_GRADIENT else UNAVAILABLE_GRADIENT
		ActionBevel.BackgroundColor3 = if Available then Color3.fromRGB(59, 113, 43) else Color3.fromRGB(101, 111, 90)
	end
	SetActionState(false)
	Action.Parent = nodes.ActionFrame

	const EmptyLabel = scope:Add(GameUiCommonHelper.createText(nodes.Holder, "EmptyCatalog", "No items available yet")) :: TextLabel
	EmptyLabel.Size, EmptyLabel.TextColor3, EmptyLabel.Font = UDim2.fromScale(1, 0.2), Color3.fromRGB(69, 44, 29), Enum.Font.FredokaOne

	nodes.PreviewFrame.AnchorPoint, nodes.Details.AnchorPoint, nodes.Title.AnchorPoint = Vector2.zero, Vector2.zero, Vector2.zero
	nodes.PreviewFrame.Position, nodes.PreviewFrame.Size = UDim2.fromOffset(497, 99), UDim2.fromOffset(80, 80)
	nodes.Preview.Position, nodes.Preview.Size = UDim2.fromScale(0, 0), UDim2.fromScale(1, 1)
	nodes.Details.Position, nodes.Details.Size = UDim2.fromOffset(470, 180), UDim2.fromOffset(132, 140)
	nodes.Title.Position, nodes.Title.Size, nodes.Title.TextScaled = UDim2.fromOffset(0, 0), UDim2.fromOffset(132, 32), true

	const TitleSizeConstraint = scope:Add(Instance.new("UITextSizeConstraint")) :: UITextSizeConstraint
	TitleSizeConstraint.MinTextSize, TitleSizeConstraint.MaxTextSize, TitleSizeConstraint.Parent = 12, 19, nodes.Title

	const StatRows = {} :: { StatRowUi }
	for Index = 1, 3 do
		const Row = scope:Add(Instance.new("Frame")) :: Frame
		Row.Name, Row.BackgroundTransparency, Row.Visible = "StatRow" .. Index, 1, false
		Row.Position, Row.Size = UDim2.fromOffset(0, 32 + (Index - 1) * 36), UDim2.fromOffset(132, 36)
		Row.ZIndex, Row.Parent = nodes.Title.ZIndex, nodes.Details

		const Label = nodes.Count:Clone()
		Label.Name, Label.Text, Label.AnchorPoint = "StatLabel", "", Vector2.zero
		Label.Position, Label.Size = UDim2.fromOffset(0, 0), UDim2.fromOffset(132, 16)
		Label.Font, Label.TextScaled, Label.TextSize = Enum.Font.FredokaOne, false, 14
		Label.TextXAlignment, Label.Visible, Label.Parent = Enum.TextXAlignment.Center, true, Row

		const EmptyBar = Instance.new("ImageLabel")
		EmptyBar.Name, EmptyBar.Image, EmptyBar.BackgroundTransparency = "EmptyBar", RusticAssets.StatBarEmpty, 1
		EmptyBar.Position, EmptyBar.Size = UDim2.fromOffset(10, 18), UDim2.fromOffset(112, 12)
		EmptyBar.ZIndex, EmptyBar.Parent = Row.ZIndex, Row

		const Clip = Instance.new("Frame")
		Clip.Name, Clip.BackgroundTransparency, Clip.ClipsDescendants = "FillClip", 1, true
		Clip.Position, Clip.Size = EmptyBar.Position, UDim2.fromOffset(0, 12)
		Clip.ZIndex, Clip.Parent = Row.ZIndex + 1, Row

		const Fill = Instance.new("ImageLabel")
		Fill.Name, Fill.Image, Fill.BackgroundTransparency = "FullBar", RusticAssets.StatBarFull, 1
		Fill.Size, Fill.ZIndex, Fill.Parent = UDim2.fromOffset(112, 12), Clip.ZIndex, Clip

		StatRows[Index] = { frame = Row, label = Label, empty = EmptyBar, clip = Clip, fill = Fill, fraction = 0 }
	end

	const ModeHint = scope:Add(nodes.Count:Clone()) :: TextLabel
	ModeHint.Name, ModeHint.AnchorPoint = "BoosterModeHint", Vector2.zero
	ModeHint.Position, ModeHint.Size = UDim2.fromOffset(0, 108), UDim2.new(1, 0, 0, 24)
	ModeHint.TextScaled, ModeHint.TextSize, ModeHint.Parent = false, 14, nodes.Details

	nodes.Cost.AnchorPoint, nodes.Cost.Position, nodes.Cost.Size = Vector2.zero, UDim2.fromOffset(0, 136), UDim2.fromOffset(132, 18)
	nodes.Cost.Font, nodes.Cost.TextScaled, nodes.Cost.TextSize = Enum.Font.FredokaOne, false, 16
	nodes.Cost.TextColor3, nodes.Cost.TextStrokeColor3, nodes.Cost.TextStrokeTransparency = Color3.fromRGB(90, 255, 100), Color3.new(), 0

	const ArtworkChild = nodes.Frame:FindFirstChild("Artwork")
	const Artwork: ImageLabel? = if ArtworkChild and ArtworkChild:IsA("ImageLabel") then ArtworkChild else nil
	const PlaqueChild = nodes.Frame:FindFirstChild("BuyGearTitle")
	const Plaque: GuiObject? = if PlaqueChild and PlaqueChild:IsA("GuiObject") then PlaqueChild else nil
	const SavedArtworkStyle: SavedArtwork? = if Artwork
		then { image = Artwork.Image, scaleType = Artwork.ScaleType, center = Artwork.SliceCenter, scale = Artwork.SliceScale }
		else nil

	const MobileTitle = scope:Add(Instance.new("ImageLabel")) :: ImageLabel
	MobileTitle.Name, MobileTitle.BackgroundTransparency, MobileTitle.ZIndex = "MobileEquipmentTitle", 1, 8
	MobileTitle.Image, MobileTitle.ScaleType = RusticAssets.OverviewTitle, Enum.ScaleType.Fit
	const MobileCaption = GameUiCommonHelper.createText(MobileTitle, "Caption", if isGearShop then "Buy Gear" else "Gear")
	MobileCaption.Font, MobileCaption.TextColor3 = Enum.Font.FredokaOne, Color3.fromRGB(255, 241, 211)
	MobileCaption.TextScaled, MobileCaption.TextSize = false, 20
	MobileCaption.Position, MobileCaption.Size = UDim2.fromScale(0.08, 0.1), UDim2.fromScale(0.84, 0.8)
	MobileTitle.Position, MobileTitle.Size = UDim2.fromOffset(16, 2), UDim2.fromOffset(144, 38)
	MobileTitle.Visible, MobileTitle.Parent = false, nodes.Frame

	const CashFrame = scope:Add(Instance.new("Frame")) :: Frame
	CashFrame.Name, CashFrame.BackgroundTransparency, CashFrame.ZIndex = "EquipmentCash", 1, 10
	CashFrame.Visible, CashFrame.Parent = false, nodes.Frame

	const CashIcon = Instance.new("ImageLabel")
	CashIcon.Name, CashIcon.Image, CashIcon.BackgroundTransparency = "Icon", RusticAssets.Cash, 1
	CashIcon.Position, CashIcon.Size = UDim2.fromOffset(0, 3), UDim2.fromOffset(26, 26)
	CashIcon.ScaleType, CashIcon.ZIndex, CashIcon.Parent = Enum.ScaleType.Fit, 10, CashFrame

	const CashAmount = GameUiCommonHelper.createText(CashFrame, "Amount", "...")
	CashAmount.Font, CashAmount.TextColor3 = Enum.Font.FredokaOne, Color3.fromRGB(90, 255, 100)
	CashAmount.TextStrokeColor3, CashAmount.TextStrokeTransparency = Color3.new(), 0
	CashAmount.TextXAlignment = Enum.TextXAlignment.Left
	CashAmount.Position, CashAmount.Size = UDim2.fromOffset(30, 0), UDim2.new(1, -30, 1, 0)

	const CashTextConstraint = Instance.new("UITextSizeConstraint")
	CashTextConstraint.MinTextSize, CashTextConstraint.MaxTextSize, CashTextConstraint.Parent = 12, 22, CashAmount

	const function RefreshCash()
		const Coins = RewardHandoff.value("coins")
		CashAmount.Text = if Coins == nil then "..." else "$" .. NumberFormat(Coins)
	end
	scope:Add(RewardHandoff.changed:Connect(RefreshCash))
	scope:Add(RewardHandoff.delivered:Connect(function(Currency: string)
		if Currency == "coins" then
			RefreshCash()
		end
	end))
	scope:Add(Players.LocalPlayer:GetAttributeChangedSignal("PlayerDataReady"):Connect(RefreshCash))
	RefreshCash()

	const MobilePanels = {} :: { [string]: ImageLabel }
	for _, PanelName: string in ipairs(MOBILE_PANEL_NAMES) do
		const Panel = scope:Add(Instance.new("ImageLabel")) :: ImageLabel
		Panel.Name, Panel.BackgroundTransparency, Panel.ZIndex = PanelName, 1, 2
		Panel.Image = if SavedArtworkStyle then SavedArtworkStyle.image else ""
		Panel.ImageRectOffset, Panel.ImageRectSize = Vector2.new(80, 150), Vector2.new(600, 400)

		const Border = Instance.new("UIStroke")
		Border.Color, Border.Thickness, Border.Parent = Color3.fromRGB(162, 123, 67), 1.5, Panel

		const Corner = Instance.new("UICorner")
		Corner.CornerRadius, Corner.Parent = UDim.new(0, 5), Panel

		Panel.Visible, Panel.Parent = false, nodes.Root
		MobilePanels[PanelName] = Panel
	end

	const PreviewBorder = scope:Add(Instance.new("UIStroke")) :: UIStroke
	PreviewBorder.Name, PreviewBorder.Color, PreviewBorder.Thickness = "PreviewBorder", Color3.fromRGB(82, 48, 30), 2
	PreviewBorder.Enabled, PreviewBorder.Parent = false, nodes.PreviewFrame

	const PreviewCorner = scope:Add(Instance.new("UICorner")) :: UICorner
	PreviewCorner.CornerRadius, PreviewCorner.Parent = UDim.new(0, 6), nodes.PreviewFrame

	return {
		Action = Action,
		SetActionState = SetActionState,
		EmptyLabel = EmptyLabel,
		StatRows = StatRows,
		ModeHint = ModeHint,
		Artwork = Artwork,
		Plaque = Plaque,
		SavedArtworkStyle = SavedArtworkStyle,
		MobileTitle = MobileTitle,
		CashFrame = CashFrame,
		MobilePanels = MobilePanels,
		PreviewBorder = PreviewBorder,
	}
end

return GameUiEquipmentChromeHelper
