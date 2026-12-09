--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const TweenService = game:GetService("TweenService") :: TweenService
const UserInputService = game:GetService("UserInputService") :: UserInputService

-- Static References --
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const Utilities = Shared:WaitForChild("Utilities") :: Folder

-- Libraries --
const EggPetPools = require(Utilities:WaitForChild("EggsPets"):WaitForChild("info"):WaitForChild("EggPetPools"))
const EggPetIncomeHelper = require(Utilities:WaitForChild("EggsPets"):WaitForChild("Rewards"):WaitForChild("EggPetIncomeHelper"))
const GliderCatalog = require(Utilities:WaitForChild("Flight"):WaitForChild("Core"):WaitForChild("GliderCatalog"))
const RusticAssets = require(Utilities:WaitForChild("UI"):WaitForChild("Core"):WaitForChild("RusticAssets"))
const UiAssets = require(script.Parent:WaitForChild("UiAssets"))
const PetIndexLayoutHelper = require(script.Parent:WaitForChild("PetIndexLayoutHelper"))

-- Configs --
type PetCard = PetIndexLayoutHelper.PetCard
type IndexTree = PetIndexLayoutHelper.IndexTree
type RewardControls = PetIndexLayoutHelper.RewardControls

-- Tables --
const PetIndexPreviewHelper = {}

-- Functions --

-- ============================================================================
-- 1. PREVIEW PANEL, TRAIL GUIDE ARROW & DISCOVERY RENDERERS
-- ============================================================================

--[=[
	Updates the bouncing trail-equip tutorial arrow on the PetIndexGui reward badge.
	@param gui PetIndexGui ScreenGui.
	@param controls RewardControls references.
	@param guideCleanup Sub-Janitor owning arrow bounce tweens.
	@param cards Map of PetCard entries.
	@param selectedPet Currently selected pet species string.
	@param guideZone Active completed guide zone or nil.
	@param isCondensed True when using compact condensed reward layout.
]=]
function PetIndexPreviewHelper.updateGuideArrow(
	gui: ScreenGui,
	controls: RewardControls,
	guideCleanup: any,
	cards: { [string]: PetCard },
	selectedPet: string,
	guideZone: number?,
	isCondensed: boolean
)
	const Side = if isCondensed then 1.18 else -0.18
	const Rotation = if isCondensed then 30 else -30
	const Height = if isCondensed then 0.85 else 0.5
	controls.GuideArrow.Size = if isCondensed then UDim2.fromOffset(24, 26) else UDim2.fromOffset(32, 34)
	const ShowArrow = gui.Enabled
		and Players.LocalPlayer:GetAttribute("IndexTrailGuideCompleted") == false
		and guideZone ~= nil
		and cards[selectedPet].zone == guideZone

	if ShowArrow == controls.GuideArrow.Visible and controls.GuideArrow.Rotation == Rotation then
		return
	end

	guideCleanup:Cleanup()
	controls.GuideArrow.Visible = ShowArrow
	controls.GuideArrow.Position = UDim2.new(Side, 0, Height, -2)
	controls.GuideArrow.Rotation = Rotation
	if ShowArrow then
		const BounceTween = guideCleanup:Add(
			TweenService:Create(
				controls.GuideArrow,
				TweenInfo.new(0.48, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
				{ Position = UDim2.new(Side, 0, Height, -10) }
			),
			"Cancel"
		) :: Tween
		BounceTween:Play()
	end
end

--[=[
	Updates the selected pet preview pane, zone trail reward badge, and card selection strokes.
	@param gui PetIndexGui ScreenGui.
	@param tree IndexTree references.
	@param controls RewardControls references.
	@param cleanup Root Janitor.
	@param guideCleanup Sub-Janitor owning arrow bounce tweens.
	@param cards Map of PetCard entries.
	@param discovered Current discovered species map.
	@param selection Selected pet species string.
	@param guideZone Active completed guide zone or nil.
	@param isCondensed True when using compact condensed reward layout.
]=]
function PetIndexPreviewHelper.renderPreview(
	gui: ScreenGui,
	tree: IndexTree,
	controls: RewardControls,
	cleanup: any,
	guideCleanup: any,
	cards: { [string]: PetCard },
	discovered: { [string]: boolean },
	selection: string,
	guideZone: number?,
	isCondensed: boolean
)
	const PetsArtMap = RusticAssets.Pets :: { [string]: { preview: string, previewLocked: string } }
	const RarityColorsMap = PetIndexLayoutHelper.RARITY_COLORS :: { [string]: Color3 }

	const Card = cards[selection]
	const Asset = assert(PetsArtMap[selection], `Missing pet index art for {selection}`)
	const IsOwned = discovered[selection] == true
	UiAssets.setImage(tree.PreviewImage, if IsOwned then Asset.preview else Asset.previewLocked, cleanup)

	const PetDef = EggPetPools.pets[selection]
	tree.PreviewName.Text = if IsOwned then EggPetPools.displayName(selection) else "???"
	tree.PreviewRarity.Text = PetDef.rarity
	tree.PreviewRarity.TextColor3 = RarityColorsMap[PetDef.rarity]
	tree.PreviewZone.Text = PetIndexLayoutHelper.ZONE_NAMES[Card.zone]
	tree.Preview:SetAttribute("SelectedPet", selection)
	tree.Preview:SetAttribute("Discovered", IsOwned)

	const Zone = Card.zone
	const Found, Total = EggPetIncomeHelper.zoneProgress(discovered, Zone)
	const UnlockedTrail = Total > 0 and Found == Total
	const IsEquipped = Players.LocalPlayer:GetAttribute("EquippedIndexTrail") == Zone

	UiAssets.setImage(controls.RewardButton, RusticAssets.IndexTrails[Zone], cleanup)
	controls.RewardButton:SetAttribute("RewardZone", Zone)
	controls.RewardButton:SetAttribute("Unlocked", UnlockedTrail)
	controls.RewardButton:SetAttribute("Equipped", IsEquipped)
	controls.EquippedOutline.Visible = IsEquipped
	controls.RewardBonus.Text = `+{GliderCatalog.IndexTrailBonuses[Zone] * 100}%\nSPEED`
	controls.RewardButton:SetAttribute(
		"BaseImageColor",
		if UnlockedTrail then Color3.new(1, 1, 1) else Color3.fromRGB(110, 110, 110)
	)
	controls.RewardButton.ImageTransparency = if UnlockedTrail then 0 else 0.2
	tree.RewardTitle.Text = PetIndexLayoutHelper.TRAIL_NAMES[Zone]

	const ActionVerb = if UserInputService.PreferredInput == Enum.PreferredInput.Touch
		then "Tap"
		elseif UserInputService.PreferredInput == Enum.PreferredInput.Gamepad then "Activate"
		else "Click"
	tree.RewardText.Text = (if isCondensed then "" else PetIndexLayoutHelper.ZONE_NAMES[Zone] .. "\n")
		.. (if IsEquipped
			then (if isCondensed then `{ActionVerb} to remove` else `Equipped\n{ActionVerb} to remove`)
			elseif UnlockedTrail then `{ActionVerb} to equip`
			else "Complete to unlock")
		.. `\n{Found} / {Total} discovered`

	for CardName: string, Entry: PetCard in pairs(cards) do
		Entry.stroke.Enabled = CardName == selection
	end

	PetIndexPreviewHelper.updateGuideArrow(gui, controls, guideCleanup, cards, selection, guideZone, isCondensed)
end

--[=[
	Updates all pet card artworks, zone discovery counters, and footer totals from discovered snapshot.
	@param tree IndexTree references.
	@param cleanup Root Janitor.
	@param cards Map of PetCard entries.
	@param headers Zone header TextLabels array.
	@param discovered Current discovered species map.
]=]
function PetIndexPreviewHelper.renderDiscoveryCounts(
	tree: IndexTree,
	cleanup: any,
	cards: { [string]: PetCard },
	headers: { TextLabel },
	discovered: { [string]: boolean }
)
	const PetsArtMap = RusticAssets.Pets :: { [string]: { preview: string, previewLocked: string } }
	const Counts = { 0, 0, 0, 0 }
	const Totals = { 0, 0, 0, 0 }
	local UnlockedCount, TotalCount = 0, 0

	for PetName: string, Card: PetCard in pairs(cards) do
		const IsOwned = discovered[PetName] == true
		const Asset = PetsArtMap[PetName]
		UiAssets.setImage(Card.image, if IsOwned then Asset.preview else Asset.previewLocked, cleanup)
		Card.label.Text = if IsOwned then EggPetPools.displayName(PetName) else "???"
		Card.button:SetAttribute("Discovered", IsOwned)
		Totals[Card.zone] += 1
		TotalCount += 1
		if IsOwned then
			Counts[Card.zone] += 1
			UnlockedCount += 1
		end
	end

	for ZoneIndex, HeaderLabel: TextLabel in ipairs(headers) do
		HeaderLabel.Text = `{Counts[ZoneIndex]} / {Totals[ZoneIndex]} discovered`
		if HeaderLabel.Parent then
			HeaderLabel.Parent:SetAttribute("DiscoveredCount", Counts[ZoneIndex])
		end
	end

	tree.Footer.Text = `Discovered {UnlockedCount} / {TotalCount}`
	tree.Root:SetAttribute("DiscoveredCount", UnlockedCount)
	tree.Root:SetAttribute("TotalCount", TotalCount)
end

return PetIndexPreviewHelper
