--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const Utilities = Shared:WaitForChild("Utilities") :: Folder

-- Libraries --
const EggPetPools = require(Utilities:WaitForChild("EggsPets"):WaitForChild("info"):WaitForChild("EggPetPools"))
const RusticAssets = require(Utilities:WaitForChild("UI"):WaitForChild("Core"):WaitForChild("RusticAssets"))

-- Configs --
const ZONE_NAMES = table.freeze({ "Grasslands", "Desert", "Mountains", "Ocean" })
const TRAIL_NAMES = table.freeze({ "Purple trail", "Red trail", "Gold trail", "Rainbow trail" })
const RARITY_COLORS = table.freeze({
	Common = Color3.fromRGB(49, 141, 131),
	Rare = Color3.fromRGB(88, 142, 172),
	Epic = Color3.fromRGB(152, 119, 164),
	Legendary = Color3.fromRGB(229, 170, 65),
	Mythic = Color3.fromRGB(219, 104, 76),
	Divine = Color3.fromRGB(176, 75, 255),
})

const OCTAGON_VERTICES = table.freeze({
	Vector2.new(0.22, 0.04),
	Vector2.new(0.78, 0.04),
	Vector2.new(0.96, 0.22),
	Vector2.new(0.96, 0.78),
	Vector2.new(0.78, 0.96),
	Vector2.new(0.22, 0.96),
	Vector2.new(0.04, 0.78),
	Vector2.new(0.04, 0.22),
})

export type PetCard = {
	button: ImageButton,
	image: ImageLabel,
	imageSlot: Frame,
	label: TextLabel,
	stroke: UIStroke,
	zone: number,
}

export type RewardControls = {
	RewardButton: ImageButton,
	EquippedOutline: Frame,
	GuideArrow: ImageLabel,
	RewardBonus: TextLabel,
}

-- Tables --
const PetIndexCardsHelper = {
	ZONE_NAMES = ZONE_NAMES,
	TRAIL_NAMES = TRAIL_NAMES,
	RARITY_COLORS = RARITY_COLORS,
}

-- Local Functions --
const function CreateCaption(Parent: Instance, Name: string): TextLabel
	const Label = Instance.new("TextLabel")
	Label.Name, Label.BackgroundTransparency = Name, 1
	Label.TextColor3, Label.Font = Color3.fromRGB(255, 241, 211), Enum.Font.FredokaOne
	Label.TextSize, Label.TextWrapped = 14, true
	Label.TextStrokeColor3, Label.TextStrokeTransparency = Color3.new(0, 0, 0), 0
	Label.Parent = Parent
	return Label
end

-- Functions --

-- ============================================================================
-- 1. REWARD CONTROLS & ZONE CARD CONSTRUCTION
-- ============================================================================

--[=[
	Constructs the zone trail reward badge, octagon equipped outline, and guide arrow inside ZoneReward.
	@param rewardPanel ZoneReward container Frame.
	@param rewardText ZoneRewardText label.
	@param cleanup Owning Janitor.
	@return RewardControls references.
]=]
function PetIndexCardsHelper.buildRewardControls(
	rewardPanel: Frame,
	rewardText: TextLabel,
	cleanup: any
): RewardControls
	const OldLocked = rewardPanel:FindFirstChild("ZoneRewardLocked")
	if OldLocked then
		OldLocked:Destroy()
	end

	const RewardButton = Instance.new("ImageButton")
	RewardButton.Name, RewardButton.BackgroundTransparency = "TrailReward", 1
	RewardButton.Position, RewardButton.Size = UDim2.fromOffset(8, 46), UDim2.fromOffset(96, 96)
	RewardButton.ScaleType, RewardButton.AutoButtonColor = Enum.ScaleType.Fit, false
	RewardButton.ZIndex, RewardButton.Parent = rewardText.ZIndex + 1, rewardPanel
	cleanup:Add(RewardButton)

	const EquippedOutline = Instance.new("Frame")
	EquippedOutline.Name, EquippedOutline.BackgroundTransparency = "EquippedOctagon", 1
	EquippedOutline.Size = UDim2.fromScale(1, 1)
	EquippedOutline.Active, EquippedOutline.Selectable, EquippedOutline.Interactable = false, false, false
	EquippedOutline.ZIndex, EquippedOutline.Parent = RewardButton.ZIndex + 2, RewardButton

	for Index, FirstVertex: Vector2 in ipairs(OCTAGON_VERTICES) do
		const SecondVertex = OCTAGON_VERTICES[(Index % #OCTAGON_VERTICES) + 1]
		const Delta, Middle = SecondVertex - FirstVertex, (FirstVertex + SecondVertex) / 2
		const Edge = Instance.new("Frame")
		Edge.Name, Edge.BorderSizePixel = `Edge{Index}`, 0
		Edge.AnchorPoint, Edge.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(Middle.X, Middle.Y)
		Edge.Size, Edge.Rotation = UDim2.new(Delta.Magnitude, 2, 0, 3), math.deg(math.atan2(Delta.Y, Delta.X))
		Edge.BackgroundColor3, Edge.ZIndex = Color3.fromRGB(35, 205, 255), EquippedOutline.ZIndex
		Edge.Active, Edge.Selectable, Edge.Interactable = false, false, false
		Edge.Parent = EquippedOutline
	end

	const GuideArrow = Instance.new("ImageLabel")
	GuideArrow.Name, GuideArrow.BackgroundTransparency = "TrailGuideArrow", 1
	GuideArrow.Image, GuideArrow.ScaleType = RusticAssets.GuidanceArrow, Enum.ScaleType.Fit
	GuideArrow.AnchorPoint, GuideArrow.Size = Vector2.new(0.5, 1), UDim2.fromOffset(32, 34)
	GuideArrow.Position, GuideArrow.Visible, GuideArrow.Rotation = UDim2.new(1.18, 0, 0.5, -2), false, 30
	GuideArrow.Active, GuideArrow.Selectable, GuideArrow.Interactable = false, false, false
	GuideArrow.ZIndex, GuideArrow.Parent = RewardButton.ZIndex + 4, RewardButton

	const RewardBonus = CreateCaption(RewardButton, "SpeedBonus")
	RewardBonus.Position, RewardBonus.Size = UDim2.fromOffset(2, 62), UDim2.fromOffset(92, 34)
	RewardBonus.TextColor3, RewardBonus.ZIndex = Color3.fromRGB(110, 255, 100), RewardButton.ZIndex + 1

	rewardText.Position, rewardText.Size = UDim2.fromOffset(108, 43), UDim2.fromOffset(100, 102)
	rewardText.TextSize, rewardText.TextWrapped = 14, true
	rewardText.TextXAlignment, rewardText.TextYAlignment = Enum.TextXAlignment.Center, Enum.TextYAlignment.Center

	return {
		RewardButton = RewardButton,
		EquippedOutline = EquippedOutline,
		GuideArrow = GuideArrow,
		RewardBonus = RewardBonus,
	}
end

--[=[
	Populates zone sections and pet cards inside the PetList ScrollingFrame.
	@param list PetList ScrollingFrame.
	@param cleanup Owning Janitor.
	@param onSelect Callback invoked with petName when a card is activated.
	@return Cards map, zone header labels array, and zone section frames array.
]=]
function PetIndexCardsHelper.buildZoneCards(
	list: ScrollingFrame,
	cleanup: any,
	onSelect: (petName: string) -> ()
): ({ [string]: PetCard }, { TextLabel }, { Frame })
	const Cards = {} :: { [string]: PetCard }
	const Headers = {} :: { TextLabel }
	const Sections = {} :: { Frame }

	const CardsMap = RusticAssets.Cards :: { [string]: string }
	const StatesMap = RusticAssets.States :: { [string]: { Hover: string, Pressed: string } }
	const PetsArtMap = RusticAssets.Pets :: { [string]: any }

	for ZoneIndex, ZonePools in ipairs(EggPetPools.pools) do
		const Section = Instance.new("Frame")
		Section.Name, Section.LayoutOrder = ZONE_NAMES[ZoneIndex], ZoneIndex
		Section.Size, Section.AutomaticSize = UDim2.new(1, -8, 0, 0), Enum.AutomaticSize.Y
		Section.BackgroundTransparency, Section.Parent = 1, list
		cleanup:Add(Section)
		Sections[ZoneIndex] = Section

		const Header = CreateCaption(Section, "ZoneProgress")
		Header.ZIndex = list.ZIndex + 1
		Header.Position, Header.Size = UDim2.fromOffset(132, 0), UDim2.new(1, -132, 0, 34)
		Header.TextXAlignment = Enum.TextXAlignment.Left
		Header.TextStrokeTransparency, Header.TextColor3 = 1, Color3.fromRGB(69, 44, 29)
		Headers[ZoneIndex] = Header

		const Plaque = Instance.new("ImageLabel")
		Plaque.Name, Plaque.BackgroundTransparency = "ZonePlaque", 1
		Plaque.Size, Plaque.Image, Plaque.ZIndex = UDim2.fromOffset(120, 34), RusticAssets.Zones[ZoneIndex], Header.ZIndex
		Plaque.Parent = Section

		const Holder = Instance.new("Frame")
		Holder.Name, Holder.Position = "Cards", UDim2.fromOffset(0, 40)
		Holder.Size, Holder.AutomaticSize = UDim2.fromScale(1, 0), Enum.AutomaticSize.Y
		Holder.BackgroundTransparency, Holder.Parent = 1, Section

		const Grid = Instance.new("UIGridLayout")
		Grid.CellSize, Grid.CellPadding = UDim2.fromOffset(116, 128), UDim2.fromOffset(8, 8)
		Grid.FillDirectionMaxCells, Grid.SortOrder, Grid.Parent = 5, Enum.SortOrder.LayoutOrder, Holder

		local CardOrder = 0
		for _, Pool in ipairs(ZonePools) do
			for _, PetName: string in ipairs(Pool) do
				CardOrder += 1
				const Definition = EggPetPools.pets[PetName]
				assert(PetsArtMap[PetName], `Missing pet index art for {PetName}`)
				const Rarity = Definition.rarity
				const CardImage = assert(CardsMap[Rarity], `Missing {Rarity} index card`)

				const Button = Instance.new("ImageButton")
				Button.Name, Button.LayoutOrder, Button.Image = PetName, CardOrder, CardImage
				Button.HoverImage, Button.PressedImage = StatesMap[Rarity].Hover, StatesMap[Rarity].Pressed
				Button.BackgroundTransparency, Button.AutoButtonColor = 1, false
				Button.ZIndex = list.ZIndex + 1
				Button:SetAttribute("PetName", PetName)
				Button.Parent = Holder

				const Label = CreateCaption(Button, "PetName")
				Label.Position, Label.Size = UDim2.fromOffset(3, 4), UDim2.new(1, -6, 0, 25)
				Label.TextSize, Label.ZIndex = 12, Button.ZIndex + 2

				const ImageSlot = Instance.new("Frame")
				ImageSlot.Name, ImageSlot.BackgroundTransparency = "PetImageSlot", 1
				ImageSlot.Position, ImageSlot.Size = UDim2.fromOffset(9, 30), UDim2.new(1, -18, 0, 78)
				ImageSlot.Parent = Button

				const Image = Instance.new("ImageLabel")
				Image.Name, Image.BackgroundTransparency = "PetImage", 1
				Image.AnchorPoint, Image.Position = Vector2.new(0.5, 0.5), UDim2.new(0.5, 0, 0.5, -8)
				Image.Size = UDim2.fromScale(1.2, 1.2)
				Image.ScaleType, Image.ZIndex, Image.Parent = Enum.ScaleType.Fit, Button.ZIndex + 1, ImageSlot

				const Stroke = Instance.new("UIStroke")
				Stroke.Thickness, Stroke.Color, Stroke.Enabled, Stroke.Parent = 2, Color3.fromRGB(255, 224, 131), false, Button

				Cards[PetName] = {
					button = Button,
					image = Image,
					imageSlot = ImageSlot,
					label = Label,
					stroke = Stroke,
					zone = ZoneIndex,
				}
				cleanup:Add(Button.Activated:Connect(function()
					onSelect(PetName)
				end))
			end
		end

		Section:SetAttribute("TotalCount", CardOrder)
	end

	return Cards, Headers, Sections
end

return PetIndexCardsHelper
