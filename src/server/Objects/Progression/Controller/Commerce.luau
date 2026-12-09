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
const SharedUtilities = SharedFolder:WaitForChild("Utilities") :: Folder
const EconomyCore = SharedUtilities:WaitForChild("Economy"):WaitForChild("Core") :: Folder
const NetworkCore = SharedUtilities:WaitForChild("Network"):WaitForChild("Core") :: Folder
const NetworkController = SharedUtilities:WaitForChild("Network"):WaitForChild("Controller") :: Folder

const ServerRoot = ServerScriptService:WaitForChild("Server") :: Folder
const ObjectsFolder = ServerRoot:WaitForChild("Objects") :: Folder
const EggsPetsController = ObjectsFolder:WaitForChild("EggsPets"):WaitForChild("Controller") :: Folder

-- Libraries --
const Rules = require(EconomyCore:WaitForChild("CommerceRules"))
const Network = require(NetworkController:WaitForChild("GliderNetwork"))
const NetworkSchema = require(NetworkCore:WaitForChild("NetworkSchema"))
const EggPets = require(EggsPetsController:WaitForChild("EggPets"))
const Progress = require(script.Parent:WaitForChild("BossProgress"))
const MailboxHelper = require(script.Parent:WaitForChild("CommerceMailboxHelper"))
const PurchaseHelper = require(script.Parent:WaitForChild("CommercePurchaseHelper"))
const SessionHelper = require(script.Parent:WaitForChild("CommerceSessionHelper"))

-- Configs --
type Offer = MailboxHelper.Offer
type RetryOwner = MailboxHelper.RetryOwner
type PromptRecord = MailboxHelper.PromptRecord

-- Variables --
local Started = false :: boolean

-- Tables --
const Watchers = {} :: { [Player]: RBXScriptConnection }
const Draining = {} :: { [Player]: boolean }
const Redrain = {} :: { [Player]: boolean }
const Working = {} :: { [Player]: boolean }
const LastRequest = {} :: { [Player]: number }
const PolicyTasks = {} :: { [Player]: thread }
const RetryOwners = {} :: { [Player]: RetryOwner }
const Prompts = {} :: { [Player]: PromptRecord }
const LastGiftPrompt = {} :: { [Player]: number }
const Commerce = {}

-- Local Functions --
const function CancelReadRetries(TargetPlayer: Player)
	MailboxHelper.CancelRetry(RetryOwners, TargetPlayer, "pass", nil)
	MailboxHelper.CancelRetry(RetryOwners, TargetPlayer, "inbox", nil)
end

const function IsOfferAllowed(TargetPlayer: Player, TargetOffer: Offer): boolean
	return (TargetOffer.kind ~= "Eggs" and TargetOffer.key ~= "LuckGain") or TargetPlayer:GetAttribute("PaidRandomAllowed") == true
end

const function ProjectEntitlements(TargetPlayer: Player)
	const Data = Progress.dataOf(TargetPlayer)
	if not Data then
		return
	end
	const MoneyChanged = TargetPlayer:GetAttribute("OwnsMoney") ~= Data.Entitlements.Money
	const EntitlementsMap = Data.Entitlements :: { [string]: boolean }
	for _, Key: string in { "Growth", "Money", "LuckGain" } do
		TargetPlayer:SetAttribute("Owns" .. Key, EntitlementsMap[Key])
	end
	TargetPlayer:SetAttribute("PremiumEggs", Data.PremiumEggs)
	TargetPlayer:SetAttribute("EarnedPremiumEggs", Data.EarnedPremiumEggs)
	TargetPlayer:SetAttribute("InstantGrowthCredits", Data.InstantGrowthCredits)
	TargetPlayer:SetAttribute("GrowAllCredits", Data.GrowAllCredits)
	TargetPlayer:SetAttribute("Coins", Data.Coins)

	const PendingCredits = {} :: { [string]: { offer: string, targetId: number, dispatched: boolean } }
	for CreditId: string, Credit in Data.GiftCredits do
		if not Credit.dispatched then
			PendingCredits[CreditId] = Credit
		end
	end
	TargetPlayer:SetAttribute("GiftCreditsJSON", HttpService:JSONEncode(PendingCredits))
	EggPets.refreshGrowth(TargetPlayer)
	if MoneyChanged then
		EggPets.reconcile(TargetPlayer)
	end
end

const function CommitPurchase(TargetPlayer: Player, PurchaseId: string, Grant: (Progress.PlayerData) -> ()): Enum.ProductPurchaseDecision
	const Ok: boolean, DecisionOrErr: any = pcall(Progress.processPurchase, TargetPlayer, PurchaseId, Grant)
	if not Ok then
		warn("[Commerce] reward could not be saved", PurchaseId, DecisionOrErr)
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	const Projected: boolean, Problem: any = pcall(ProjectEntitlements, TargetPlayer)
	if not Projected then
		warn("[Commerce] saved reward display could not refresh", Problem)
	end
	return DecisionOrErr :: Enum.ProductPurchaseDecision
end

const function CommitGiftState(TargetPlayer: Player, Change: (Progress.PlayerData) -> ()): boolean
	const Saved = Progress.updateGiftState(TargetPlayer, Change)
	if Saved then
		const Projected: boolean, Problem: any = pcall(ProjectEntitlements, TargetPlayer)
		if not Projected then
			warn("[Commerce] saved gift display could not refresh", Problem)
		end
	end
	return Saved
end

const MailboxContext: MailboxHelper.MailboxContext = {
	retryOwners = RetryOwners,
	draining = Draining,
	redrain = Redrain,
	allowed = IsOfferAllowed,
	commit = CommitPurchase,
	commitGiftState = CommitGiftState,
}

const PurchaseContext: PurchaseHelper.PurchaseContext = {
	prompts = Prompts,
	lastGiftPrompt = LastGiftPrompt,
	allowed = IsOfferAllowed,
	commit = CommitPurchase,
	commitGiftState = CommitGiftState,
	dispatch = function(TargetPlayer: Player, CreditId: string): boolean
		return MailboxHelper.Dispatch(MailboxContext, TargetPlayer, CreditId)
	end,
}

const SessionContext: SessionHelper.SessionContext = {
	watchers = Watchers,
	policyTasks = PolicyTasks,
	retryOwners = RetryOwners,
	mailboxContext = MailboxContext,
	project = ProjectEntitlements,
	commit = CommitPurchase,
	cancelReadRetries = CancelReadRetries,
}

const function RunRateLimitedRequest(
	TargetPlayer: Player?,
	Callback: (Player, ...any) -> (boolean, string),
	...: any
): Network.ActionResponse
	if not TargetPlayer or TargetPlayer.Parent ~= Players then
		return { ok = false, message = "Disconnected" }
	end
	if Working[TargetPlayer] or os.clock() - (LastRequest[TargetPlayer] or -math.huge) < 0.5 then
		return { ok = false, message = "Please wait a moment." }
	end
	Working[TargetPlayer], LastRequest[TargetPlayer] = true, os.clock()
	const Ok: boolean, SuccessOrErr: any, Message: any = pcall(Callback, TargetPlayer, ...)
	Working[TargetPlayer] = nil
	if not Ok then
		warn("[Commerce] request failed", SuccessOrErr)
		return { ok = false, message = "Please try again shortly." }
	end
	return { ok = SuccessOrErr == true, message = tostring(Message or "") }
end

-- Functions --

-- ============================================================================
-- 1. MARKETPLACE RECEIPTS, POLICY COMPLIANCE & GIFT NETWORKING
-- ============================================================================

--[=[
	Starts MarketplaceService receipt processing, cross-server gift mailbox delivery,
	PolicyService compliance checks, and shop/gift network callbacks.
]=]
function Commerce.start()
	if Started then
		return
	end
	Started = true

	MarketplaceService.ProcessReceipt = function(ReceiptInfo: any): Enum.ProductPurchaseDecision
		return PurchaseHelper.ProcessReceipt(PurchaseContext, ReceiptInfo)
	end
	MailboxHelper.SubscribeGifts(MailboxContext)

	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(TargetPlayer: Player, PassId: number, Purchased: boolean)
		if Purchased then
			task.spawn(SessionHelper.RefreshPasses, SessionContext, TargetPlayer, PassId, false)
		end
	end)

	MarketplaceService.PromptProductPurchaseFinished:Connect(function(UserId: number, ProductId: number, Purchased: boolean)
		const TargetPlayer = Players:GetPlayerByUserId(UserId)
		const ActivePrompt = if TargetPlayer then Prompts[TargetPlayer] else nil
		if not TargetPlayer or not ActivePrompt or ActivePrompt.product ~= tostring(ProductId) then
			return
		end
		if not Purchased then
			CommitGiftState(TargetPlayer, function(Data: Progress.PlayerData)
				Rules.cancelGift(Data, ActivePrompt.product, ActivePrompt.token)
			end)
		end
		if Prompts[TargetPlayer] == ActivePrompt then
			Prompts[TargetPlayer] = nil
		end
	end)

	Network.queries.PurchaseGift.listen(function(Payload: Network.PurchaseGiftRequest, TargetPlayer: Player): Network.ActionResponse
		if not NetworkSchema.ValidString(Payload.key, 1, 256) or not NetworkSchema.ValidFiniteNumber(Payload.targetId) then
			return { ok = false, message = "Invalid request" }
		end
		return RunRateLimitedRequest(TargetPlayer, function(Buyer: Player, OfferKey: any, RecipientId: any)
			return PurchaseHelper.PurchaseGift(PurchaseContext, Buyer, OfferKey, RecipientId)
		end, Payload.key, Payload.targetId)
	end)
	Network.queries.PurchaseOffer.listen(function(Payload: Network.PurchaseOfferRequest, TargetPlayer: Player): Network.ActionResponse
		if not NetworkSchema.ValidString(Payload.key, 1, 256) then
			return { ok = false, message = "Invalid request" }
		end
		return RunRateLimitedRequest(TargetPlayer, function(Buyer: Player, OfferKey: any, GiftFlag: any)
			return PurchaseHelper.Purchase(PurchaseContext, Buyer, OfferKey, GiftFlag)
		end, Payload.key, Payload.gift)
	end)
	Network.queries.SendGift.listen(function(Payload: Network.SendGiftRequest, TargetPlayer: Player): Network.ActionResponse
		if not NetworkSchema.ValidString(Payload.creditId, 1, 512) or not NetworkSchema.ValidFiniteNumber(Payload.targetId) then
			return { ok = false, message = "Invalid request" }
		end
		return RunRateLimitedRequest(TargetPlayer, function(Sender: Player, RawId: any, RecipientId: any)
			return PurchaseHelper.SendGift(PurchaseContext, Sender, RawId, RecipientId)
		end, Payload.creditId, Payload.targetId)
	end)
	Network.queries.ClaimPremiumEgg.listen(function(_Payload: nil, TargetPlayer: Player): Network.ActionResponse
		return RunRateLimitedRequest(TargetPlayer, EggPets.claimPremium)
	end)
	Network.queries.RequestInstantGrowth.listen(function(Payload: Network.InstantGrowthRequest, TargetPlayer: Player): Network.ActionResponse
		if not NetworkSchema.ValidString(Payload.eggId, 1, 256) then
			return { ok = false, message = "Invalid request" }
		end
		return RunRateLimitedRequest(TargetPlayer, EggPets.requestInstantGrowth, Payload.eggId, Payload.redeemOnly)
	end)

	Players.PlayerAdded:Connect(function(JoinedPlayer: Player)
		SessionHelper.WatchPlayer(SessionContext, JoinedPlayer)
	end)
	Players.PlayerRemoving:Connect(function(LeavingPlayer: Player)
		CancelReadRetries(LeavingPlayer)
		LastGiftPrompt[LeavingPlayer] = nil
		const PolicyTask = PolicyTasks[LeavingPlayer]
		PolicyTasks[LeavingPlayer] = nil
		if PolicyTask then
			task.cancel(PolicyTask)
		end
		const Watcher = Watchers[LeavingPlayer]
		if Watcher then
			Watcher:Disconnect()
			Watchers[LeavingPlayer] = nil
		end
		Prompts[LeavingPlayer], Redrain[LeavingPlayer], Working[LeavingPlayer], LastRequest[LeavingPlayer] = nil, nil, nil, nil
	end)

	for _, ExistingPlayer: Player in Players:GetPlayers() do
		SessionHelper.WatchPlayer(SessionContext, ExistingPlayer)
	end
end

return Commerce
