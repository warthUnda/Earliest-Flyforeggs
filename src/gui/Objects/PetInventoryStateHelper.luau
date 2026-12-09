--!strict
--!native
--!optimize 2

-- Services --
const GuiService = game:GetService("GuiService") :: GuiService

-- Libraries --
const PetInventoryViewHelper = require(script.Parent:WaitForChild("PetInventoryViewHelper"))

-- Configs --
type HotbarUi = PetInventoryViewHelper.HotbarUi
type PetCard = PetInventoryViewHelper.PetCard

-- Tables --
const PetInventoryStateHelper = {}

-- Functions --

-- ============================================================================
-- 1. PREMIUM STOCK & HOTBAR RECONCILIATION
-- ============================================================================

--[=[
	Computes total owned premium Rainbow Egg count on LocalPlayer.
	@param player LocalPlayer.
	@param includeRestricted True to include paid eggs even when PaidRandomAllowed is false.
	@return Non-negative premium egg stock.
]=]
function PetInventoryStateHelper.computePremiumStock(player: Player, includeRestricted: boolean): number
	const Paid = player:GetAttribute("PremiumEggs")
	const Earned = player:GetAttribute("EarnedPremiumEggs")
	const EarnedCount = if type(Earned) == "number" then math.max(0, Earned) else 0
	const PaidAllowed = includeRestricted or player:GetAttribute("PaidRandomAllowed") == true
	const PaidCount = if type(Paid) == "number" and PaidAllowed then math.max(0, Paid) else 0
	return EarnedCount + PaidCount
end

--[=[
	Returns the currently claimable premium Rainbow Egg count once PlayerDataReady is true.
	@param player LocalPlayer.
	@return Claimable premium egg count.
]=]
function PetInventoryStateHelper.getAvailablePremiumCount(player: Player): number
	return if player:GetAttribute("PlayerDataReady") == true then PetInventoryStateHelper.computePremiumStock(player, false) else 0
end

--[=[
	Reconciles hotbar slot cards, 3D viewport previews, selection stroke, and warning banner visibility.
	@param player LocalPlayer.
	@param playerGui Owning PlayerGui.
	@param ui HotbarUi references.
	@param cards Active petId-to-PetCard map.
	@param orderedButtons Mutable ordered list of active hotbar buttons (1..9).
	@param sortedRecords Sorted PetInventory child array.
	@param selectedId Current SelectedPetId or nil.
	@param warningUntil Warning expiration os.clock() timestamp.
	@param isReady Predicate checking EggPets.inventoryReady(record).
	@param onActivateCard Callback invoked when a pet card is clicked.
]=]
function PetInventoryStateHelper.refreshHotbar(
	player: Player,
	playerGui: PlayerGui,
	ui: HotbarUi,
	cards: { [string]: PetCard },
	orderedButtons: { TextButton },
	sortedRecords: { Instance },
	selectedId: string?,
	warningUntil: number,
	isReady: (record: Instance) -> boolean,
	onActivateCard: (petId: string, button: TextButton) -> ()
)
	if player:GetAttribute("UiAtStation") ~= true then
		if ui.Bar.Visible then
			for _, Card: PetCard in pairs(cards) do
				PetInventoryViewHelper.clearPreview(Card)
			end
		end
		ui.Bar.Visible, ui.Warning.Visible = false, false
		return
	end

	const WantedRecords = {} :: { [string]: Instance }
	const Stock = PetInventoryStateHelper.getAvailablePremiumCount(player)
	ui.PremiumButton.Visible = Stock > 0
	ui.PremiumQuantity.Text = `x{Stock}`
	if not ui.PremiumButton.Visible and GuiService.SelectedObject == ui.PremiumButton then
		GuiService.SelectedObject = nil
	end

	local SlotCount = if ui.PremiumButton.Visible then 1 else 0
	table.clear(orderedButtons)
	if ui.PremiumButton.Visible then
		table.insert(orderedButtons, ui.PremiumButton)
	end

	for _, Record: Instance in ipairs(sortedRecords) do
		if SlotCount >= 9 then
			break
		end
		if Record:GetAttribute("Active") == false and isReady(Record) then
			const Card = PetInventoryViewHelper.getOrCreateCard(ui.List, cards, Record, onActivateCard)
			if Card then
				WantedRecords[Record.Name] = Record
				SlotCount += 1
				Card.stroke.Enabled = selectedId == Record.Name
				Card.number.Text = tostring(SlotCount)
				table.insert(orderedButtons, Card.button)
			end
		end
	end

	ui.Layout.HorizontalAlignment = if SlotCount * 72 - 8 <= ui.List.AbsoluteWindowSize.X - 16
		then Enum.HorizontalAlignment.Center
		else Enum.HorizontalAlignment.Left
	if ui.Layout.HorizontalAlignment == Enum.HorizontalAlignment.Center then
		ui.List.CanvasPosition = Vector2.zero
	end

	const ListLeft = ui.List.AbsolutePosition.X
	const ListRight = ListLeft + ui.List.AbsoluteSize.X
	for PetId: string, Card: PetCard in pairs(cards) do
		const WantedRecord = WantedRecords[PetId]
		if not WantedRecord then
			Card.button:Destroy()
			cards[PetId] = nil
			continue
		end
		const ButtonLeft = Card.button.AbsolutePosition.X
		const ButtonRight = ButtonLeft + Card.button.AbsoluteSize.X
		const IsCardVisible = ButtonRight >= ListLeft and ButtonLeft <= ListRight
		if IsCardVisible and not Card.preview then
			PetInventoryViewHelper.populatePreview(Card, WantedRecord)
		elseif not IsCardVisible and Card.preview then
			PetInventoryViewHelper.clearPreview(Card)
		end
	end

	ui.Bar.Visible = SlotCount > 0 and playerGui:GetAttribute("ControllerUiActive") ~= true
	ui.Warning.Visible = os.clock() < warningUntil
end

return PetInventoryStateHelper
