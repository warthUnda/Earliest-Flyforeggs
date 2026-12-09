--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const Utilities = Shared:WaitForChild("Utilities") :: Folder
const EggsPetsCore = Utilities:WaitForChild("EggsPets") :: Folder

-- Libraries --
const SystemsConfigs = require(Shared:WaitForChild("SystemsConfigs"))
const EggPetPools = require(EggsPetsCore:WaitForChild("info"):WaitForChild("EggPetPools"))
const RusticAssets = require(Utilities:WaitForChild("UI"):WaitForChild("Core"):WaitForChild("RusticAssets"))
const RobuxShopWidgetsHelper = require(script.Parent:WaitForChild("RobuxShopWidgetsHelper"))

-- Configs --
type Offer = RobuxShopWidgetsHelper.Offer
type OfferRow = RobuxShopWidgetsHelper.OfferRow

const CATALOG = SystemsConfigs.Monetization
const SHOP_ART = RobuxShopWidgetsHelper.SHOP_ART
const HERO_RARITIES = table.freeze({ "Legendary", "Mythic", "Divine" })
const EGG_PACK_KEYS = table.freeze({ "Egg50", "Egg10", "Egg3", "Egg1" })

-- Tables --
const RobuxShopHeroHelper = {}

-- Local Functions --
const function FormatPercent(Value: number): string
	const DecimalPlaces = if Value > 0 then math.max(6, 4 - math.floor(math.log10(Value))) else 6
	const Trimmed = string.format("%." .. DecimalPlaces .. "f", Value):gsub("0+$", ""):gsub("%.$", "")
	return Trimmed .. "%"
end

-- Functions --

-- ============================================================================
-- 1. HERO RAINBOW EGG SHOWCASE CONSTRUCTION
-- ============================================================================

--[=[
	Populates the top ShopHero banner with Rainbow Egg pet rarity cards, Odds button, and egg pack rows.
	@param hero ShopHero container Frame.
	@param scope Owning Janitor.
	@param createPanel Helper constructing a decorated Frame panel.
	@param createOfferPair Helper constructing a Gift + Buy button pair for an Offer.
	@param onShowDetails Callback opening OddsDetails for "Premium".
	@return Tuple of (HeroTitle, PremiumDetails, PetCards, PackPairs).
]=]
function RobuxShopHeroHelper.populateHero(
	hero: Frame,
	scope: any,
	createPanel: (parent: GuiObject, name: string, first: Color3, second: Color3) -> Frame,
	createOfferPair: (parent: GuiObject, offer: Offer) -> OfferRow,
	onShowDetails: (kind: "Premium" | "Luck") -> ()
): (TextLabel, TextButton, { Frame }, { OfferRow })
	RobuxShopWidgetsHelper.createImage(hero, "Atmosphere", SHOP_ART.hero, UDim2.new(), UDim2.fromScale(1, 1)).ScaleType =
		Enum.ScaleType.Crop

	const HeroTitle = RobuxShopWidgetsHelper.createLabel(hero, "RAINBOW EGG", UDim2.new(), UDim2.new(), 40)
	HeroTitle.Name = "Title"

	const PetsArtMap = RusticAssets.Pets :: { [string]: { preview: string } }
	const PremiumPools = EggPetPools.premiumPools :: { [string]: { string } }
	const PremiumOdds = EggPetPools.premiumOdds :: { [string]: number }
	const PetCards, PackPairs = {} :: { Frame }, {} :: { OfferRow }

	for _, Rarity: string in ipairs(HERO_RARITIES) do
		const Pool, RarityOdds = PremiumPools[Rarity], PremiumOdds[Rarity]
		for _, PetName: string in ipairs(Pool) do
			const FirstColor = if Rarity == "Divine"
				then Color3.fromRGB(255, 245, 162)
				elseif Rarity == "Mythic" then Color3.fromRGB(252, 128, 234)
				else Color3.fromRGB(255, 199, 91)
			const Card = createPanel(hero, PetName, FirstColor, Color3.fromRGB(111, 67, 91))
			const PercentValue = RarityOdds / #Pool * 100
			Card:SetAttribute("Species", PetName)
			Card:SetAttribute("Rarity", Rarity)
			Card:SetAttribute("Percent", PercentValue)
			Card.BackgroundColor3 = if Rarity == "Legendary"
				then Color3.fromRGB(229, 170, 65)
				elseif Rarity == "Mythic" then Color3.fromRGB(219, 104, 76)
				else Color3.fromRGB(42, 34, 35)
			Card.BackgroundTransparency = 0.34875

			const ExistingGradient = Card:FindFirstChildOfClass("UIGradient")
			if ExistingGradient then
				ExistingGradient:Destroy()
			end
			const TrimStroke = Card:FindFirstChildOfClass("UIStroke")
			if TrimStroke then
				TrimStroke.Color = if Rarity == "Divine" then Color3.fromRGB(249, 226, 125) else Color3.fromRGB(23, 20, 16)
			end
			const TrimCorner = Card:FindFirstChildOfClass("UICorner")
			if TrimCorner then
				TrimCorner.CornerRadius = UDim.new(0, 2)
			end

			const RaysAsset = if Rarity == "Divine" then SHOP_ART.divineRays else SHOP_ART.rays
			RobuxShopWidgetsHelper.createImage(Card, "Rays", RaysAsset, UDim2.new(), UDim2.fromScale(1, 1)).ScaleType = Enum.ScaleType.Crop

			const PreviewAsset = assert(PetsArtMap[PetName], "Missing premium pet art " .. PetName)
			const PetImage = RobuxShopWidgetsHelper.createImage(
				Card, "PetArt", PreviewAsset.preview, UDim2.fromScale(0.03, 0.02), UDim2.fromScale(0.94, 0.77)
			)
			PetImage.ZIndex += 1

			const OddsLabel = RobuxShopWidgetsHelper.createLabel(Card, FormatPercent(PercentValue), UDim2.new(), UDim2.new(), 35)
			OddsLabel.Name, OddsLabel.TextXAlignment = "Odds", Enum.TextXAlignment.Right
			if Rarity == "Divine" then
				OddsLabel.TextColor3 = Color3.fromRGB(255, 240, 104)
			end
			table.insert(PetCards, Card)
		end
	end

	const PremiumDetails = RobuxShopWidgetsHelper.createButton(
		hero, "PremiumDetails", "Odds", Color3.fromRGB(207, 211, 207), Color3.fromRGB(130, 141, 137)
	)
	PremiumDetails.AnchorPoint = Vector2.new(1, 0)
	scope:Add(PremiumDetails.Activated:Connect(function()
		onShowDetails("Premium")
	end))

	for _, EggKey: string in ipairs(EGG_PACK_KEYS) do
		const Row = createOfferPair(hero, CATALOG.byKey[EggKey])
		const PackText = `{Row.offer.amount} {if Row.offer.amount == 1 then "Egg" else "Eggs"}`
		const PackCaption = RobuxShopWidgetsHelper.createLabel(hero, PackText, UDim2.new(), UDim2.new(), 38)
		PackCaption.Name = EggKey .. "Caption"
		Row.caption = PackCaption
		table.insert(PackPairs, Row)
	end

	return HeroTitle, PremiumDetails, PetCards, PackPairs
end

return RobuxShopHeroHelper
