--!strict
--!native
--!optimize 2

-- Libraries --
const RobuxShopWidgetsHelper = require(script.Parent:WaitForChild("RobuxShopWidgetsHelper"))

-- Configs --
type Offer = RobuxShopWidgetsHelper.Offer
type OfferRow = RobuxShopWidgetsHelper.OfferRow
type OfferGroup = RobuxShopWidgetsHelper.OfferGroup

export type CatalogUi = {
	Hero: Frame,
	HeroTitle: TextLabel,
	PremiumDetails: TextButton,
	Rows: { OfferRow },
	Groups: { OfferGroup },
	PetCards: { Frame },
	PackPairs: { OfferRow },
}

-- Tables --
const RobuxShopResizeHelper = {}

-- Functions --

-- ============================================================================
-- 1. RESPONSIVE CATALOG REFLOW & OFFER ROW STATE REFRESH
-- ============================================================================

--[=[
	Reflows the hero pet showcase, egg pack pairs, pass cards, and cash cards to fit BannerList width.
	@param frame ShopFrame container.
	@param list BannerList ScrollingFrame.
	@param catalogUi CatalogUi handle returned by buildCatalog.
]=]
function RobuxShopResizeHelper.resizeCatalog(frame: GuiObject, list: ScrollingFrame, catalogUi: CatalogUi)
	const ScaleObject = frame:FindFirstChildOfClass("UIScale")
	const ScaleFactor = math.max(0.1, if ScaleObject then ScaleObject.Scale else 1)
	const Width = math.max(240, list.AbsoluteSize.X / ScaleFactor - 16)
	const IsNarrow = list.AbsoluteSize.X < 540
	const PetColumns = if IsNarrow then 4 else 8
	local PackColumns = if IsNarrow then 2 else 4
	const Unit = Width / (if IsNarrow then 620 else 1200)
	const HitSize = math.max(math.ceil(44 / ScaleFactor), math.floor(64 * Unit))
	const PetRows = math.ceil(#catalogUi.PetCards / PetColumns)
	const PetBottom = (310 + (PetRows - 1) * 280) * Unit

	catalogUi.HeroTitle.Position = UDim2.fromOffset(80 * Unit, 8 * Unit)
	catalogUi.HeroTitle.Size = UDim2.new(1, -160 * Unit, 0, 49 * Unit)

	for Index, Card: Frame in ipairs(catalogUi.PetCards) do
		const Column, RowIndex = (Index - 1) % PetColumns, math.floor((Index - 1) / PetColumns)
		const RawPercent = Card:GetAttribute("Percent")
		const Percent = if type(RawPercent) == "number" then RawPercent else 0
		const CardHeight = (125 + Percent * 5) * Unit
		Card.Position = UDim2.fromOffset((24 + Column * 145) * Unit, (310 + RowIndex * 280) * Unit - CardHeight)
		Card.Size = UDim2.fromOffset(137 * Unit, CardHeight)
		const OddsLabel = Card:FindFirstChild("Odds")
		if OddsLabel and OddsLabel:IsA("GuiObject") then
			OddsLabel.Position = UDim2.new(0, 2 * Unit, 1, -38 * Unit)
			OddsLabel.Size = UDim2.new(1, -4 * Unit, 0, 36 * Unit)
		end
	end

	local PackWidth = (Width - 48 * Unit - (PackColumns - 1) * 14 * Unit) / PackColumns
	if PackWidth - HitSize - 6 < 44 / ScaleFactor then
		PackColumns = if IsNarrow then 1 else 2
		PackWidth = (Width - 48 * Unit - (PackColumns - 1) * 14 * Unit) / PackColumns
	end

	catalogUi.PremiumDetails.Position = UDim2.new(1, -24 * Unit, 0, 16 * Unit)
	catalogUi.PremiumDetails.Size = UDim2.fromOffset(
		math.max(math.ceil(44 / ScaleFactor), 96 * Unit),
		math.max(math.ceil(44 / ScaleFactor), 40 * Unit)
	)

	const PackTop = PetBottom + 27 * Unit
	const CaptionHeight = math.max(36, 48 * Unit)
	for Index, Row: OfferRow in ipairs(catalogUi.PackPairs) do
		const PosX = 24 * Unit + ((Index - 1) % PackColumns) * (PackWidth + 14 * Unit)
		const PosY = PackTop + math.floor((Index - 1) / PackColumns) * (HitSize + CaptionHeight + 12 * Unit)
		Row.pair.Position, Row.pair.Size = UDim2.fromOffset(PosX, PosY), UDim2.fromOffset(PackWidth, HitSize)
		if Row.caption then
			Row.caption.Position = UDim2.fromOffset(PosX + HitSize + 6, PosY + HitSize + 2)
			Row.caption.Size = UDim2.fromOffset(PackWidth - HitSize - 6, CaptionHeight)
		end
	end

	const ContentBottom = PackTop + math.ceil(#catalogUi.PackPairs / PackColumns) * (HitSize + CaptionHeight + 12 * Unit)
	catalogUi.Hero.Size = UDim2.new(1, -16, 0, ContentBottom + 6)

	for _, Group: OfferGroup in ipairs(catalogUi.Groups) do
		const Columns = if IsNarrow then 1 else 3
		const CardWidth = (Width - (Columns - 1) * 12) / Columns
		const PurchaseTop = if Group.kind == "Pass" then 195 + HitSize else 108
		local TopOffset = 0

		for FirstIdx = 1, #Group.cards, Columns do
			local RowHeight = 0
			for CardIdx = FirstIdx, math.min(FirstIdx + Columns - 1, #Group.cards) do
				const Card = Group.cards[CardIdx]
				const CardHeight = PurchaseTop + 10 + HitSize
				Card.Position = UDim2.fromOffset((CardIdx - FirstIdx) * (CardWidth + 12), TopOffset)
				Card.Size = UDim2.fromOffset(CardWidth, CardHeight)
				RowHeight = math.max(RowHeight, CardHeight)

				if Group.kind == "Pass" then
					const IconNode = Card:FindFirstChild("Icon")
					if IconNode and IconNode:IsA("GuiObject") then
						IconNode.Position, IconNode.Size = UDim2.new(0.3, 0, 0, 44), UDim2.new(0.4, 0, 0, 82)
					end
					const DescNode = Card:FindFirstChild("Description")
					if DescNode and DescNode:IsA("GuiObject") then
						DescNode.Position, DescNode.Size = UDim2.fromOffset(10, 132), UDim2.new(1, -20, 0, 45)
					end
					const LuckBtn = Card:FindFirstChild("LuckDetails")
					if LuckBtn and LuckBtn:IsA("GuiObject") then
						LuckBtn.Position = UDim2.new(0.5, 0, 0, 185 + HitSize / 2)
						LuckBtn.Size = UDim2.new(1, -20, 0, HitSize)
					end
				else
					for _, Child: Instance in ipairs(Card:GetChildren()) do
						if Child:IsA("ImageLabel") and string.match(Child.Name, "^Cash%d$") then
							Child.Position = UDim2.new(Child.Position.X.Scale, 0, 0, 40)
							Child.Size = UDim2.new(0.3, 0, 0, 60)
						end
					end
				end

				for _, Row: OfferRow in ipairs(catalogUi.Rows) do
					if Row.card == Card then
						Row.pair.Position, Row.pair.Size = UDim2.fromOffset(10, PurchaseTop), UDim2.new(1, -20, 0, HitSize)
					end
				end
			end
			TopOffset += RowHeight + 12
		end

		Group.holder.Size = UDim2.new(1, -16, 0, TopOffset - 12)
	end

	for _, Row: OfferRow in ipairs(catalogUi.Rows) do
		Row.gift.Position, Row.gift.Size = UDim2.fromOffset(HitSize / 2, HitSize / 2), UDim2.fromOffset(HitSize, HitSize)
		Row.buy.Position, Row.buy.Size = UDim2.new(0.5, (HitSize + 6) / 2, 0.5, 0), UDim2.new(1, -HitSize - 6, 1, 0)
	end
end

--[=[
	Updates buy/gift button states and labels across all offer rows and recipient rows.
	@param rows OfferRow array.
	@param player LocalPlayer.
	@param isBusy True while a purchase RPC is in flight.
	@param isOfferAllowed Predicate checking PaidRandomAllowed compliance.
	@param recipientList Players ScrollingFrame inside GiftPicker.
	@param canSelectRecipient True when current gift offer can be dispatched.
	@param selectedRow Currently selected gift OfferRow or nil.
	@param modalTitle GiftPicker offer title TextLabel.
]=]
function RobuxShopResizeHelper.refreshOfferRows(
	rows: { OfferRow },
	player: Player,
	isBusy: boolean,
	isOfferAllowed: (player: Player, offer: Offer) -> boolean,
	recipientList: ScrollingFrame,
	canSelectRecipient: boolean,
	selectedRow: OfferRow?,
	modalTitle: TextLabel
)
	for _, Row: OfferRow in ipairs(rows) do
		const OfferItem = Row.offer
		const State = if player:GetAttribute("PlayerDataReady") ~= true
			then "Loading"
			elseif OfferItem.kind == "Pass" and player:GetAttribute("Owns" .. OfferItem.key) == true then "Owned"
			elseif not isOfferAllowed(player, OfferItem) then "Unavailable"
			elseif isBusy then "Busy"
			elseif (OfferItem.passId or OfferItem.productId or 0) <= 0 then "Unconfigured"
			else "Ready"

		const IsNumeric = State == "Ready" or State == "Unconfigured"
		Row.buy:SetAttribute("PurchaseState", State)
		Row.buy.Active = State == "Ready"
		Row.buyText.Text = if IsNumeric then tostring(Row.price) elseif State == "Busy" then "Please wait" else State
		Row.robux.Visible = IsNumeric
		Row.buyText.Position = if IsNumeric then UDim2.fromScale(0.26, 0.08) else UDim2.fromScale(0.03, 0.08)
		Row.buyText.Size = if IsNumeric then UDim2.fromScale(0.7, 0.84) else UDim2.fromScale(0.94, 0.84)
		RobuxShopWidgetsHelper.setButtonState(Row.buy, Row.buy.Active, nil, nil)

		Row.gift.Active = not isBusy
		RobuxShopWidgetsHelper.setButtonState(
			Row.gift,
			Row.gift.Active,
			Color3.fromRGB(236, 142, 255),
			Color3.fromRGB(159, 58, 208)
		)
	end

	for _, Child: Instance in ipairs(recipientList:GetChildren()) do
		if Child:IsA("Frame") then
			const SelectBtn = Child:FindFirstChild("Select")
			if SelectBtn and SelectBtn:IsA("TextButton") then
				SelectBtn.Active = canSelectRecipient
				RobuxShopWidgetsHelper.setButtonState(SelectBtn, SelectBtn.Active, nil, nil)
			end
		end
	end

	if selectedRow then
		modalTitle.Text =
			`Gift {RobuxShopWidgetsHelper.formatOfferName(selectedRow.offer)} | R$ {selectedRow.giftPrice}`
	end
end

return RobuxShopResizeHelper
