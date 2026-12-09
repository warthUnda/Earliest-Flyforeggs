--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const Utilities = Shared:WaitForChild("Utilities") :: Folder

-- Libraries --
const BoosterCatalog = require(Utilities:WaitForChild("Flight"):WaitForChild("Core"):WaitForChild("BoosterCatalog"))
const RusticAssets = require(Utilities:WaitForChild("UI"):WaitForChild("Core"):WaitForChild("RusticAssets"))
const GameUiCommonHelper = require(script.Parent:WaitForChild("GameUiCommonHelper"))
const GameUiEquipmentChromeHelper = require(script.Parent:WaitForChild("GameUiEquipmentChromeHelper"))

-- Configs --
type Equipment = GameUiCommonHelper.Equipment
type ActionButton = GameUiCommonHelper.ActionButton
type StatRowUi = GameUiCommonHelper.StatRowUi
type CardRecord = GameUiCommonHelper.CardRecord
type EquipmentNodes = GameUiEquipmentChromeHelper.EquipmentNodes
type ChromeWidgets = GameUiEquipmentChromeHelper.ChromeWidgets

type SavedLayout = {
	parent: Instance?, position: UDim2, size: UDim2, anchor: Vector2,
	image: string, transparency: number, color: Color3,
}

export type EquipmentChrome = {
	Action: ActionButton,
	SetActionState: (available: boolean) -> (),
	UpdateActionCaption: (selected: Equipment?) -> (),
	EmptyLabel: TextLabel,
	StatRows: { StatRowUi },
	ModeHint: TextLabel,
	ResizeEquipment: (selected: Equipment?, cardRecords: { [string]: CardRecord }) -> (),
	RegisterTabDesktopLayout: (tab: GuiButton) -> (),
}

-- Tables --
const GameUiEquipmentReflowHelper = {}

-- Local Functions --
const function SnapshotGuiObject(Target: GuiObject): SavedLayout
	return {
		parent = Target.Parent, position = Target.Position, size = Target.Size, anchor = Target.AnchorPoint,
		image = if Target:IsA("ImageButton") then Target.Image else "",
		transparency = Target.BackgroundTransparency, color = Target.BackgroundColor3,
	}
end

-- Functions --
-- ============================================================================
-- 1. DESKTOP/COMPACT REFLOW & RESTORE
-- ============================================================================

--[=[
	Attaches responsive desktop/compact reflow and cleanup restore onto constructed ChromeWidgets.
	@param nodes Validated EquipmentNodes hierarchy.
	@param widgets Constructed ChromeWidgets handle.
	@param scope Screen Janitor.
	@param isGearShop True when binding GearShopGui.
	@return EquipmentChrome handle.
]=]
function GameUiEquipmentReflowHelper.attachReflow(nodes: EquipmentNodes, widgets: ChromeWidgets, scope: any, isGearShop: boolean): EquipmentChrome
	const Action, StatRows, ModeHint = widgets.Action, widgets.StatRows, widgets.ModeHint
	const Artwork, Plaque, SavedArtworkStyle = widgets.Artwork, widgets.Plaque, widgets.SavedArtworkStyle
	const MobileTitle, CashFrame, MobilePanels, PreviewBorder = widgets.MobileTitle, widgets.CashFrame, widgets.MobilePanels, widgets.PreviewBorder

	const OriginalFitted = nodes.Screen:GetAttribute("LayoutFitted")
	const DesktopLayouts = {} :: { [GuiObject]: SavedLayout }
	const TrackedObjects: { GuiObject } = {
		nodes.Frame, nodes.Root, nodes.Holder, nodes.List, nodes.PreviewFrame, nodes.Preview,
		nodes.Details, nodes.ActionFrame, nodes.Tabs, nodes.CloseFrame, nodes.Close,
	}
	for _, Obj: GuiObject in ipairs(TrackedObjects) do
		DesktopLayouts[Obj] = SnapshotGuiObject(Obj)
	end
	if Plaque then
		DesktopLayouts[Plaque] = SnapshotGuiObject(Plaque)
	end
	if Artwork then
		DesktopLayouts[Artwork] = SnapshotGuiObject(Artwork)
	end

	const DesktopGridSize, DesktopAlignment = nodes.Grid.CellSize, nodes.Grid.HorizontalAlignment
	const WasPlaqueVisible = Plaque ~= nil and Plaque.Visible

	scope:Add(function()
		if nodes.Frame.Parent then
			for Obj, Saved: SavedLayout in pairs(DesktopLayouts) do
				if Obj ~= nodes.Frame then
					Obj.Parent, Obj.Position, Obj.Size, Obj.AnchorPoint = Saved.parent, Saved.position, Saved.size, Saved.anchor
				end
				if Obj:IsA("ImageButton") then
					Obj.Image = Saved.image
				end
				Obj.BackgroundTransparency, Obj.BackgroundColor3 = Saved.transparency, Saved.color
			end
			nodes.Frame.Size = DesktopLayouts[nodes.Frame].size
			nodes.Grid.CellSize, nodes.Grid.HorizontalAlignment = DesktopGridSize, DesktopAlignment
			if Plaque then
				Plaque.Visible = WasPlaqueVisible
			end
		end
		nodes.Screen:SetAttribute("LayoutFitted", OriginalFitted)
		if Artwork and SavedArtworkStyle then
			Artwork.Image, Artwork.ScaleType = SavedArtworkStyle.image, SavedArtworkStyle.scaleType
			Artwork.SliceCenter, Artwork.SliceScale = SavedArtworkStyle.center, SavedArtworkStyle.scale
		end
	end, true)

	const function UpdateActionCaption(SelectedItem: Equipment?)
		Action.Caption.Text = if not SelectedItem
			then "Unavailable"
			elseif SelectedItem.equipped then "Equipped"
			elseif not Action.Active then "Unavailable"
			elseif SelectedItem.owned then "Equip"
			elseif nodes.Screen:GetAttribute("LayoutFitted") then "Buy " .. SelectedItem.priceText
			else "Buy"
	end

	const function ResizeEquipment(SelectedItem: Equipment?, CardRecords: { [string]: CardRecord })
		const ScreenSize = nodes.Screen.AbsoluteSize
		if ScreenSize.X <= 0 or ScreenSize.Y <= 0 then
			return
		end
		const IsCompact = math.min(ScreenSize.X, ScreenSize.Y) < 650
		const IsLandscape = ScreenSize.X > ScreenSize.Y
		nodes.Screen:SetAttribute("LayoutFitted", IsCompact)
		MobileTitle.Visible, CashFrame.Visible, PreviewBorder.Enabled = IsCompact, IsCompact, IsCompact
		for _, Panel: ImageLabel in pairs(MobilePanels) do
			Panel.Visible = IsCompact
		end
		nodes.PreviewFrame.BackgroundTransparency = if IsCompact then 0 else DesktopLayouts[nodes.PreviewFrame].transparency
		nodes.PreviewFrame.BackgroundColor3 = if IsCompact then Color3.fromRGB(245, 227, 182) else DesktopLayouts[nodes.PreviewFrame].color
		nodes.Preview.Position = if IsCompact then UDim2.fromOffset(5, 5) else UDim2.fromScale(0, 0)
		nodes.Preview.Size = if IsCompact then UDim2.new(1, -10, 1, -10) else UDim2.fromScale(1, 1)

		if Plaque then
			Plaque.Visible = not IsCompact
		end
		if Artwork and SavedArtworkStyle then
			Artwork.Image = if IsCompact then RusticAssets.OverviewPanel else SavedArtworkStyle.image
			Artwork.ScaleType = if IsCompact then Enum.ScaleType.Slice else SavedArtworkStyle.scaleType
			Artwork.SliceCenter = if IsCompact then Rect.new(32, 32, 600, 248) else SavedArtworkStyle.center
			Artwork.SliceScale = if IsCompact then 0.5 else SavedArtworkStyle.scale
		end

		if not IsCompact then
			for Obj, Saved: SavedLayout in pairs(DesktopLayouts) do
				if Obj ~= nodes.Frame then
					Obj.Parent, Obj.Position, Obj.Size, Obj.AnchorPoint = Saved.parent, Saved.position, Saved.size, Saved.anchor
				end
			end
			nodes.Frame.Size, nodes.Grid.CellSize = DesktopLayouts[nodes.Frame].size, DesktopGridSize
			nodes.Title.Position, nodes.Title.Size = UDim2.fromOffset(0, 0), UDim2.fromOffset(132, 32)
			for Index, Row: StatRowUi in ipairs(StatRows) do
				Row.frame.Position, Row.frame.Size = UDim2.fromOffset(0, 32 + (Index - 1) * 36), UDim2.fromOffset(132, 36)
				Row.label.Position, Row.label.Size, Row.label.TextSize = UDim2.fromOffset(0, 0), UDim2.fromOffset(132, 16), 14
				Row.empty.Position, Row.empty.Size = UDim2.fromOffset(10, 18), UDim2.fromOffset(112, 12)
				Row.clip.Position, Row.clip.Size = UDim2.fromOffset(10, 18), UDim2.fromOffset(112 * Row.fraction, 12)
				Row.fill.Size = UDim2.fromOffset(112, 12)
			end
			ModeHint.Position, ModeHint.Size, ModeHint.TextSize = UDim2.fromOffset(0, 108), UDim2.new(1, 0, 0, 24), 14
		else
			local StatCount = 0
			for _, Row: StatRowUi in ipairs(StatRows) do
				if Row.frame.Visible then
					StatCount += 1
				end
			end
			const Slots = math.max(1, StatCount + (if ModeHint.Visible then 1 else 0))
			const Width, Height = math.min(960, ScreenSize.X - 16), math.min(800, ScreenSize.Y - 8)
			const RightWidth = math.clamp(Width * 0.34, if IsLandscape then 190 else 132, 250)
			const RightX, TopY, BodyHeight = Width - RightWidth - 12, 52, Height - 116
			const CatalogWidth = RightX - 20
			const IsBeside = IsLandscape and BodyHeight < 260
			const SelectedHeight = if IsBeside then BodyHeight else math.min(BodyHeight, 24 + RightWidth - 16 + 12 + Slots * 44 + 52)
			const SelectedTop = TopY + (BodyHeight - SelectedHeight) / 2
			const ActionY, ContentTop = SelectedTop + SelectedHeight - 48, SelectedTop + 24
			const ContentHeight = ActionY - ContentTop - 4
			const PreviewSize = if IsBeside
				then math.min(ContentHeight, math.floor((RightWidth - 24) * 0.45))
				else math.min(RightWidth - 16, ContentHeight - Slots * 28 - 12)
			const StatsTop = if IsBeside then ContentTop else ContentTop + PreviewSize + 12
			const RowHeight = (ActionY - StatsTop - 4) / Slots
			const CashX = if IsLandscape then 176 else 140

			nodes.Frame.Size = UDim2.fromOffset(Width, Height)
			nodes.Root.Position, nodes.Root.Size = UDim2.fromOffset(0, 0), UDim2.fromScale(1, 1)
			if Artwork then
				Artwork.Size = UDim2.fromScale(1, 1)
			end
			MobilePanels.CatalogPanel.Position, MobilePanels.CatalogPanel.Size = UDim2.fromOffset(12, TopY), UDim2.fromOffset(CatalogWidth, BodyHeight)
			MobilePanels.SelectedPanel.Position, MobilePanels.SelectedPanel.Size = UDim2.fromOffset(RightX, SelectedTop), UDim2.fromOffset(RightWidth, SelectedHeight)
			nodes.Holder.Position, nodes.Holder.Size = UDim2.fromOffset(12, TopY), UDim2.fromOffset(CatalogWidth, BodyHeight)
			nodes.List.Position, nodes.List.Size = UDim2.fromOffset(0, 0), UDim2.fromScale(1, 1)
			nodes.Grid.CellSize = UDim2.fromOffset(116, 128)
			MobileTitle.Size = UDim2.fromOffset(if IsLandscape then 144 else 120, 38)
			CashFrame.Position, CashFrame.Size = UDim2.fromOffset(CashX, 8), UDim2.fromOffset(math.min(200, Width - CashX - 62), 32)
			nodes.PreviewFrame.Position = UDim2.fromOffset(
				if IsBeside then RightX + 8 else RightX + (RightWidth - PreviewSize) / 2,
				ContentTop + (if IsBeside then (ContentHeight - PreviewSize) / 2 else 0)
			)
			nodes.PreviewFrame.Size = UDim2.fromOffset(PreviewSize, PreviewSize)
			nodes.Details.Position = UDim2.fromOffset(if IsBeside then RightX + PreviewSize + 16 else RightX + 8, StatsTop)
			nodes.Details.Size = UDim2.fromOffset(if IsBeside then RightWidth - PreviewSize - 24 else RightWidth - 16, RowHeight * Slots)
			nodes.Title.Position = UDim2.fromOffset(if IsBeside then -PreviewSize - 8 else 0, SelectedTop + 2 - StatsTop)
			nodes.Title.Size = UDim2.fromOffset(RightWidth - 16, 20)
			nodes.ActionFrame.Position, nodes.ActionFrame.Size = UDim2.fromOffset(RightX + 8, ActionY), UDim2.fromOffset(RightWidth - 16, 44)
			nodes.CloseFrame.AnchorPoint = Vector2.new(1, 0)
			nodes.CloseFrame.Position, nodes.CloseFrame.Size = UDim2.new(1, -12, 0, 6), UDim2.fromOffset(44, 44)
			nodes.Close.Size = UDim2.fromScale(1, 1)
			nodes.Tabs.Position, nodes.Tabs.Size = UDim2.fromOffset(20, Height - 58), UDim2.fromOffset(Width - 40, 44)

			for Index, Row: StatRowUi in ipairs(StatRows) do
				const RowWidth = nodes.Details.Size.X.Offset
				Row.frame.Position, Row.frame.Size = UDim2.fromOffset(0, (Index - 1) * RowHeight), UDim2.fromOffset(RowWidth, RowHeight)
				const BarHeight = math.clamp(RowHeight - 16, 6, 10)
				const LabelHeight = math.min(20, RowHeight - BarHeight - 2)
				const GroupTop = (RowHeight - LabelHeight - BarHeight - 2) / 2
				Row.label.Position, Row.label.Size = UDim2.fromOffset(0, GroupTop), UDim2.fromOffset(RowWidth, LabelHeight)
				Row.label.TextSize = if IsBeside then 12 else 16
				const BarWidth = math.min(112, RowWidth)
				Row.empty.Position, Row.empty.Size = UDim2.fromOffset((RowWidth - BarWidth) / 2, GroupTop + LabelHeight + 2), UDim2.fromOffset(BarWidth, BarHeight)
				Row.clip.Position, Row.clip.Size = Row.empty.Position, UDim2.fromOffset(BarWidth * Row.fraction, BarHeight)
				Row.fill.Size = UDim2.fromOffset(BarWidth, BarHeight)
			end
			ModeHint.Position, ModeHint.Size = UDim2.fromOffset(0, RowHeight * StatCount), UDim2.new(1, 0, 0, RowHeight)
			ModeHint.TextSize = if IsBeside then 12 else 14
		end

		nodes.Grid.HorizontalAlignment = if IsCompact then Enum.HorizontalAlignment.Center else Enum.HorizontalAlignment.Left

		const BoosterDef = if SelectedItem and SelectedItem.category == "Boosters" then BoosterCatalog.Entries[SelectedItem.id] else nil
		if BoosterDef then
			ModeHint.Text = if BoosterDef.Group == "Regular" then "Hold to boost" elseif IsCompact then "Tap to burn" else "Press once to burn"
		end

		nodes.Cost.Visible = not IsCompact and isGearShop and SelectedItem ~= nil and SelectedItem.priceText ~= ""
		UpdateActionCaption(SelectedItem)
		Action.Size = if IsCompact then UDim2.fromScale(1, 1) else UDim2.new(1, -12, 1, -10)

		for _, TabChild: Instance in ipairs(nodes.Tabs:GetChildren()) do
			if not TabChild:IsA("GuiButton") then
				continue
			end
			const SavedTab = DesktopLayouts[TabChild]
			if IsCompact then
				TabChild.AnchorPoint = Vector2.new(0, 0)
				TabChild.Position = UDim2.new(if TabChild.Name == "Gliders" then 0 else 0.5, if TabChild.Name == "Gliders" then 0 else 4, 0, 0)
				TabChild.Size = UDim2.new(0.5, -4, 1, 0)
			elseif SavedTab then
				TabChild.Position, TabChild.Size, TabChild.AnchorPoint = SavedTab.position, SavedTab.size, SavedTab.anchor
			end
			if TabChild:IsA("ImageButton") and SavedTab then
				TabChild.Image, TabChild.BackgroundTransparency, TabChild.BackgroundColor3 = SavedTab.image, SavedTab.transparency, SavedTab.color
			end
		end

		for _, Record: CardRecord in pairs(CardRecords) do
			const Hitbox = Record.card:FindFirstChild("CommonButton")
			if Hitbox and Hitbox:IsA("ImageButton") then
				Hitbox.Size = if IsCompact then UDim2.fromScale(1, 1) else UDim2.fromOffset(116, 128)
			end
		end
	end

	const function RegisterTabDesktopLayout(Tab: GuiButton)
		DesktopLayouts[Tab] = SnapshotGuiObject(Tab)
	end

	return {
		Action = Action, SetActionState = widgets.SetActionState, UpdateActionCaption = UpdateActionCaption,
		EmptyLabel = widgets.EmptyLabel, StatRows = StatRows, ModeHint = ModeHint,
		ResizeEquipment = ResizeEquipment, RegisterTabDesktopLayout = RegisterTabDesktopLayout,
	}
end

return GameUiEquipmentReflowHelper
