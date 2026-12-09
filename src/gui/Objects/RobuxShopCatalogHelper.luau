--!strict
--!native
--!optimize 2

-- Services --
const MarketplaceService = game:GetService("MarketplaceService") :: MarketplaceService
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const Utilities = Shared:WaitForChild("Utilities") :: Folder

-- Libraries --
const SystemsConfigs = require(Shared:WaitForChild("SystemsConfigs"))
const RusticAssets = require(Utilities:WaitForChild("UI"):WaitForChild("Core"):WaitForChild("RusticAssets"))
const RobuxShopWidgetsHelper = require(script.Parent:WaitForChild("RobuxShopWidgetsHelper"))
const RobuxShopHeroHelper = require(script.Parent:WaitForChild("RobuxShopHeroHelper"))
const RobuxShopResizeHelper = require(script.Parent:WaitForChild("RobuxShopResizeHelper"))

-- Configs --
type Offer = RobuxShopWidgetsHelper.Offer
type OfferRow = RobuxShopWidgetsHelper.OfferRow
type OfferGroup = RobuxShopWidgetsHelper.OfferGroup
export type CatalogUi = RobuxShopResizeHelper.CatalogUi

const CATALOG = SystemsConfigs.Monetization
const SHOP_ART = RobuxShopWidgetsHelper.SHOP_ART
const GROUP_KINDS = table.freeze({ "Pass", "Coins" })
const PRICE_KINDS = table.freeze({ "Self", "Gift" })
const DEFAULT_COIN_COLORS = table.freeze({ Color3.fromRGB(166, 235, 91), Color3.fromRGB(42, 146, 75) })
const PASS_COLORS: { [string]: { Color3 } } = table.freeze({
	Growth = table.freeze({ Color3.fromRGB(255, 205, 129), Color3.fromRGB(123, 214, 231) }),
	Money = table.freeze({ Color3.fromRGB(166, 235, 91), Color3.fromRGB(255, 237, 141) }),
	LuckGain = table.freeze({ Color3.fromRGB(214, 159, 255), Color3.fromRGB(128, 225, 178) }),
})

-- Tables --
const RobuxShopCatalogHelper = {
	resizeCatalog = RobuxShopResizeHelper.resizeCatalog,
	refreshOfferRows = RobuxShopResizeHelper.refreshOfferRows,
}

-- Functions --

-- ============================================================================
-- 1. HERO BANNER, PASSES & CASH CATALOG CONSTRUCTION
-- ============================================================================

--[=[
	Populates BannerList with the Rainbow Egg hero showcase, egg packs, Passes, and Cash cards.
	@param list BannerList ScrollingFrame.
	@param scope Owning Janitor.
	@param isDestroyed Query returning true after controller teardown.
	@param onShowDetails Callback opening OddsDetails for "Premium" or "Luck".
	@param onBuyOffer Callback dispatching direct offer purchase.
	@param onOpenGift Callback opening GiftPicker for an OfferRow.
	@param onPriceResolved Callback refreshing UI after MarketplaceService price fetch.
	@return CatalogUi handle containing all built rows, cards, and sections.
]=]
function RobuxShopCatalogHelper.buildCatalog(
	list: ScrollingFrame,
	scope: any,
	isDestroyed: () -> boolean,
	onShowDetails: (kind: "Premium" | "Luck") -> (),
	onBuyOffer: (offerKey: string) -> (),
	onOpenGift: (row: OfferRow) -> (),
	onPriceResolved: () -> ()
): CatalogUi
	for _, Child: Instance in ipairs(list:GetChildren()) do
		if Child:IsA("GuiObject") or Child:IsA("UIGridLayout") or Child:IsA("UIListLayout") then
			Child:Destroy()
		end
	end

	list.AutomaticCanvasSize, list.CanvasSize = Enum.AutomaticSize.Y, UDim2.new()
	list.ScrollingDirection, list.ScrollBarThickness = Enum.ScrollingDirection.Y, 6

	const ListLayout = scope:Add(Instance.new("UIListLayout")) :: UIListLayout
	ListLayout.Padding, ListLayout.SortOrder = UDim.new(0, 12), Enum.SortOrder.LayoutOrder
	ListLayout.HorizontalAlignment, ListLayout.Parent = Enum.HorizontalAlignment.Center, list

	const ListPadding = scope:Add(Instance.new("UIPadding")) :: UIPadding
	ListPadding.PaddingTop, ListPadding.PaddingBottom, ListPadding.Parent = UDim.new(0, 8), UDim.new(0, 8), list

	local NextOrder = 0
	const function CreatePanel(Parent: GuiObject, Name: string, First: Color3, Second: Color3): Frame
		const Item = Instance.new("Frame")
		Item.Name, Item.ZIndex, Item.Parent = Name, Parent.ZIndex + 1, Parent
		RobuxShopWidgetsHelper.decorateFrame(Item, First, Second)
		if Parent == list then
			NextOrder += 10
			Item.LayoutOrder, Item.Size = NextOrder, UDim2.new(1, -16, 0, 40)
			scope:Add(Item)
		end
		return Item
	end

	const Rows, Groups = {} :: { OfferRow }, {} :: { OfferGroup }

	const function CreateOfferPair(Parent: GuiObject, OfferItem: Offer): OfferRow
		const Pair = Instance.new("Frame")
		Pair.Name, Pair.BackgroundTransparency, Pair.ZIndex, Pair.Parent =
			OfferItem.key .. "Purchase", 1, Parent.ZIndex + 2, Parent
		Pair:SetAttribute("OfferKey", OfferItem.key)

		const GiftBtn = RobuxShopWidgetsHelper.createButton(
			Pair, "Gift", "", Color3.fromRGB(236, 142, 255), Color3.fromRGB(159, 58, 208)
		)
		RobuxShopWidgetsHelper.attachGiftIcon(GiftBtn)

		const BuyBtn, BuyText = RobuxShopWidgetsHelper.createButton(Pair, "Buy", `R$ {OfferItem.price}`)
		const RobuxIcon = RobuxShopWidgetsHelper.createImage(
			BuyBtn, "Robux", SHOP_ART.robux, UDim2.fromScale(0.05, 0.16), UDim2.fromScale(0.2, 0.68)
		)
		RobuxIcon.ZIndex = BuyBtn.ZIndex + 2
		BuyText.Position, BuyText.Size = UDim2.fromScale(0.26, 0.08), UDim2.fromScale(0.7, 0.84)
		const TextConstraint = BuyText:FindFirstChildOfClass("UITextSizeConstraint")
		if TextConstraint then
			TextConstraint.MaxTextSize = 39
		end

		const Row: OfferRow = {
			offer = OfferItem,
			pair = Pair,
			gift = GiftBtn,
			buy = BuyBtn,
			buyText = BuyText,
			robux = RobuxIcon,
			price = OfferItem.price,
			giftPrice = OfferItem.price,
			caption = nil,
			card = nil,
		}
		table.insert(Rows, Row)

		scope:Add(BuyBtn.Activated:Connect(function()
			if BuyBtn.Active then
				onBuyOffer(OfferItem.key)
			end
		end))
		scope:Add(GiftBtn.Activated:Connect(function()
			if GiftBtn.Active then
				onOpenGift(Row)
			end
		end))

		for _, PriceKind: string in ipairs(PRICE_KINDS) do
			const AssetId = if PriceKind == "Gift" then OfferItem.giftProductId else (OfferItem.passId or OfferItem.productId or 0)
			if AssetId > 0 then
				const IsSelf = PriceKind == "Self"
				const InfoType = if IsSelf and OfferItem.kind == "Pass" then Enum.InfoType.GamePass else Enum.InfoType.Product
				scope:Add(task.defer(function()
					const Ok, Info = pcall(MarketplaceService.GetProductInfoAsync, MarketplaceService, AssetId, InfoType)
					if not isDestroyed() and Ok and type(Info) == "table" and type(Info.PriceInRobux) == "number" then
						if IsSelf then
							Row.price = Info.PriceInRobux
						else
							Row.giftPrice = Info.PriceInRobux
						end
						onPriceResolved()
					end
				end), true)
			end
		end
		return Row
	end

	const Hero = CreatePanel(list, "ShopHero", Color3.fromRGB(114, 56, 153), Color3.fromRGB(224, 152, 76))
	const HeroTitle, PremiumDetails, PetCards, PackPairs =
		RobuxShopHeroHelper.populateHero(Hero, scope, CreatePanel, CreateOfferPair, onShowDetails)

	for _, Kind: string in ipairs(GROUP_KINDS) do
		const Heading = CreatePanel(list, Kind .. "Heading", Color3.fromRGB(103, 72, 48), Color3.fromRGB(81, 55, 37))
		Heading.Size = UDim2.new(1, -16, 0, 32)
		RobuxShopWidgetsHelper.addDepth(Heading)
		RobuxShopWidgetsHelper.createLabel(Heading, if Kind == "Pass" then "PASSES" else "CASH", UDim2.fromScale(0, 0), UDim2.fromScale(1, 1), 30)

		const Holder = CreatePanel(list, Kind .. "Cards", Color3.new(1, 1, 1), Color3.new(1, 1, 1))
		Holder.BackgroundTransparency = 1
		const HolderStroke = Holder:FindFirstChildOfClass("UIStroke")
		if HolderStroke then
			HolderStroke:Destroy()
		end

		const Group: OfferGroup = { holder = Holder, kind = Kind, cards = {} }
		table.insert(Groups, Group)

		local CashIndex = 0
		for _, OfferItem: Offer in ipairs(CATALOG.offers) do
			if OfferItem.kind ~= Kind then
				continue
			end
			CashIndex += 1
			const Colors = PASS_COLORS[OfferItem.key] or DEFAULT_COIN_COLORS
			const Card = CreatePanel(Holder, OfferItem.key, Colors[1], Colors[2])
			RobuxShopWidgetsHelper.addDepth(Card)
			table.insert(Group.cards, Card)

			const CardTitle = RobuxShopWidgetsHelper.createLabel(
				Card, RobuxShopWidgetsHelper.formatOfferName(OfferItem), UDim2.fromOffset(8, 6), UDim2.new(1, -16, 0, 36), 27
			)
			CardTitle.Name = "Title"

			if Kind == "Coins" then
				for StackIndex = 1, CashIndex do
					const StackScale = 0.5 - (0.3 + (CashIndex - 1) * 0.12) / 2 + (StackIndex - 1) * 0.12
					RobuxShopWidgetsHelper.createImage(
						Card, "Cash" .. StackIndex, RusticAssets.Cash, UDim2.new(StackScale, 0, 0, 46), UDim2.new(0.3, 0, 0, 94)
					)
				end
			else
				const PassIcon = if OfferItem.key == "Money"
					then RusticAssets.Cash
					elseif OfferItem.key == "LuckGain" then RusticAssets.Clover
					else RusticAssets.EggIcon
				RobuxShopWidgetsHelper.createImage(Card, "Icon", PassIcon, UDim2.new(0.04, 0, 0, 46), UDim2.new(0.29, 0, 0, 94))

				const PassDesc = if OfferItem.key == "Growth"
					then "Pets grow 2.5x faster!"
					elseif OfferItem.key == "Money" then "Earn 2x money!"
					else "Earn 2x luck on new runs"
				RobuxShopWidgetsHelper.createLabel(Card, PassDesc, UDim2.new(0.35, 0, 0, 46), UDim2.new(0.61, 0, 0, 94), 23).Name =
					"Description"

				if OfferItem.key == "LuckGain" then
					const LuckDetails = RobuxShopWidgetsHelper.createButton(Card, "LuckDetails", "Odds Details")
					scope:Add(LuckDetails.Activated:Connect(function()
						onShowDetails("Luck")
					end))
				end
			end

			const Row = CreateOfferPair(Card, OfferItem)
			Card:SetAttribute("OfferKey", OfferItem.key)
			Row.card = Card
		end
	end

	return {
		Hero = Hero,
		HeroTitle = HeroTitle,
		PremiumDetails = PremiumDetails,
		Rows = Rows,
		Groups = Groups,
		PetCards = PetCards,
		PackPairs = PackPairs,
	}
end

return RobuxShopCatalogHelper
