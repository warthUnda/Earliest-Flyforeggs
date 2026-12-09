--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const UiCore = Shared:WaitForChild("Utilities"):WaitForChild("UI"):WaitForChild("Core") :: Folder

-- Libraries --
const PetLabelStyle = require(UiCore:WaitForChild("PetLabelStyle"))
const RusticAssets = require(UiCore:WaitForChild("RusticAssets"))

-- Configs --
const WOOD_COLOR = Color3.fromRGB(133, 74, 45)
const PAPER_COLOR = Color3.fromRGB(245, 227, 182)
const GOLD_COLOR = Color3.fromRGB(229, 170, 65)
const LIST_NAMES = table.freeze({ "Pets", "Eggs" })
const FADE_EDGES = table.freeze({ "Top", "Bottom" })
const SCROLL_WATCH_PROPS = table.freeze({ "CanvasPosition", "AbsoluteWindowSize", "AbsoluteCanvasSize", "Visible" })

export type ActionButton = ImageButton & {
	Label: TextLabel,
}

export type OverviewRow = {
	frame: Frame,
	title: TextLabel,
	detail: TextLabel,
	status: TextLabel,
	kind: string,
	owned: any,
	preview: boolean,
	fill: Frame?,
	rarity: any,
	income: number?,
	alignIncome: (() -> ())?,
}

export type OverviewUi = {
	Gui: ScreenGui, Tabs: Frame, TabsScale: UIScale, PetTab: TextButton, EggTab: TextButton,
	TabButtons: { [string]: TextButton }, Drawer: ImageLabel, Scale: UIScale, Header: ImageLabel,
	Heading: TextLabel, CountLabel: TextLabel, Close: ImageButton, Lists: { [string]: ScrollingFrame },
	Empty: TextLabel, Grow: ActionButton, GrowPrice: TextLabel, GrowRobux: ImageLabel, EquipBest: ActionButton,
}

-- Tables --
const StationOverviewDrawerHelper = {}

-- Functions --
-- ============================================================================
-- 1. STATION OVERVIEW DRAWER HIERARCHY
-- ============================================================================

--[=[
	Constructs StationOverviewGui, the right-side Pets/Eggs tab buttons, and the slide-out overview Drawer.
]=]
function StationOverviewDrawerHelper.buildDrawer(playerGui: PlayerGui, cleanup: any, widgets: any): OverviewUi
	const Gui = Instance.new("ScreenGui")
	Gui.Name, Gui.ResetOnSpawn, Gui.DisplayOrder = "StationOverviewGui", false, 38
	Gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	Gui:SetAttribute("RusticControls", true)
	Gui.Parent = playerGui
	cleanup:Add(Gui)

	const Tabs = Instance.new("Frame")
	Tabs.Name, Tabs.AnchorPoint = "Tabs", Vector2.new(1, 0.5)
	Tabs.Position, Tabs.Size, Tabs.BackgroundTransparency = UDim2.new(1, -14, 0.5, 0), UDim2.fromOffset(76, 164), 1
	Tabs.Parent = Gui

	const TabsScale = Instance.new("UIScale")
	TabsScale.Scale, TabsScale.Parent = 1, Tabs

	const PetTab = Instance.new("TextButton")
	PetTab.Name, PetTab.Text, PetTab.BackgroundColor3, PetTab.BorderSizePixel = "Pets", "", PAPER_COLOR, 0
	PetTab.Size, PetTab.Active, PetTab.Selectable, PetTab.Parent = UDim2.fromOffset(76, 76), true, true, Tabs

	const EggTab = Instance.new("TextButton")
	EggTab.Name, EggTab.Text, EggTab.BackgroundColor3, EggTab.BorderSizePixel = "Eggs", "", PAPER_COLOR, 0
	EggTab.Position, EggTab.Size, EggTab.Active, EggTab.Selectable = UDim2.fromOffset(0, 88), UDim2.fromOffset(76, 76), true, true
	EggTab.Parent = Tabs

	const TabButtons: { [string]: TextButton } = { Pets = PetTab, Eggs = EggTab }
	for TabName: string, Button: TextButton in pairs(TabButtons) do
		widgets.applyBorder(Button, WOOD_COLOR, 4)
		const Icon = Instance.new("ImageLabel")
		Icon.Name = "Icon"
		Icon.Image = if TabName == "Pets" then (RusticAssets.PawIcon or "") else (RusticAssets.EggIcon or "")
		Icon.AnchorPoint, Icon.Position, Icon.Size = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5), UDim2.fromOffset(67.5, 67.5)
		Icon.BackgroundTransparency, Icon.ScaleType, Icon.Parent = 1, Enum.ScaleType.Fit, Button
	end

	const Drawer = Instance.new("ImageLabel")
	Drawer.Name, Drawer.Active, Drawer.AnchorPoint = "Drawer", true, Vector2.new(1, 0.5)
	Drawer.Position, Drawer.Size = UDim2.new(1, 500, 0.5, 0), UDim2.fromOffset(372, 586)
	Drawer.BackgroundColor3, Drawer.BackgroundTransparency, Drawer.BorderSizePixel, Drawer.Visible = WOOD_COLOR, 1, 0, false
	Drawer.Image, Drawer.ScaleType, Drawer.SliceCenter = RusticAssets.OverviewPanel or "", Enum.ScaleType.Slice, Rect.new(32, 32, 600, 248)
	Drawer.Parent = Gui

	const Scale = Instance.new("UIScale")
	Scale.Scale, Scale.Parent = 1, Drawer

	const Header = Instance.new("ImageLabel")
	Header.Name, Header.AnchorPoint, Header.Position, Header.Size = "Header", Vector2.new(0.5, 0), UDim2.new(0.5, 0, 0, -4), UDim2.fromOffset(416, 70)
	Header.BackgroundColor3, Header.BackgroundTransparency, Header.BorderSizePixel = WOOD_COLOR, 1, 0
	Header.Image, Header.ScaleType, Header.Parent = RusticAssets.OverviewTitle or "", Enum.ScaleType.Fit, Drawer

	const Heading = widgets.createText(Header, "Title", "Active Pets", UDim2.fromOffset(64, 12), UDim2.new(1, -128, 0, 25), PAPER_COLOR)
	Heading.TextSize, Heading.TextXAlignment, Heading.FontFace = 25, Enum.TextXAlignment.Center, PetLabelStyle.Font

	const CountLabel = widgets.createText(Header, "Count", "...", UDim2.fromOffset(64, 38), UDim2.new(1, -128, 0, 17), GOLD_COLOR)
	CountLabel.TextSize, CountLabel.TextXAlignment, CountLabel.FontFace = 17, Enum.TextXAlignment.Center, PetLabelStyle.Font

	for _, HeaderText: TextLabel in ipairs({ Heading, CountLabel }) do
		HeaderText.TextStrokeTransparency = 1
		const Outline = Instance.new("UIStroke")
		Outline.Color, Outline.Thickness, Outline.ApplyStrokeMode = Color3.new(0, 0, 0), 2, Enum.ApplyStrokeMode.Contextual
		Outline.Parent = HeaderText
	end

	const Close = Instance.new("ImageButton")
	Close.Name, Close.Image, Close.HoverImage, Close.PressedImage = "Close", RusticAssets.Close, RusticAssets.CloseHover, RusticAssets.ClosePressed
	Close.Position, Close.Size, Close.ScaleType, Close.BackgroundTransparency = UDim2.new(1, -62, 0, 8), UDim2.fromOffset(52, 52), Enum.ScaleType.Fit, 1
	Close.Active, Close.Selectable, Close.Parent = true, true, Header

	const Lists = {} :: { [string]: ScrollingFrame }
	for _, ListName: string in ipairs(LIST_NAMES) do
		const BottomInset = 94
		const List = Instance.new("ScrollingFrame")
		List.Name, List.Position, List.Size = ListName, UDim2.fromOffset(29, 70), UDim2.new(1, -50, 1, -70 - BottomInset)
		List.BackgroundTransparency, List.BorderSizePixel = 1, 0
		List.CanvasSize, List.AutomaticCanvasSize = UDim2.new(), Enum.AutomaticSize.Y
		List.ScrollBarThickness, List.ScrollBarImageColor3, List.ScrollingDirection = 5, WOOD_COLOR, Enum.ScrollingDirection.Y
		List.Visible, List.Parent = false, Drawer

		const ListLayout = Instance.new("UIListLayout")
		ListLayout.Padding, ListLayout.SortOrder, ListLayout.Parent = UDim.new(0, 10), Enum.SortOrder.LayoutOrder, List

		const Padding = Instance.new("UIPadding")
		Padding.PaddingTop, Padding.PaddingBottom, Padding.PaddingLeft, Padding.PaddingRight = UDim.new(0, 5), UDim.new(0, 5), UDim.new(0, 5), UDim.new(0, 9)
		Padding.Parent = List
		Lists[ListName] = List

		const Fades = {} :: { Frame }
		for _, Edge: string in ipairs(FADE_EDGES) do
			const FadeHeight = if ListName == "Pets" and Edge == "Bottom" then 40 else 22
			const Fade = Instance.new("Frame")
			Fade.Name = ListName .. Edge .. "Fade"
			Fade.Position = if Edge == "Top" then UDim2.fromOffset(33, 70) else UDim2.new(0, 33, 1, -BottomInset - FadeHeight)
			Fade.Size, Fade.BackgroundColor3, Fade.BorderSizePixel = UDim2.new(1, -65, 0, FadeHeight), PAPER_COLOR, 0
			Fade.Active, Fade.Selectable, Fade.Visible, Fade.ZIndex, Fade.Parent = false, false, false, 5, Drawer

			const FadeGradient = Instance.new("UIGradient")
			FadeGradient.Rotation = if Edge == "Top" then 90 else 270
			FadeGradient.Transparency, FadeGradient.Parent = NumberSequence.new(0, 1), Fade
			table.insert(Fades, Fade)
		end

		const function UpdateFades()
			Fades[1].Visible = List.Visible and List.CanvasPosition.Y > 0.5
			Fades[2].Visible = List.Visible and List.CanvasPosition.Y + List.AbsoluteWindowSize.Y < List.AbsoluteCanvasSize.Y - 0.5
		end
		for _, PropertyName: string in ipairs(SCROLL_WATCH_PROPS) do
			cleanup:Add(List:GetPropertyChangedSignal(PropertyName):Connect(UpdateFades))
		end
		UpdateFades()
	end

	const Empty = widgets.createText(Drawer, "Empty", "", UDim2.fromOffset(30, 110), UDim2.new(1, -60, 0, 90), nil)
	Empty.FontFace, Empty.TextWrapped, Empty.TextXAlignment = PetLabelStyle.Font, true, Enum.TextXAlignment.Center

	const Grow = widgets.createAction(Drawer, "GrowAll", "Grow All", UDim2.new(0.5, -108, 1, -82), UDim2.fromOffset(216, 52))
	const GrowPrice = widgets.createText(Grow, "Price", "", UDim2.fromScale(0.48, 0.5), UDim2.fromScale(0.32, 0.36), PAPER_COLOR)
	GrowPrice.TextScaled = true

	const GrowRobux = Instance.new("ImageLabel")
	GrowRobux.Name, GrowRobux.BackgroundTransparency, GrowRobux.Image = "Robux", 1, "rbxassetid://92356168362849"
	GrowRobux.Position, GrowRobux.Size, GrowRobux.ScaleType = UDim2.fromScale(0.34, 0.5), UDim2.fromScale(0.12, 0.36), Enum.ScaleType.Fit
	GrowRobux.Parent = Grow

	const EquipBest = widgets.createAction(Drawer, "EquipBest", "Equip Best", UDim2.new(0.5, -108, 1, -82), UDim2.fromOffset(216, 52))
	EquipBest.Label.FontFace = PetLabelStyle.Font

	return {
		Gui = Gui, Tabs = Tabs, TabsScale = TabsScale, PetTab = PetTab, EggTab = EggTab, TabButtons = TabButtons,
		Drawer = Drawer, Scale = Scale, Header = Header, Heading = Heading, CountLabel = CountLabel,
		Close = Close, Lists = Lists, Empty = Empty, Grow = Grow, GrowPrice = GrowPrice, GrowRobux = GrowRobux, EquipBest = EquipBest,
	}
end

return StationOverviewDrawerHelper
