--!strict
--!native
--!optimize 2

-- Services --
const CollectionService = game:GetService("CollectionService") :: CollectionService
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const Utilities = Shared:WaitForChild("Utilities") :: Folder
const EconomyCore = Utilities:WaitForChild("Economy"):WaitForChild("Core") :: Folder
const FlightCore = Utilities:WaitForChild("Flight"):WaitForChild("Core") :: Folder

-- Libraries --
const OnboardingRules = require(EconomyCore:WaitForChild("OnboardingRules"))
const BoosterCatalog = require(FlightCore:WaitForChild("BoosterCatalog"))
const GliderCatalog = require(FlightCore:WaitForChild("GliderCatalog"))
const RusticAssets = require(Utilities:WaitForChild("UI"):WaitForChild("Core"):WaitForChild("RusticAssets"))
const UiAssets = require(script.Parent:WaitForChild("UiAssets"))
const GameUiCommonHelper = require(script.Parent:WaitForChild("GameUiCommonHelper"))
const GameUiEquipmentLayoutHelper = require(script.Parent:WaitForChild("GameUiEquipmentLayoutHelper"))

-- Configs --
type Equipment = GameUiCommonHelper.Equipment
type Config = GameUiCommonHelper.Config
type CardRecord = GameUiCommonHelper.CardRecord
type EquipmentNodes = GameUiEquipmentLayoutHelper.EquipmentNodes
type EquipmentChrome = GameUiEquipmentLayoutHelper.EquipmentChrome

-- Tables --
const GameUiEquipmentSelectionHelper = {}

-- Functions --

-- ============================================================================
-- 1. SELECTION PREVIEW RENDERING
-- ============================================================================

--[=[
	Updates the selected equipment preview, rating bars, onboarding arrow tags, and action button state.
	@param nodes EquipmentNodes hierarchy.
	@param chrome EquipmentChrome handle.
	@param config GameUi.Config callbacks.
	@param scope Screen Janitor.
	@param isGearShop True when rendering GearShopGui.
	@param cardRecords Active card record dictionary.
	@param tutorialChoice Currently clicked tutorial item ID or nil.
	@param item Selected Equipment item or nil.
]=]
function GameUiEquipmentSelectionHelper.renderSelection(
	nodes: EquipmentNodes,
	chrome: EquipmentChrome,
	config: Config,
	scope: any,
	isGearShop: boolean,
	cardRecords: { [string]: CardRecord },
	tutorialChoice: string?,
	item: Equipment?
)
	const RawStage = Players.LocalPlayer:GetAttribute("OnboardingStage")
	const Stage = if type(RawStage) == "string" then RawStage else ""
	const IsTutorialShop = isGearShop and OnboardingRules.shopRequired(Stage)
	nodes.CloseFrame.Visible = not IsTutorialShop

	const IsChosen = IsTutorialShop and item ~= nil and item.id == tutorialChoice and not item.owned and item.id ~= "kite"
	if IsChosen then
		CollectionService:AddTag(chrome.Action, "OnboardingArrowTarget")
	else
		CollectionService:RemoveTag(chrome.Action, "OnboardingArrowTarget")
	end

	for ItemId: string, Record: CardRecord in pairs(cardRecords) do
		if IsTutorialShop and not IsChosen and not Record.item.owned and ItemId ~= "kite" then
			CollectionService:AddTag(Record.card, "OnboardingArrowTarget")
		else
			CollectionService:RemoveTag(Record.card, "OnboardingArrowTarget")
		end
		const IsSelected = item ~= nil and ItemId == item.id
		Record.card:SetAttribute("Selected", IsSelected)
		Record.highlight.Visible = IsSelected
	end

	chrome.ModeHint.Visible, chrome.ModeHint.Text = false, ""
	for _, Row in ipairs(chrome.StatRows) do
		Row.frame.Visible, Row.label.Text, Row.clip.Visible, Row.fraction = false, "", false, 0
		Row.clip.Size, Row.fill.Size = UDim2.fromOffset(0, 12), UDim2.fromOffset(112, 12)
	end

	nodes.Title.Text, nodes.Cost.Text, nodes.Count.Text = "Select an item", "", ""
	nodes.Cost.Visible, nodes.Count.Visible, nodes.Preview.Visible = false, false, false
	chrome.Action.Active, chrome.Action.AutoButtonColor = false, false
	chrome.Action.Caption.Text = "Unavailable"
	chrome.SetActionState(false)

	if not item then
		UiAssets.setImage(nodes.Preview, "", scope)
		return
	end

	nodes.Title.Text, nodes.Cost.Text = item.name, item.priceText
	const ImageId = if item.owned then item.image else (item.lockedImage or item.image)
	UiAssets.setImage(nodes.Preview, ImageId, scope)
	nodes.Preview.ScaleType = Enum.ScaleType.Fit

	const GearItemsMap = RusticAssets.GearItems :: { [string]: { previewBounds: Rect? } }
	const PreviewBounds = if item.category == "Gliders" and GearItemsMap[item.id] then GearItemsMap[item.id].previewBounds else nil
	nodes.Preview.ImageRectOffset = if PreviewBounds then PreviewBounds.Min else Vector2.zero
	nodes.Preview.ImageRectSize = if PreviewBounds then PreviewBounds.Max - PreviewBounds.Min else Vector2.zero
	nodes.Cost.Visible = isGearShop and item.priceText ~= ""
	nodes.Preview.Visible, nodes.Count.Visible = ImageId ~= "", true
	nodes.Count.Text = if item.equipped then "Equipped" else ""

	local Ratings = {} :: { number }
	local Labels = {} :: { string }
	local MaxRating = 50
	if item.category == "Boosters" then
		const BoosterDef = BoosterCatalog.Entries[item.id]
		if BoosterDef then
			Ratings, Labels, MaxRating = { BoosterDef.Ratings.Fuel, BoosterDef.Ratings.Speed }, { "Fuel", "Speed" }, 8
			chrome.ModeHint.Visible = true
		end
	elseif item.category == "Gliders" then
		for _, GliderDef in ipairs(GliderCatalog.Items) do
			if GliderDef.Id == item.id then
				Ratings = { GliderDef.Ratings.Flight, GliderDef.Ratings.Speed, GliderDef.Ratings.ManeuverControl }
				Labels = { "Flight", "Speed", "Control" }
				break
			end
		end
	end

	if item.category == "Boosters" or item.category == "Gliders" then
		nodes.Count.Visible = false
	end

	for Index, RatingValue: number in ipairs(Ratings) do
		const Row = chrome.StatRows[Index]
		const Fraction = math.clamp(RatingValue / MaxRating, 0, 1)
		Row.fraction, Row.frame.Visible, Row.label.Text = Fraction, true, Labels[Index]
		Row.clip.Visible, Row.clip.Size = Fraction > 0, UDim2.fromOffset(Fraction * 112, 12)
	end

	const IsAvailable = not item.equipped and (if item.owned then config.requestEquip ~= nil else config.requestPurchase ~= nil)
	chrome.Action.Active, chrome.Action.AutoButtonColor = IsAvailable, false
	chrome.UpdateActionCaption(item)
	nodes.Cost.Visible = nodes.Screen:GetAttribute("LayoutFitted") ~= true and nodes.Cost.Visible
	chrome.SetActionState(IsAvailable)
	chrome.ResizeEquipment(item, cardRecords)
end

return GameUiEquipmentSelectionHelper
