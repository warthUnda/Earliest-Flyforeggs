--!strict
--!native
--!optimize 2

-- Services --
const HttpService = game:GetService("HttpService") :: HttpService
const MarketplaceService = game:GetService("MarketplaceService") :: MarketplaceService
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const ServerScriptService = game:GetService("ServerScriptService") :: ServerScriptService

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const SystemsConfigs = require(SharedFolder:WaitForChild("SystemsConfigs"))
const EconomyCore = SharedFolder:WaitForChild("Utilities"):WaitForChild("Economy"):WaitForChild("Core") :: Folder

const ServerRoot = ServerScriptService:WaitForChild("Server") :: Folder
const ObjectsFolder = ServerRoot:WaitForChild("Objects") :: Folder
const EggsPetsController = ObjectsFolder:WaitForChild("EggsPets"):WaitForChild("Controller") :: Folder

-- Libraries --
const Rules = require(EconomyCore:WaitForChild("CommerceRules"))
const EggPets = require(EggsPetsController:WaitForChild("EggPets"))
const Progress = require(script.Parent:WaitForChild("BossProgress"))
const MailboxHelper = require(script.Parent:WaitForChild("CommerceMailboxHelper"))

-- Configs --
const Catalog = SystemsConfigs.Monetization

type Offer = MailboxHelper.Offer
type PromptRecord = MailboxHelper.PromptRecord

export type PurchaseContext = {
	prompts: { [Player]: PromptRecord },
	lastGiftPrompt: { [Player]: number },
	allowed: (Player, Offer) -> boolean,
	commit: (Player, string, (Progress.PlayerData) -> ()) -> Enum.ProductPurchaseDecision,
	commitGiftState: (Player, (Progress.PlayerData) -> ()) -> boolean,
	dispatch: (Player, string) -> boolean,
}

-- Tables --
const CommercePurchaseHelper = {}

-- Local Functions --
const function ValidRecipientId(SenderId: number, TargetId: any): boolean
	return type(TargetId) == "number"
		and TargetId > 0
		and TargetId <= 9007199254740991
		and TargetId % 1 == 0
		and TargetId ~= SenderId
end

-- Functions --

-- ============================================================================
-- 1. PERSONAL & GIFT PURCHASE PROMPTS, GIFT SENDING & RECEIPT SETTLEMENT
-- ============================================================================

--[=[
	Validates and prompts a personal GamePass or Developer Product purchase.

	@param Context PurchaseContext -- Shared Commerce purchase state.
	@param TargetPlayer Player -- Purchasing player.
	@param Key any -- Offer key in MonetizationConfig.
	@param IsGift any -- Boolean gift flag (rejected here when truthy without recipient).
	@return boolean -- True when prompt opened.
	@return string -- Status message for UI feedback.
]=]
function CommercePurchaseHelper.Purchase(
	Context: PurchaseContext,
	TargetPlayer: Player,
	Key: any,
	IsGift: any
): (boolean, string)
	if IsGift then
		return false, "Choose a recipient first."
	end
	const FoundOffer = if type(Key) == "string" then Catalog.byKey[Key] else nil
	const Data = Progress.dataOf(TargetPlayer)
	if not FoundOffer or not Data then
		return false, "Your shop is still loading."
	end
	if not Context.allowed(TargetPlayer, FoundOffer) then
		return false, "This offer is unavailable for your account."
	end
	const EntitlementsMap = Data.Entitlements :: { [string]: boolean }
	if FoundOffer.kind == "Pass" and EntitlementsMap[FoundOffer.key] then
		return false, "You already own this boost."
	end
	if Context.prompts[TargetPlayer] then
		return false, "Finish your current purchase first."
	end
	const AssetId = FoundOffer.passId or FoundOffer.productId or 0
	if AssetId <= 0 then
		return false, "This offer is coming soon."
	end
	const Ok = pcall(function()
		if FoundOffer.kind == "Pass" then
			MarketplaceService:PromptGamePassPurchase(TargetPlayer, AssetId)
		else
			MarketplaceService:PromptProductPurchase(TargetPlayer, AssetId)
		end
	end)
	return Ok, if Ok then "Purchase prompt opened." else "The purchase prompt could not open."
end

--[=[
	Reserves a durable gift intent for an online recipient and opens the gift Developer Product prompt.

	@param Context PurchaseContext -- Shared Commerce purchase state.
	@param TargetPlayer Player -- Gifting player.
	@param Key any -- Offer key in MonetizationConfig.
	@param TargetId any -- Recipient UserId.
	@return boolean -- True when gift intent saved and prompt opened.
	@return string -- Status message for UI feedback.
]=]
function CommercePurchaseHelper.PurchaseGift(
	Context: PurchaseContext,
	TargetPlayer: Player,
	Key: any,
	TargetId: any
): (boolean, string)
	const FoundOffer = if type(Key) == "string" then Catalog.byKey[Key] else nil
	const Data = Progress.dataOf(TargetPlayer)
	if not FoundOffer or not Data then
		return false, "Your shop is still loading."
	end
	if not ValidRecipientId(TargetPlayer.UserId, TargetId) then
		return false, "Choose another player to receive the gift."
	end
	const RecipientId = TargetId :: number
	const Recipient = Players:GetPlayerByUserId(RecipientId)
	const RecipientData = if Recipient then Progress.dataOf(Recipient) else nil
	if not Recipient or not RecipientData then
		return false, "Choose an online player whose data has loaded."
	end
	if
		not Context.allowed(TargetPlayer, FoundOffer)
		or not Context.allowed(Recipient, FoundOffer)
		or TargetPlayer:GetAttribute("CanGiftPaidItems") ~= true
		or Recipient:GetAttribute("CanGiftPaidItems") ~= true
	then
		return false, "This gift is unavailable for one of these accounts."
	end
	const RecipientEntitlements = RecipientData.Entitlements :: { [string]: boolean }
	if FoundOffer.kind == "Pass" and RecipientEntitlements[FoundOffer.key] then
		return false, "That player already owns this boost."
	end
	if FoundOffer.giftProductId <= 0 then
		return false, "This offer is coming soon."
	end

	const ProductKey = tostring(FoundOffer.giftProductId)
	if Context.prompts[TargetPlayer] then
		return false, "Finish your current purchase first."
	end
	const Now = os.clock()
	if Now - (Context.lastGiftPrompt[TargetPlayer] or -math.huge) < 5 then
		return false, "Please wait a few seconds before opening another gift."
	end
	Context.lastGiftPrompt[TargetPlayer] = Now

	const PreviousIntent = Data.GiftIntents[ProductKey]
	if PreviousIntent then
		const Cancelled = Context.commitGiftState(TargetPlayer, function(CurrentData: Progress.PlayerData)
			Rules.cancelGift(CurrentData, ProductKey, PreviousIntent.token, true)
		end)
		if not Cancelled then
			return false, "Your previous purchase is still saving. Try again shortly."
		end
	end

	const Token = HttpService:GenerateGUID(false)
	const ActivePrompt: PromptRecord = { product = ProductKey, token = Token }
	Context.prompts[TargetPlayer] = ActivePrompt
	const Saved = Context.commitGiftState(TargetPlayer, function(CurrentData: Progress.PlayerData)
		assert(Rules.reserveGift(CurrentData, ProductKey, FoundOffer.key, RecipientId, Token), "Gift intent already reserved")
	end)
	if not Saved then
		Context.prompts[TargetPlayer] = nil
		return false, "Your gift selection could not be saved. Try again shortly."
	end

	const CurrentData = Progress.dataOf(TargetPlayer)
	const SavedIntent = if CurrentData then CurrentData.GiftIntents[ProductKey] else nil
	if
		CurrentData ~= Data
		or Context.prompts[TargetPlayer] ~= ActivePrompt
		or not SavedIntent
		or SavedIntent.token ~= Token
	then
		if Context.prompts[TargetPlayer] == ActivePrompt then
			Context.prompts[TargetPlayer] = nil
		end
		return false, "Your gift selection changed. Please choose it again."
	end

	const Ok = pcall(
		MarketplaceService.PromptProductPurchase,
		MarketplaceService,
		TargetPlayer,
		FoundOffer.giftProductId
	)
	if not Ok then
		Context.commitGiftState(TargetPlayer, function(LatestData: Progress.PlayerData)
			Rules.cancelGift(LatestData, ProductKey, Token, true)
		end)
		Context.prompts[TargetPlayer] = nil
	end
	return Ok, if Ok then "Purchase prompt opened." else "The purchase prompt could not open."
end

--[=[
	Binds an unassigned or retryable gift credit to an online recipient and dispatches it.

	@param Context PurchaseContext -- Shared Commerce purchase state.
	@param TargetPlayer Player -- Sender player.
	@param RawCreditId any -- Gift credit ID string.
	@param TargetId any -- Recipient UserId.
	@return boolean -- True when dispatched.
	@return string -- Status message for UI feedback.
]=]
function CommercePurchaseHelper.SendGift(
	Context: PurchaseContext,
	TargetPlayer: Player,
	RawCreditId: any,
	TargetId: any
): (boolean, string)
	if not ValidRecipientId(TargetPlayer.UserId, TargetId) then
		return false, "Choose another player to receive the gift."
	end
	const RecipientId = TargetId :: number
	const CreditId = if type(RawCreditId) == "string" then RawCreditId else ""
	const Data = Progress.dataOf(TargetPlayer)
	const Credit = if Data and CreditId ~= "" then Data.GiftCredits[CreditId] else nil
	if not Credit or Credit.dispatched then
		return false, "That gift credit is unavailable."
	end

	const FoundOffer = Catalog.byKey[Credit.offer]
	if Credit.targetId ~= 0 and Credit.targetId ~= RecipientId then
		return false, "This gift is already reserved for another player."
	end
	if Credit.targetId == 0 then
		const Recipient = Players:GetPlayerByUserId(RecipientId)
		const RecipientData = if Recipient then Progress.dataOf(Recipient) else nil
		if not Recipient or not RecipientData or not FoundOffer then
			return false, "Choose an online player whose data has loaded."
		end
		if
			not Context.allowed(TargetPlayer, FoundOffer)
			or not Context.allowed(Recipient, FoundOffer)
			or TargetPlayer:GetAttribute("CanGiftPaidItems") ~= true
			or Recipient:GetAttribute("CanGiftPaidItems") ~= true
		then
			return false, "This gift is unavailable for one of these accounts."
		end
		const RecipientEntitlements = RecipientData.Entitlements :: { [string]: boolean }
		if FoundOffer.kind == "Pass" and RecipientEntitlements[FoundOffer.key] then
			return false, "That player already owns this boost."
		end
		const Saved = Context.commitGiftState(TargetPlayer, function(CurrentData: Progress.PlayerData)
			CurrentData.GiftCredits[CreditId].targetId = RecipientId
		end)
		if not Saved then
			return false, "Your gift is reserved. Try sending it again shortly."
		end
	end

	const Sent = Context.dispatch(TargetPlayer, CreditId)
	return Sent, if Sent then "Gift sent!" else "Your gift is saved and waiting for delivery. Try again shortly."
end

--[=[
	MarketplaceService.ProcessReceipt handler routing InstantGrowth, Catalog offers/gifts,
	and EggPets GrowAll receipts through durable profile saves.

	@param Context PurchaseContext -- Shared Commerce purchase state.
	@param ReceiptInfo any -- MarketplaceService receipt dictionary.
	@return Enum.ProductPurchaseDecision -- Durable receipt settlement decision.
]=]
function CommercePurchaseHelper.ProcessReceipt(
	Context: PurchaseContext,
	ReceiptInfo: any
): Enum.ProductPurchaseDecision
	if Catalog.instantGrowth.productId > 0 and ReceiptInfo.ProductId == Catalog.instantGrowth.productId then
		const Buyer = Players:GetPlayerByUserId(ReceiptInfo.PlayerId)
		if not Buyer or type(ReceiptInfo.PurchaseId) ~= "string" or ReceiptInfo.PurchaseId == "" then
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end
		return Context.commit(Buyer, ReceiptInfo.PurchaseId, Rules.grantInstantGrowth)
	end

	const FoundOffer: Offer?, IsGift: boolean = Rules.product(ReceiptInfo.ProductId)
	if not FoundOffer then
		return EggPets.processReceipt(ReceiptInfo)
	end

	const Buyer = Players:GetPlayerByUserId(ReceiptInfo.PlayerId)
	if not Buyer or type(ReceiptInfo.PurchaseId) ~= "string" or ReceiptInfo.PurchaseId == "" then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	if Progress.settlePetIncome(Buyer) == nil then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	const Decision = Context.commit(Buyer, ReceiptInfo.PurchaseId, function(Data: Progress.PlayerData)
		if IsGift then
			Rules.receiveGift(Data, ReceiptInfo.PurchaseId, tostring(ReceiptInfo.ProductId), FoundOffer.key)
		else
			Rules.grant(Data, FoundOffer)
		end
	end)
	if IsGift and Decision == MailboxHelper.GRANTED then
		task.spawn(Context.dispatch, Buyer, ReceiptInfo.PurchaseId)
	end
	return Decision
end

return CommercePurchaseHelper
