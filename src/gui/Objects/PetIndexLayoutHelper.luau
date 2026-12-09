--!strict
--!native
--!optimize 2

-- Services --
const UserInputService = game:GetService("UserInputService") :: UserInputService

-- Libraries --
const PetIndexCardsHelper = require(script.Parent:WaitForChild("PetIndexCardsHelper"))

-- Configs --
export type PetCard = PetIndexCardsHelper.PetCard
export type RewardControls = PetIndexCardsHelper.RewardControls

export type IndexTree = {
	Root: Frame,
	List: ScrollingFrame,
	Preview: Frame,
	PreviewImage: ImageLabel,
	PreviewName: TextLabel,
	PreviewRarity: TextLabel,
	PreviewZone: TextLabel,
	Footer: TextLabel,
	Close: GuiButton,
	RewardPanel: Frame,
	RewardTitle: TextLabel,
	RewardText: TextLabel,
}

-- Tables --
const PetIndexLayoutHelper = {
	ZONE_NAMES = PetIndexCardsHelper.ZONE_NAMES,
	TRAIL_NAMES = PetIndexCardsHelper.TRAIL_NAMES,
	RARITY_COLORS = PetIndexCardsHelper.RARITY_COLORS,
	buildRewardControls = PetIndexCardsHelper.buildRewardControls,
	buildZoneCards = PetIndexCardsHelper.buildZoneCards,
}

-- Functions --

-- ============================================================================
-- 1. RESPONSIVE COMPACT / PORTRAIT REFLOW
-- ============================================================================

--[=[
	Binds responsive compact/portrait layout fitting and close-button hit sizing for PetIndexGui.
	@param gui PetIndexGui ScreenGui.
	@param tree Resolved IndexTree references.
	@param controls RewardControls references.
	@param cards Map of PetCard entries.
	@param cleanup Owning Janitor.
	@param isDestroyed Query returning true after controller teardown.
	@param onLayoutApplied Callback invoked with condensedReward flag to refresh preview text.
]=]
function PetIndexLayoutHelper.bindResponsiveLayout(
	gui: ScreenGui,
	tree: IndexTree,
	controls: RewardControls,
	cards: { [string]: PetCard },
	cleanup: any,
	isDestroyed: () -> boolean,
	onLayoutApplied: (isCondensed: boolean) -> ()
)
	const OriginalLayoutFitted = gui:GetAttribute("LayoutFitted")
	const DesktopSaved = {} :: { [Instance]: { [string]: any } }
	const CloseOriginal = {
		anchor = tree.Close.AnchorPoint,
		position = tree.Close.Position,
		size = tree.Close.Size,
	}

	const function ApplyLayout(Item: Instance, Properties: { [string]: any })
		local Saved = DesktopSaved[Item]
		if not Saved then
			Saved = {}
			DesktopSaved[Item] = Saved
		end
		const DynamicItem = Item :: any
		for PropertyName: string, Value: any in pairs(Properties) do
			if Saved[PropertyName] == nil then
				Saved[PropertyName] = DynamicItem[PropertyName]
			end
			DynamicItem[PropertyName] = Value
		end
	end

	const function RestoreLayout()
		for Item, Properties: { [string]: any } in pairs(DesktopSaved) do
			const DynamicItem = Item :: any
			for PropertyName: string, Value: any in pairs(Properties) do
				DynamicItem[PropertyName] = Value
			end
		end
		table.clear(DesktopSaved)
	end

	const function IsCompactIndex(): boolean
		const Available = gui.AbsoluteSize
		return Available.X < 780 or Available.Y < 600 or (UserInputService.TouchEnabled and Available.Y > Available.X)
	end

	const function FitClose()
		if isDestroyed() then
			return
		end
		const ScaleFactor = tree.Root.AbsoluteSize.X / math.max(1, tree.Root.Size.X.Offset)
		if ScaleFactor <= 0 then
			return
		end
		const Compact = IsCompactIndex()
		const HitSize = math.max(if Compact then 48 else 0, math.ceil(44 / ScaleFactor))
		if Compact or HitSize > math.min(CloseOriginal.size.X.Offset, CloseOriginal.size.Y.Offset) then
			tree.Close.AnchorPoint, tree.Close.Position = Vector2.new(1, 0), UDim2.new(1, -8, 0, 4)
			tree.Close.Size = UDim2.fromOffset(HitSize, HitSize)
		else
			tree.Close.AnchorPoint, tree.Close.Position, tree.Close.Size =
				CloseOriginal.anchor, CloseOriginal.position, CloseOriginal.size
		end
	end

	const function FitIndex()
		const Available = gui.AbsoluteSize
		if Available.X <= 0 or Available.Y <= 0 then
			return
		end
		if not IsCompactIndex() then
			RestoreLayout()
			gui:SetAttribute("LayoutFitted", false)
			gui:SetAttribute("MenuScale", 0.8)
			FitClose()
			onLayoutApplied(false)
			return
		end

		const Width, Height = math.floor(math.min(960, Available.X - 16)), math.floor(Available.Y - 8)
		const IsLandscape = Width > Height
		const PortraitPreviewExtra = if not IsLandscape and Width >= 700 then 34 else 0
		const PortraitRewardExtra = if IsLandscape then 0 else math.clamp(Height - 480, 0, 54)
		const SideWidth = if IsLandscape then math.min(208, math.floor(Width * 0.36)) else Width - 40
		const ListWidth = if IsLandscape then Width - SideWidth - 60 else Width - 40
		const SideX = if IsLandscape then Width - SideWidth - 20 else 20
		const SideY = if IsLandscape then 54 else Height - 246 - PortraitRewardExtra - PortraitPreviewExtra
		const SideBottom = Height - (if IsLandscape then (if Height < 300 then 23 else 32) else 60)
		const PreviewHeight = if IsLandscape
			then (if Height < 300 then 84 else math.clamp(math.floor((SideBottom - SideY) * 0.43), 84, 160))
			else 94 + PortraitPreviewExtra
		const RewardY = SideY + PreviewHeight + 6
		const RewardHeight = SideBottom - RewardY
		const RewardTitleSize = math.clamp(math.floor(RewardHeight * 0.14), 12, 22)
		const RewardTextSize = math.clamp(math.floor(RewardHeight * 0.112), 10, 18)
		const TitleHeight, TextHeight = RewardTitleSize + 4, RewardTextSize * 2
		const BadgeSize = math.floor(math.min(SideWidth - 12, RewardHeight - TitleHeight - TextHeight - 6))
		const BadgeY = TitleHeight + 3
		const RewardTextY = BadgeY + BadgeSize + 1
		const PreviewArtSize = math.min(
			PreviewHeight - 8,
			if IsLandscape then math.floor(SideWidth * 0.46) elseif PortraitPreviewExtra > 0 then 112 else 72
		)
		const PreviewTextX = PreviewArtSize + 16

		gui:SetAttribute("LayoutFitted", true)
		ApplyLayout(tree.Root, { Size = UDim2.fromOffset(Width, Height) })

		const Artwork = tree.Root:FindFirstChild("Artwork")
		if Artwork and Artwork:IsA("ImageLabel") then
			ApplyLayout(Artwork, {
				Size = UDim2.fromScale(1, 1),
				ScaleType = Enum.ScaleType.Slice,
				SliceCenter = Rect.new(245, 70, 987, 645),
				SliceScale = 0.65,
			})
		end

		const ListHeight = if IsLandscape then Height - 114 else Height - 308 - PortraitRewardExtra - PortraitPreviewExtra
		ApplyLayout(tree.List, { Position = UDim2.fromOffset(20, 54), Size = UDim2.fromOffset(ListWidth, ListHeight) })
		ApplyLayout(tree.Preview, { Position = UDim2.fromOffset(SideX, SideY), Size = UDim2.fromOffset(SideWidth, PreviewHeight) })
		ApplyLayout(tree.PreviewImage, {
			Position = UDim2.fromOffset(8 + PreviewArtSize / 2, PreviewHeight / 2),
			Size = UDim2.fromOffset(PreviewArtSize, PreviewArtSize),
		})
		ApplyLayout(tree.PreviewName, {
			Position = UDim2.fromOffset(PreviewTextX, 4),
			Size = UDim2.new(1, -PreviewTextX - 4, 0, PreviewHeight - 44),
			TextSize = if PreviewHeight < 90 then 12 else 14,
			TextWrapped = true,
		})
		ApplyLayout(tree.PreviewRarity, {
			Position = UDim2.fromOffset(PreviewTextX, PreviewHeight - 38),
			Size = UDim2.new(1, -PreviewTextX - 4, 0, 16),
			TextSize = 13,
		})
		ApplyLayout(tree.PreviewZone, {
			Position = UDim2.fromOffset(PreviewTextX, PreviewHeight - 20),
			Size = UDim2.new(1, -PreviewTextX - 4, 0, 18),
			TextSize = 12,
		})
		ApplyLayout(tree.RewardPanel, { Position = UDim2.fromOffset(SideX, RewardY), Size = UDim2.fromOffset(SideWidth, RewardHeight) })
		ApplyLayout(tree.RewardTitle, {
			Position = UDim2.fromOffset(4, 2),
			Size = UDim2.new(1, -8, 0, TitleHeight),
			TextSize = RewardTitleSize,
		})
		ApplyLayout(controls.RewardButton, {
			Position = UDim2.new(0.5, -BadgeSize / 2, 0, BadgeY),
			Size = UDim2.fromOffset(BadgeSize, BadgeSize),
		})
		const BonusY = math.floor(BadgeSize * 0.54)
		ApplyLayout(controls.RewardBonus, {
			Position = UDim2.fromOffset(0, BonusY),
			Size = UDim2.fromOffset(BadgeSize, BadgeSize - BonusY),
			TextSize = math.max(10, math.floor(BadgeSize * 0.22)),
		})
		ApplyLayout(tree.RewardText, {
			Position = UDim2.fromOffset(6, RewardTextY),
			Size = UDim2.new(1, -12, 0, TextHeight),
			TextSize = RewardTextSize,
		})
		ApplyLayout(tree.Footer, {
			Position = UDim2.fromOffset(20, Height - 54),
			Size = UDim2.fromOffset(ListWidth, 20),
			BackgroundTransparency = 1,
			TextSize = 14,
		})

		const FooterHint = tree.Footer:FindFirstChild("Hint")
		if FooterHint and FooterHint:IsA("GuiObject") then
			ApplyLayout(FooterHint, { Visible = false })
		end

		const Columns = math.max(1, math.min(5, math.floor(ListWidth / 84)))
		const CellWidth = math.floor(math.min(116, (ListWidth - 8 - (Columns - 1) * 8) / Columns))
		for _, Section: Instance in ipairs(tree.List:GetChildren()) do
			const Holder = Section:FindFirstChild("Cards")
			const Grid = if Holder then Holder:FindFirstChildWhichIsA("UIGridLayout") else nil
			if Grid then
				ApplyLayout(Grid, { CellSize = UDim2.fromOffset(CellWidth, math.round(CellWidth * 128 / 116)) })
			end
		end
		for _, Card: PetCard in pairs(cards) do
			ApplyLayout(Card.label, { Position = UDim2.fromOffset(3, 2), Size = UDim2.new(1, -6, 0, 26) })
			ApplyLayout(Card.imageSlot, { Position = UDim2.fromOffset(6, 30), Size = UDim2.new(1, -12, 1, -34) })
		end

		gui:SetAttribute("MenuScale", 1)
		FitClose()
		onLayoutApplied(true)
	end

	cleanup:Add(gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(FitIndex))
	cleanup:Add(UserInputService:GetPropertyChangedSignal("TouchEnabled"):Connect(FitIndex))
	cleanup:Add(tree.Root:GetPropertyChangedSignal("AbsoluteSize"):Connect(FitClose))
	cleanup:Add(function()
		RestoreLayout()
		gui:SetAttribute("LayoutFitted", OriginalLayoutFitted)
		tree.Close.AnchorPoint, tree.Close.Position, tree.Close.Size =
			CloseOriginal.anchor, CloseOriginal.position, CloseOriginal.size
	end, true)
	FitIndex()
end

return PetIndexLayoutHelper
