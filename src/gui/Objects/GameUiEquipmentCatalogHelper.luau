--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const Packages = ReplicatedStorage:WaitForChild("Packages") :: Folder
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const Utilities = Shared:WaitForChild("Utilities") :: Folder
const EconomyCore = Utilities:WaitForChild("Economy"):WaitForChild("Core") :: Folder

-- Libraries --
const Janitor = require(Packages:WaitForChild("Janitor"))
const OnboardingRules = require(EconomyCore:WaitForChild("OnboardingRules"))
const UpgradeEconomy = require(EconomyCore:WaitForChild("UpgradeEconomy"))
const RusticAssets = require(Utilities:WaitForChild("UI"):WaitForChild("Core"):WaitForChild("RusticAssets"))
const UiAssets = require(script.Parent:WaitForChild("UiAssets"))
const GameUiCommonHelper = require(script.Parent:WaitForChild("GameUiCommonHelper"))
const GameUiEquipmentLayoutHelper = require(script.Parent:WaitForChild("GameUiEquipmentLayoutHelper"))
const GameUiEquipmentSelectionHelper = require(script.Parent:WaitForChild("GameUiEquipmentSelectionHelper"))

-- Configs --
type Category = GameUiCommonHelper.Category
type Equipment = GameUiCommonHelper.Equipment
type CardRecord = GameUiCommonHelper.CardRecord
type EquipmentNodes = GameUiEquipmentLayoutHelper.EquipmentNodes
type EquipmentChrome = GameUiEquipmentLayoutHelper.EquipmentChrome

-- Tables --
const GameUiEquipmentCatalogHelper = {
	renderSelection = GameUiEquipmentSelectionHelper.renderSelection,
}

-- Functions --

-- ============================================================================
-- 1. CATALOG CARD RECONCILIATION
-- ============================================================================

--[=[
	Reconciles the ScrollingFrame equipment cards for the active category and updates selectedEquipmentAtom.
	@param nodes EquipmentNodes hierarchy.
	@param chrome EquipmentChrome handle.
	@param cardsJanitor Sub-Janitor owning individual card scopes by item ID.
	@param isGearShop True when rendering GearShopGui.
	@param cardRecords Active card record dictionary.
	@param category Current Category value.
	@param items Snapshot array of Equipment entries.
	@param selectedAtom Charm atom holding current Equipment?.
	@param onCardActivated Callback invoked when a card hitbox is clicked.
]=]
function GameUiEquipmentCatalogHelper.renderCatalog(
	nodes: EquipmentNodes,
	chrome: EquipmentChrome,
	cardsJanitor: any,
	isGearShop: boolean,
	cardRecords: { [string]: CardRecord },
	category: Category,
	items: { Equipment },
	selectedAtom: any,
	onCardActivated: (item: Equipment) -> ()
)
	for _, TabChild: Instance in ipairs(nodes.Tabs:GetChildren()) do
		const Indicator = TabChild:FindFirstChild("SelectedMarker")
		if Indicator and Indicator:IsA("Frame") then
			Indicator.Visible = TabChild.Name == category
			TabChild:SetAttribute("Selected", Indicator.Visible)
		end
	end

	const CurrentSelected = selectedAtom() :: Equipment?
	const SelectedId = if CurrentSelected then CurrentSelected.id else nil
	const Retained = {} :: { [string]: boolean }
	local NextSelection: Equipment? = nil
	local RowOrder = 0

	const CardsMap = RusticAssets.Cards :: { [string]: string }
	const StatesMap = RusticAssets.States :: { [string]: { Hover: string, Pressed: string } }
	const GearItemsMap = RusticAssets.GearItems :: { [string]: { previewBounds: Rect } }

	const function AddItemCard(Item: Equipment)
		local Record = cardRecords[Item.id]
		if not Record then
			const Owned = Janitor.new()
			cardsJanitor:Add(Owned, "Destroy", Item.id)
			const ClonedCard = Owned:Add(nodes.Template:Clone()) :: GuiObject

			const Highlight = Instance.new("Frame")
			Highlight.Name, Highlight.BackgroundTransparency = "SelectionHighlight", 1
			Highlight.Position, Highlight.Size = UDim2.fromOffset(0, 0), UDim2.fromScale(1, 1)
			Highlight.Visible, Highlight.ZIndex, Highlight.Parent = false, 11, ClonedCard

			const Corner = Instance.new("UICorner")
			Corner.CornerRadius, Corner.Parent = UDim.new(0, 7), Highlight

			const Outline = Instance.new("UIStroke")
			Outline.Color, Outline.Thickness, Outline.Parent = Color3.new(), 6, Highlight

			const Gold = Highlight:Clone()
			Gold.Name, Gold.Visible, Gold.ZIndex, Gold.Parent = "SelectionColor", true, 12, Highlight
			const GoldStroke = Gold:FindFirstChildWhichIsA("UIStroke")
			if GoldStroke then
				GoldStroke.Color, GoldStroke.Thickness = Color3.fromRGB(255, 221, 114), 4
			end

			const StatusLabel = GameUiCommonHelper.createText(ClonedCard, "Ownership", "")
			StatusLabel.Position, StatusLabel.Size = UDim2.fromOffset(10, 106), UDim2.fromOffset(96, 12)
			StatusLabel.Font, StatusLabel.TextScaled, StatusLabel.TextSize = Enum.Font.FredokaOne, false, 11
			StatusLabel.TextStrokeColor3, StatusLabel.TextStrokeTransparency = Color3.fromRGB(48, 36, 25), 0

			const Created: CardRecord = {
				card = ClonedCard,
				owned = Owned,
				item = Item,
				highlight = Highlight,
				status = StatusLabel,
			}
			Record = Created
			cardRecords[Item.id] = Created

			const Hitbox = ClonedCard:FindFirstChild("CommonButton") :: ImageButton
			Hitbox:SetAttribute("HoverTargetParent", true)
			Owned:Add(Hitbox.Activated:Connect(function()
				onCardActivated(Created.item)
			end))
		end

		Record.item = Item
		Retained[Item.id] = true

		const CardObject = Record.card :: GuiObject
		CardObject.Name, CardObject.Visible = "CatalogItem", true
		CardObject.LayoutOrder, CardObject.AnchorPoint = RowOrder, Vector2.zero
		CardObject:SetAttribute("GearId", Item.id)
		CardObject:SetAttribute("Owned", Item.owned)
		CardObject:SetAttribute("Equipped", Item.equipped)
		CardObject:SetAttribute("Rarity", Item.rarity)

		Record.highlight.Size = if Item.rarity == "Divine"
			then UDim2.fromScale(1, 504 / 512)
			else UDim2.fromScale(232 / 240, 252 / 264)
		Record.status.Text = if Item.equipped
			then "Equipped"
			elseif not Item.owned and isGearShop then Item.priceText
			else ""
		Record.status.Visible = Record.status.Text ~= ""

		const ShowPrice = not Item.owned and isGearShop
		Record.status.TextSize = if ShowPrice then 27.5 else 11
		Record.status.Position = UDim2.fromOffset(10, if ShowPrice then 85 else 106)
		Record.status.Size = UDim2.fromOffset(96, if ShowPrice then 33 else 12)
		Record.status.TextXAlignment = if ShowPrice then Enum.TextXAlignment.Right else Enum.TextXAlignment.Center
		Record.status.TextColor3 = if Item.owned then Color3.fromRGB(198, 255, 151) else Color3.fromRGB(255, 241, 211)

		const CardTitle = CardObject:FindFirstChild("WeaponNameLabel") :: TextLabel
		CardTitle.Text, CardTitle.Font, CardTitle.TextSize = Item.name, Enum.Font.FredokaOne, 16
		CardTitle.TextScaled, CardTitle.TextWrapped = false, true
		CardTitle.TextColor3, CardTitle.TextStrokeColor3, CardTitle.TextStrokeTransparency =
			Color3.fromRGB(255, 241, 211), Color3.new(), 0
		CardTitle.AnchorPoint, CardTitle.Position, CardTitle.Size = Vector2.zero, UDim2.fromOffset(12, 8), UDim2.fromOffset(92, 34)

		const Hitbox = CardObject:FindFirstChild("CommonButton") :: ImageButton
		Hitbox.Active = true
		if Item.rarity and CardsMap[Item.rarity] then
			Hitbox.Image, Hitbox.HoverImage, Hitbox.PressedImage =
				CardsMap[Item.rarity], StatesMap[Item.rarity].Hover, StatesMap[Item.rarity].Pressed
		end

		const CardImage = Hitbox:FindFirstChild("WeaponImageLabel") :: ImageLabel
		CardImage.ScaleType = Enum.ScaleType.Fit
		const ImagePixels = if Item.id == "ExtinguisherJetpack" then 66 else 72
		CardImage.Position = UDim2.fromOffset((116 - ImagePixels) / 2, 44 + (72 - ImagePixels) / 2)
		CardImage.Size = UDim2.fromOffset(ImagePixels, ImagePixels)
		if Item.category == "Gliders" and GearItemsMap[Item.id] then
			const Bounds = GearItemsMap[Item.id].previewBounds
			CardImage.ImageRectOffset, CardImage.ImageRectSize = Bounds.Min, Bounds.Max - Bounds.Min
			CardImage.Position, CardImage.Size = UDim2.fromOffset(12, 42), UDim2.fromOffset(92, 70)
		end

		UiAssets.setImage(CardImage, if Item.owned then Item.image else (Item.lockedImage or Item.image), Record.owned)
		CardImage.Visible = Item.image ~= ""
		if Item.image == "" then
			CardTitle.AnchorPoint, CardTitle.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
			CardTitle.Size, CardTitle.ZIndex = UDim2.fromScale(0.9, 0.8), Hitbox.ZIndex + 1
			CardTitle.TextXAlignment, CardTitle.TextYAlignment = Enum.TextXAlignment.Center, Enum.TextYAlignment.Center
			local Constraint = CardTitle:FindFirstChildWhichIsA("UITextSizeConstraint")
			if not Constraint then
				const NewConstraint = Instance.new("UITextSizeConstraint")
				NewConstraint.Parent = CardTitle
				Constraint = NewConstraint
			end
			Constraint.MaxTextSize = 40
		end

		CardObject.Parent = nodes.List
		RowOrder += 1
	end

	local FallbackSelection: Equipment? = nil
	local OrderedItems = items
	const RawStage = Players.LocalPlayer:GetAttribute("OnboardingStage")
	const StageString = if type(RawStage) == "string" then RawStage else ""
	if isGearShop then
		OrderedItems = table.clone(OrderedItems)
		const StageArg: string? = if type(RawStage) == "string" then RawStage else nil
		table.sort(OrderedItems, function(First: Equipment, Second: Equipment): boolean
			if First.category ~= Second.category then
				return First.category < Second.category
			end
			const FirstCost = UpgradeEconomy.gearCost(string.lower(First.category), First.id, StageArg) or 0
			const SecondCost = UpgradeEconomy.gearCost(string.lower(Second.category), Second.id, StageArg) or 0
			return if FirstCost == SecondCost then First.id < Second.id else FirstCost < SecondCost
		end)
	end

	for _, Item: Equipment in ipairs(OrderedItems) do
		const IsAllowed = not isGearShop or OnboardingRules.allowedGear(StageString, string.lower(Item.category), Item.id)
		if IsAllowed and Item.category == category and (isGearShop or Item.owned) then
			AddItemCard(Item)
			if not FallbackSelection or Item.equipped then
				FallbackSelection = Item
			end
			if Item.id == SelectedId then
				NextSelection = Item
			end
		end
	end

	for ItemId: string in pairs(cardRecords) do
		if not Retained[ItemId] then
			cardsJanitor:Remove(ItemId)
			cardRecords[ItemId] = nil
		end
	end

	const FinalSelection = NextSelection or FallbackSelection
	selectedAtom(FinalSelection)
	nodes.List.CanvasSize = UDim2.fromOffset(0, 0)
	chrome.EmptyLabel.Visible = RowOrder == 0
	chrome.ResizeEquipment(FinalSelection, cardRecords)
end

return GameUiEquipmentCatalogHelper
