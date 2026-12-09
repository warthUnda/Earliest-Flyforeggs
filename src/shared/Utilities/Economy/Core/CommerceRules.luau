--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const UtilitiesFolder = SharedFolder:WaitForChild("Utilities") :: Folder
const EggsPetsCoreFolder = UtilitiesFolder:WaitForChild("EggsPets") :: Folder

-- Libraries --
const SystemsConfigs = require(SharedFolder:WaitForChild("SystemsConfigs"))
const EggPetMigrateHelper = require(EggsPetsCoreFolder.Changer.EggPetMigrateHelper)

-- Configs --
const MONETIZATION = SystemsConfigs.Monetization
const OFFERS = MONETIZATION.offers
const OFFERS_BY_KEY = MONETIZATION.byKey
const INSTANT_GROWTH_MIN_REMAINING = MONETIZATION.instantGrowth.minimumRemaining
const MAX_SAFE_INTEGER = 9007199254740991
const ENTITLEMENT_KEYS = table.freeze({ "Growth", "Money", "LuckGain" })

type Offer = typeof(OFFERS[1])

-- Tables --
const CommerceRules = {}

-- Local Functions --
const function IsNonNegativeInteger(Value: any): boolean
	return type(Value) == "number" and Value >= 0 and Value <= MAX_SAFE_INTEGER and Value % 1 == 0
end

const function ValidateGiftCredits(GiftCredits: { [any]: any }): boolean
	for PurchaseId: any, Credit: any in pairs(GiftCredits) do
		if
			type(PurchaseId) ~= "string"
			or PurchaseId == ""
			or type(Credit) ~= "table"
			or not OFFERS_BY_KEY[Credit.offer]
			or type(Credit.dispatched) ~= "boolean"
			or not IsNonNegativeInteger(Credit.targetId)
			or (Credit.dispatched and Credit.targetId == 0)
		then
			return false
		end
	end
	return true
end

const function ValidateGiftIntents(GiftIntents: { [any]: any }): boolean
	for ProductKey: any, Intent: any in pairs(GiftIntents) do
		if
			type(ProductKey) ~= "string"
			or type(Intent) ~= "table"
			or not OFFERS_BY_KEY[Intent.offer]
			or type(Intent.token) ~= "string"
			or Intent.token == ""
			or not IsNonNegativeInteger(Intent.targetId)
			or Intent.targetId == 0
		then
			return false
		end
	end
	return true
end

-- Functions --

-- ============================================================================
-- 1. PROFILE VALIDATION & PRODUCT LOOKUP
-- ============================================================================

--[=[
	Validates persisted commerce entitlements, premium egg stocks, growth credits, and gift ledgers.
	@param data any -- Candidate profile data record.
	@return boolean -- True when all commerce fields satisfy schema invariants.
]=]
function CommerceRules.valid(data: any): boolean
	if
		type(data) ~= "table"
		or type(data.Entitlements) ~= "table"
		or type(data.GiftCredits) ~= "table"
		or type(data.GiftIntents) ~= "table"
		or type(data.GiftAmbiguous) ~= "table"
	then
		return false
	end

	for _, Key: string in ipairs(ENTITLEMENT_KEYS) do
		if type(data.Entitlements[Key]) ~= "boolean" then
			return false
		end
	end

	const GiftVersion = if data.GiftStateVersion == nil then 0 else data.GiftStateVersion
	const EarnedPremium = if data.EarnedPremiumEggs == nil then 0 else data.EarnedPremiumEggs
	if
		not IsNonNegativeInteger(data.PremiumEggs)
		or not IsNonNegativeInteger(GiftVersion)
		or not IsNonNegativeInteger(EarnedPremium)
		or not IsNonNegativeInteger(data.InstantGrowthCredits)
		or not IsNonNegativeInteger(data.GrowAllCredits)
	then
		return false
	end
	if data.PremiumEggs + (data.EarnedPremiumEggs or 0) > MAX_SAFE_INTEGER then
		return false
	end
	if not ValidateGiftCredits(data.GiftCredits) or not ValidateGiftIntents(data.GiftIntents) then
		return false
	end

	for ProductKey: any, IsAmbiguous: any in pairs(data.GiftAmbiguous) do
		if type(ProductKey) ~= "string" or IsAmbiguous ~= true then
			return false
		end
	end
	return true
end

--[=[
	Selects which premium egg stock field to consume next, prioritizing earned free eggs over paid stock.
	@param data any -- Player profile data.
	@param paidAllowed boolean -- Whether paid random item regulations allow consuming `PremiumEggs`.
	@return string? -- `"EarnedPremiumEggs"`, `"PremiumEggs"`, or nil if unavailable.
]=]
function CommerceRules.premiumSource(data: any, paidAllowed: boolean): string?
	if (data.EarnedPremiumEggs or 0) > 0 then
		return "EarnedPremiumEggs"
	end
	return if paidAllowed and data.PremiumEggs > 0 then "PremiumEggs" else nil
end

--[=[
	Resolves a developer product ID to its catalog offer and whether it represents a gift purchase.
	@param id number -- Roblox Developer Product ID.
	@return (Offer?, boolean) -- Matching offer and `isGift` flag.
]=]
function CommerceRules.product(id: number): (Offer?, boolean)
	if id <= 0 then
		return nil, false
	end
	for _, Entry: Offer in ipairs(OFFERS) do
		if Entry.giftProductId == id then
			return Entry, true
		end
		if Entry.productId == id then
			return Entry, false
		end
	end
	return nil, false
end

-- ============================================================================
-- 2. GIFT INTENT LIFECYCLE & GROWTH CREDITS
-- ============================================================================

--[=[
	Reserves an outbound gift intent for `product` if none is currently pending.
	@param data any -- Mutable player profile data.
	@param product string -- Stringified gift product ID.
	@param offer string -- Offer key.
	@param targetId number -- Recipient UserId.
	@param token string -- Unique prompt session token.
	@return boolean -- True if reserved; false if already occupied.
]=]
function CommerceRules.reserveGift(data: any, product: string, offer: string, targetId: number, token: string): boolean
	if data.GiftIntents[product] then
		return false
	end
	data.GiftIntents[product] = { offer = offer, targetId = targetId, token = token }
	return true
end

--[=[
	Cancels a matching gift intent token and marks ambiguous state when prompt completion is uncertain.
	@param data any -- Mutable player profile data.
	@param product string -- Stringified gift product ID.
	@param token string -- Prompt session token.
	@param uncertain boolean? -- True when receipt arrival remains possible.
]=]
function CommerceRules.cancelGift(data: any, product: string, token: string, uncertain: boolean?)
	const Intent = data.GiftIntents[product]
	if not Intent or Intent.token ~= token then
		return
	end
	if uncertain then
		data.GiftAmbiguous[product] = true
	end
	data.GiftIntents[product] = nil
end

--[=[
	Records a confirmed gift receipt into `GiftCredits`, binding the intended target unless ambiguous.
	@param data any -- Mutable player profile data.
	@param purchaseId string -- Marketplace receipt PurchaseId.
	@param product string -- Stringified gift product ID.
	@param offer string -- Offer key.
]=]
function CommerceRules.receiveGift(data: any, purchaseId: string, product: string, offer: string)
	if data.GiftCredits[purchaseId] or data.PurchaseIds[purchaseId] then
		return
	end
	const Intent = data.GiftIntents[product]
	const IsUnambiguous = Intent ~= nil and Intent.offer == offer and not data.GiftAmbiguous[product]
	const TargetId = if IsUnambiguous then Intent.targetId else 0
	data.GiftCredits[purchaseId] = { offer = offer, targetId = TargetId, dispatched = false }
	data.GiftIntents[product] = nil
end

--[=[
	Checks whether a placed incubating egg has enough remaining time to qualify for instant growth.
	@param egg any -- Placed egg record.
	@param now number -- Current timestamp.
	@return boolean -- True if eligible for instant growth.
]=]
function CommerceRules.canInstantGrow(egg: any, now: number): boolean
	return egg ~= nil and egg.hatchStartedAt == nil and egg.readyAt - now > INSTANT_GROWTH_MIN_REMAINING
end

--[=[
	Increments stored single-egg instant growth credits.
	@param data any -- Mutable player profile data.
]=]
function CommerceRules.grantInstantGrowth(data: any)
	assert(data.InstantGrowthCredits < MAX_SAFE_INTEGER, "Instant growth stock overflow")
	data.InstantGrowthCredits += 1
end

--[=[
	Increments stored Grow All credits.
	@param data any -- Mutable player profile data.
]=]
function CommerceRules.grantGrowAll(data: any)
	assert(data.GrowAllCredits < MAX_SAFE_INTEGER, "Grow All stock overflow")
	data.GrowAllCredits += 1
end

--[=[
	Consumes one Grow All credit to mature all incubating placed eggs immediately.
	@param data any -- Mutable player profile data.
	@param now number -- Current timestamp.
	@return boolean -- True if at least one egg was matured and credit consumed.
]=]
function CommerceRules.useGrowAll(data: any, now: number): boolean
	if data.GrowAllCredits <= 0 or EggPetMigrateHelper.hatchAll(data.EggPets, now) == 0 then
		return false
	end
	data.GrowAllCredits -= 1
	return true
end

--[=[
	Consumes one Instant Growth credit to mature a specific incubating placed egg immediately.
	@param data any -- Mutable player profile data.
	@param id string -- Placed egg identifier.
	@param now number -- Current timestamp.
	@return boolean -- True if the egg was matured and credit consumed.
]=]
function CommerceRules.useInstantGrowth(data: any, id: string, now: number): boolean
	const TargetEgg = data.EggPets.eggs[id]
	if data.InstantGrowthCredits <= 0 or not CommerceRules.canInstantGrow(TargetEgg, now) then
		return false
	end
	data.InstantGrowthCredits -= 1
	TargetEgg.placedAt = math.min(TargetEgg.placedAt, now - 0.001)
	TargetEgg.readyAt = now
	return true
end

-- ============================================================================
-- 3. OFFER FULFILLMENT & GIFT DELIVERY
-- ============================================================================

--[=[
	Grants a purchased pass entitlement, coin bundle, or premium egg pack directly onto `data`.
	@param data any -- Mutable player profile data.
	@param offer Offer -- Catalog offer to grant.
]=]
function CommerceRules.grant(data: any, offer: Offer)
	if offer.kind == "Pass" then
		data.Entitlements[offer.key] = true
		return
	end
	if offer.kind == "Coins" then
		const NextTotal = data.Coins + offer.amount
		assert(NextTotal > data.Coins and NextTotal < math.huge, "Cash balance cannot represent this purchase")
		data.Coins = NextTotal
		return
	end

	assert(
		data.PremiumEggs + (data.EarnedPremiumEggs or 0) + offer.amount <= MAX_SAFE_INTEGER,
		"Premium egg stock overflow"
	)
	data.PremiumEggs += offer.amount
end

--[=[
	Delivers a gifted offer to a recipient, converting duplicate pass gifts into forwardable gift credits.
	@param data any -- Mutable recipient profile data.
	@param offer Offer -- Gifted catalog offer.
	@param forwardingId string -- Credit key used if the pass is already owned.
]=]
function CommerceRules.grantGift(data: any, offer: Offer, forwardingId: string)
	if offer.kind == "Pass" and data.Entitlements[offer.key] then
		data.GiftCredits[forwardingId] = { offer = offer.key, targetId = 0, dispatched = false }
		return
	end
	CommerceRules.grant(data, offer)
end

return table.freeze(CommerceRules)
