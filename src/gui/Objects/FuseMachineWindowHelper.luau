--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const UiCore = Shared:WaitForChild("Utilities"):WaitForChild("UI"):WaitForChild("Core") :: Folder

-- Libraries --
const RusticAssets = require(UiCore:WaitForChild("RusticAssets"))

-- Configs --
const PAPER_COLOR = Color3.fromRGB(241, 222, 170)
const INK_COLOR = Color3.fromRGB(100, 65, 39)
const SLOT_X_OFFSETS = table.freeze({ 60, 300, 540 })
const PIPE_X_OFFSETS = table.freeze({ 160, 400, 640 })

export type ActionButton = TextButton & {
	Label: TextLabel,
	Bevel: Frame,
}

export type FusionSlotUi = {
	frame: ImageButton,
	name: TextLabel,
	art: ImageLabel,
	rarity: TextLabel,
	choose: TextLabel,
	remove: ActionButton,
	mutation: string?,
	rarityTier: string?,
}

export type FuseWindowUi = {
	Gui: ScreenGui, Overlay: Frame, Window: Frame, Scale: UIScale, Skin: ImageLabel, Heading: TextLabel,
	Close: ImageButton, Hint: TextLabel, Message: TextLabel, Fusion: Frame, Slots: { FusionSlotUi },
	Conduit: Frame, OutputConduit: Frame, Output: TextButton, Cover: Frame, OutputArt: ImageLabel,
	OutputLabel: TextLabel, Odds: TextLabel, OddsButton: ActionButton, FuseButton: ActionButton,
	OddsPanel: Frame, OddsScroll: ScrollingFrame, OddsText: TextLabel, OddsClose: ActionButton,
	Picker: Frame, PickerViewport: Frame, List: ScrollingFrame, Grid: UIGridLayout,
	Empty: TextLabel, Back: ActionButton, SellButton: ActionButton,
}

-- Tables --
const FuseMachineWindowHelper = {}

-- Local Functions --
const function DisableStroke(Target: GuiObject)
	const ExistingStroke = Target:FindFirstChildOfClass("UIStroke")
	if ExistingStroke then
		ExistingStroke.Enabled = false
	end
end

-- Functions --
-- ============================================================================
-- 1. FUSE WINDOW HIERARCHY BUILDER
-- ============================================================================

--[=[
	Constructs the FuseMachineGui hierarchy (Fusion slots, Output box, OddsPanel, and Picker/Sell view).
]=]
function FuseMachineWindowHelper.buildWindow(playerGui: PlayerGui, cleanup: any, widgets: any): FuseWindowUi
	const Gui = cleanup:Add(Instance.new("ScreenGui")) :: ScreenGui
	Gui.Name, Gui.ResetOnSpawn, Gui.DisplayOrder, Gui.Enabled = "FuseMachineGui", false, 55, false
	Gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	Gui:SetAttribute("RusticControls", true)
	Gui.Parent = playerGui

	const Overlay = widgets.createFrame("Overlay", Gui, UDim2.new(), UDim2.fromScale(1, 1))
	Overlay.BackgroundColor3, Overlay.BackgroundTransparency, Overlay.Active = Color3.new(), 1, true

	const Window = widgets.createFrame("Window", Overlay, UDim2.fromScale(0.5, 0.5), UDim2.fromOffset(800, 640))
	Window.AnchorPoint = Vector2.new(0.5, 0.5)

	const Scale = Instance.new("UIScale")
	Scale.Parent = Window

	const WindowAsset = RusticAssets.FusionWindow or "rbxassetid://119710005140115"
	const Skin = widgets.createImage(Window, "FigmaWindow", WindowAsset, 0, 0, 800, 640)
	Skin.ScaleType, Skin.SliceCenter = Enum.ScaleType.Slice, Rect.new(80, 128, 720, 560)

	const Heading = widgets.createText(Window, "Heading", "Fuse Machine", 64, 24, 650, 60, 44)

	const Close = Instance.new("ImageButton")
	Close.Name, Close.BackgroundTransparency, Close.BorderSizePixel = "Close", 1, 0
	Close.ZIndex, Close.Image, Close.ScaleType = Window.ZIndex + 1, RusticAssets.Close, Enum.ScaleType.Fit
	Close.AnchorPoint, Close.Position, Close.Size = Vector2.new(0.5, 0.5), UDim2.fromOffset(751, 51), UDim2.fromOffset(58, 58)
	Close.Parent = Window

	const Hint = widgets.createText(Window, "Hint", "Choose 3 stored matching pets. Fusing consumes them.", 50, 104, 700, 36, 22)
	Hint.TextColor3 = INK_COLOR
	DisableStroke(Hint)

	const Fusion = widgets.createFrame("Fusion", Window, UDim2.new(), UDim2.fromOffset(800, 640))
	const Picker = widgets.createFrame("Picker", Window, UDim2.new(), UDim2.fromOffset(800, 640))
	Picker.Visible = false

	const Slots = {} :: { FusionSlotUi }
	for Index, PosX: number in ipairs(SLOT_X_OFFSETS) do
		const Slot = Instance.new("ImageButton")
		Slot.Name, Slot.BackgroundTransparency, Slot.BorderSizePixel = "Slot" .. Index, 1, 0
		Slot.ZIndex, Slot.Image, Slot.ScaleType, Slot.AutoButtonColor = Fusion.ZIndex + 1, RusticAssets.FusionSlot, Enum.ScaleType.Fit, false
		Slot.AnchorPoint, Slot.Position, Slot.Size = Vector2.new(0.5, 0.5), UDim2.fromOffset(PosX + 100, 238), UDim2.fromOffset(200, 168)
		Slot.Parent = Fusion

		const NameLabel = widgets.createText(Slot, "PetName", "Empty", 12, 13, 176, 21, 21)
		const Art = widgets.createImage(Slot, "PetImage", RusticAssets.PawIcon, 43.5, 37, 113, 75)
		const Rarity = widgets.createText(Slot, "Rarity", "", 12, 114, 176, 15, 15)
		const Choose = widgets.createText(Slot, "Choose", "+ Select pet", 12, 132, 176, 22, 20)
		const Remove = widgets.createAction(Slot, "Return", "Return", 47, 128, 106, 30)
		Remove.Visible = false
		const RemoveConstraint = Remove.Label:FindFirstChildOfClass("UITextSizeConstraint")
		if RemoveConstraint then
			RemoveConstraint.MaxTextSize = 18
		end

		Slots[Index] = {
			frame = Slot, name = NameLabel, art = Art, rarity = Rarity,
			choose = Choose, remove = Remove, mutation = nil, rarityTier = nil,
		}
	end

	for Index, PipeX: number in ipairs(PIPE_X_OFFSETS) do
		const Pipe = widgets.createFrame("Pipe" .. Index, Fusion, UDim2.fromOffset(PipeX - 7, 322), UDim2.fromOffset(14, 42))
		Pipe.BackgroundColor3, Pipe.BackgroundTransparency = INK_COLOR, 0
	end

	const Conduit = widgets.createFrame("Conduit", Fusion, UDim2.fromOffset(153, 352), UDim2.fromOffset(494, 12))
	Conduit.BackgroundColor3, Conduit.BackgroundTransparency = INK_COLOR, 0

	const OutputConduit = widgets.createFrame("OutputConduit", Fusion, UDim2.fromOffset(393, 364), UDim2.fromOffset(14, 6))
	OutputConduit.BackgroundColor3, OutputConduit.BackgroundTransparency = INK_COLOR, 0

	const Output = Instance.new("TextButton")
	Output.Name, Output.Text, Output.AutoButtonColor, Output.ClipsDescendants = "Output", "", false, true
	Output.Active, Output.Selectable, Output.ZIndex = false, false, Fusion.ZIndex + 1
	Output.Size, Output.AnchorPoint, Output.Position = UDim2.fromOffset(200, 132), Vector2.new(0.5, 0.5), UDim2.fromOffset(400, 436)
	Output.Parent = Fusion
	widgets.applyRounded(Output, PAPER_COLOR)
	widgets.applyInset(Output)

	const Cover = widgets.createFrame("DarkCover", Output, UDim2.fromScale(1, 0), UDim2.fromScale(1, 1))
	Cover.AnchorPoint, Cover.BackgroundColor3, Cover.BackgroundTransparency = Vector2.new(1, 0), Color3.fromRGB(105, 77, 45), 0.12
	const CoverCorner = Instance.new("UICorner")
	CoverCorner.CornerRadius, CoverCorner.Parent = UDim.new(0, 12), Cover

	const MysteryAsset = RusticAssets.FusionMysteryEgg or RusticAssets.EggIcon
	const OutputArt = widgets.createImage(Output, "Egg", MysteryAsset, 75, 12, 50, 67)
	const OutputLabel = widgets.createText(Output, "Label", "Mystery egg", 12, 96, 176, 27, 22)
	OutputArt.ZIndex, OutputLabel.ZIndex = Cover.ZIndex + 1, Cover.ZIndex + 1

	const Odds = widgets.createText(Fusion, "Odds", "Same rarity or better", 55, 506, 690, 22, 20)
	Odds.TextColor3 = INK_COLOR
	DisableStroke(Odds)

	const OddsButton = widgets.createAction(Fusion, "OddsDetails", "Odds Details", 548, 410, 176, 52)
	OddsButton.Visible = false
	const FuseButton = widgets.createAction(Fusion, "FusePets", "3 Pets Left", 260, 540, 280, 56)

	const Message = widgets.createText(Window, "Message", "", 50, 104, 700, 36, 22)
	Message.TextColor3 = INK_COLOR
	DisableStroke(Message)

	const OddsPanel = widgets.createFrame("OddsPanel", Window, UDim2.new(), UDim2.fromScale(1, 1))
	OddsPanel.Visible = false

	const OddsScroll = Instance.new("ScrollingFrame")
	OddsScroll.Name, OddsScroll.Position, OddsScroll.Size = "Details", UDim2.fromOffset(50, 104), UDim2.fromOffset(700, 422)
	OddsScroll.BorderSizePixel, OddsScroll.ZIndex, OddsScroll.ClipsDescendants, OddsScroll.Active = 0, OddsPanel.ZIndex + 1, true, true
	OddsScroll.AutomaticCanvasSize, OddsScroll.CanvasSize, OddsScroll.ScrollingDirection = Enum.AutomaticSize.Y, UDim2.new(), Enum.ScrollingDirection.Y
	OddsScroll.ScrollBarThickness, OddsScroll.ScrollBarImageColor3, OddsScroll.Parent = 8, INK_COLOR, OddsPanel
	widgets.applyRounded(OddsScroll, PAPER_COLOR)

	const OddsText = widgets.createText(OddsScroll, "Disclosure", "", 14, 12, 660, 0, 20)
	OddsText.Size, OddsText.AutomaticSize, OddsText.TextScaled, OddsText.TextSize = UDim2.new(1, -40, 0, 0), Enum.AutomaticSize.Y, false, 20
	OddsText.TextColor3, OddsText.TextXAlignment, OddsText.TextYAlignment = INK_COLOR, Enum.TextXAlignment.Left, Enum.TextYAlignment.Top
	DisableStroke(OddsText)

	const OddsPadding = Instance.new("UIPadding")
	OddsPadding.PaddingBottom, OddsPadding.Parent = UDim.new(0, 14), OddsScroll

	const OddsClose = widgets.createAction(OddsPanel, "CloseOdds", "Close odds", 260, 540, 280, 56)

	const PickerViewport = widgets.createFrame("PickerViewport", Picker, UDim2.fromOffset(33, 143), UDim2.fromOffset(734, 408))
	PickerViewport.ClipsDescendants = true

	const List = Instance.new("ScrollingFrame")
	List.Name, List.Position, List.Size = "Pets", UDim2.fromOffset(12, 12), UDim2.fromOffset(710, 390)
	List.BackgroundTransparency, List.BorderSizePixel, List.ZIndex, List.ClipsDescendants = 1, 0, PickerViewport.ZIndex + 1, false
	List.AutomaticCanvasSize, List.CanvasSize, List.ScrollingDirection = Enum.AutomaticSize.Y, UDim2.new(), Enum.ScrollingDirection.Y
	List.ScrollBarThickness, List.ScrollBarImageColor3, List.Parent = 5, INK_COLOR, PickerViewport

	const Grid = Instance.new("UIGridLayout")
	Grid.CellSize, Grid.CellPadding, Grid.SortOrder, Grid.Parent = UDim2.fromOffset(160, 196), UDim2.fromOffset(16, 16), Enum.SortOrder.LayoutOrder, List

	const ListPadding = Instance.new("UIPadding")
	ListPadding.PaddingLeft, ListPadding.PaddingTop, ListPadding.PaddingBottom = UDim.new(0, 3), UDim.new(0, 3), UDim.new(0, 3)
	ListPadding.Parent = List

	const Empty = widgets.createText(Picker, "Empty", "No stored matching pets available.", 75, 270, 650, 80, 26)
	Empty.TextColor3 = INK_COLOR
	DisableStroke(Empty)

	const Back = widgets.createAction(Picker, "Back", "Back", 45, 554, 160, 52)
	const SellButton = widgets.createAction(Picker, "SellPet", "Select a pet", 260, 554, 480, 52)
	SellButton.Visible = false

	return {
		Gui = Gui, Overlay = Overlay, Window = Window, Scale = Scale, Skin = Skin, Heading = Heading,
		Close = Close, Hint = Hint, Message = Message, Fusion = Fusion, Slots = Slots,
		Conduit = Conduit, OutputConduit = OutputConduit, Output = Output, Cover = Cover, OutputArt = OutputArt,
		OutputLabel = OutputLabel, Odds = Odds, OddsButton = OddsButton, FuseButton = FuseButton,
		OddsPanel = OddsPanel, OddsScroll = OddsScroll, OddsText = OddsText, OddsClose = OddsClose,
		Picker = Picker, PickerViewport = PickerViewport, List = List, Grid = Grid,
		Empty = Empty, Back = Back, SellButton = SellButton,
	}
end

return FuseMachineWindowHelper
