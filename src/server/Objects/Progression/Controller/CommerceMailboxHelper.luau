--!strict
--!native
--!optimize 2

-- Services --
const DataStoreService = game:GetService("DataStoreService") :: DataStoreService
const HttpService = game:GetService("HttpService") :: HttpService
const MessagingService = game:GetService("MessagingService") :: MessagingService
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const SystemsConfigs = require(SharedFolder:WaitForChild("SystemsConfigs"))
const EconomyCore = SharedFolder:WaitForChild("Utilities"):WaitForChild("Economy"):WaitForChild("Core") :: Folder

-- Libraries --
const Rules = require(EconomyCore:WaitForChild("CommerceRules"))
const Progress = require(script.Parent:WaitForChild("BossProgress"))

-- Configs --
const Catalog = SystemsConfigs.Monetization
const MAX_LOADING_RETRIES = 4 :: number
const GRANTED = Enum.ProductPurchaseDecision.PurchaseGranted
const MAILBOX_NAME = if RunService:IsStudio() then "FlyForeverGifts_v1_Studio" else "FlyForeverGifts_v1"
const GIFT_TOPIC = if RunService:IsStudio() then "FlyForeverGifts_v1_Studio" else "FlyForeverGifts_v1"

export type Offer = typeof(Catalog.offers[1])
export type RetryKey = "pass" | "inbox"

export type RetryEntry = {
	data: Progress.PlayerData,
	waiting: boolean,
	thread: thread?,
}

export type RetryOwner = {
	pass: RetryEntry?,
	inbox: RetryEntry?,
}

export type PromptRecord = {
	product: string,
	token: string,
}

export type MailboxContext = {
	retryOwners: { [Player]: RetryOwner },
	draining: { [Player]: boolean },
	redrain: { [Player]: boolean },
	allowed: (Player, Offer) -> boolean,
	commit: (Player, string, (Progress.PlayerData) -> ()) -> Enum.ProductPurchaseDecision,
	commitGiftState: (Player, (Progress.PlayerData) -> ()) -> boolean,
}

-- Variables --
const StoreOk, StoreResult = pcall(DataStoreService.GetDataStore, DataStoreService, MAILBOX_NAME)
const MailboxStore: DataStore? = if StoreOk then StoreResult else nil
const ReadOptions = Instance.new("DataStoreGetOptions")
ReadOptions.UseCache = false

-- Tables --
const CommerceMailboxHelper = {
	MAX_LOADING_RETRIES = MAX_LOADING_RETRIES,
	GRANTED = GRANTED,
	GIFT_TOPIC = GIFT_TOPIC,
}

-- Functions --

-- ============================================================================
-- 1. RETRY LIFECYCLE & GIFT MAILBOX DELIVERY / DISPATCH
-- ============================================================================

--[=[
	Cancels a suspended inbox or pass ownership retry loop for a player.

	@param RetryOwners { [Player]: RetryOwner } -- Active retry map.
	@param TargetPlayer Player -- Player whose retry should be cancelled.
	@param Key RetryKey -- "pass" or "inbox".
	@param ExpectedData Progress.PlayerData? -- Optional profile identity guard.
]=]
function CommerceMailboxHelper.CancelRetry(RetryOwners: { [Player]: RetryOwner }, TargetPlayer: Player, Key: RetryKey, ExpectedData: Progress.PlayerData?)
	const Owner = RetryOwners[TargetPlayer]
	const State = if Owner then (if Key == "pass" then Owner.pass else Owner.inbox) else nil
	if not Owner or not State or (ExpectedData and State.data ~= ExpectedData) then
		return
	end
	if Key == "pass" then
		Owner.pass = nil
	else
		Owner.inbox = nil
	end
	if Owner.pass == nil and Owner.inbox == nil then
		RetryOwners[TargetPlayer] = nil
	end
	const ActiveThread = State.thread
	if State.waiting and ActiveThread and coroutine.status(ActiveThread) == "suspended" then
		task.cancel(ActiveThread)
	end
end

--[=[
	Schedules exponential backoff retries when the cross-server gift inbox fails to read.

	@param Context MailboxContext -- Shared Commerce mailbox state.
	@param TargetPlayer Player -- Recipient player.
	@param Data Progress.PlayerData -- Active profile data snapshot.
]=]
function CommerceMailboxHelper.RetryInbox(Context: MailboxContext, TargetPlayer: Player, Data: Progress.PlayerData)
	const ExistingOwner = Context.retryOwners[TargetPlayer]
	if ExistingOwner and ExistingOwner.inbox and ExistingOwner.inbox.data == Data then
		return
	end
	CommerceMailboxHelper.CancelRetry(Context.retryOwners, TargetPlayer, "inbox", nil)
	const NextOwner: RetryOwner = Context.retryOwners[TargetPlayer] or {}
	Context.retryOwners[TargetPlayer] = NextOwner

	const State: RetryEntry = { data = Data, waiting = true, thread = nil }
	NextOwner.inbox = State
	State.thread = task.defer(function()
		for Attempt = 1, MAX_LOADING_RETRIES do
			if Context.retryOwners[TargetPlayer] ~= NextOwner or NextOwner.inbox ~= State then
				return
			end
			State.waiting = true
			task.wait(2 ^ (Attempt - 1))
			State.waiting = false
			if TargetPlayer.Parent ~= Players or Progress.dataOf(TargetPlayer) ~= Data or Context.retryOwners[TargetPlayer] ~= NextOwner or NextOwner.inbox ~= State or not CommerceMailboxHelper.Deliver(Context, TargetPlayer, true) then
				CommerceMailboxHelper.CancelRetry(Context.retryOwners, TargetPlayer, "inbox", Data)
				return
			end
		end
		if Context.retryOwners[TargetPlayer] == NextOwner and NextOwner.inbox == State then
			CommerceMailboxHelper.CancelRetry(Context.retryOwners, TargetPlayer, "inbox", Data)
			warn("[Commerce] gift inbox remains unavailable after retries", TargetPlayer.UserId)
		end
	end)
end

--[=[
	Drains pending gift entries from a player's DataStore mailbox and commits grants durably.

	@param Context MailboxContext -- Shared Commerce mailbox state.
	@param TargetPlayer Player -- Recipient player.
	@param Retrying boolean? -- True when called from an active retry loop.
	@return boolean -- True when reading failed and should continue retrying.
]=]
function CommerceMailboxHelper.Deliver(Context: MailboxContext, TargetPlayer: Player, Retrying: boolean?): boolean
	if TargetPlayer:GetAttribute("CanGiftPaidItems") ~= true then
		return false
	end
	if Context.draining[TargetPlayer] then
		Context.redrain[TargetPlayer] = true
		return false
	end
	const Data = Progress.dataOf(TargetPlayer)
	if not Data or not MailboxStore or TargetPlayer.Parent ~= Players then
		CommerceMailboxHelper.CancelRetry(Context.retryOwners, TargetPlayer, "inbox", nil)
		return false
	end

	Context.draining[TargetPlayer] = true
	const Ok: boolean, EntriesOrErr: any = pcall(MailboxStore.GetAsync, MailboxStore, tostring(TargetPlayer.UserId), ReadOptions)
	if TargetPlayer.Parent ~= Players or Progress.dataOf(TargetPlayer) ~= Data then
		Context.draining[TargetPlayer] = nil
		CommerceMailboxHelper.CancelRetry(Context.retryOwners, TargetPlayer, "inbox", Data)
		return false
	end

	if Ok and type(EntriesOrErr) == "table" then
		for RawId: any, Entry: any in EntriesOrErr :: { [any]: any } do
			const OfferKey = if type(Entry) == "table" then Entry.offer else nil
			const FoundOffer = if type(OfferKey) == "string" then Catalog.byKey[OfferKey] else nil
			if type(RawId) ~= "string" or not FoundOffer or not Context.allowed(TargetPlayer, FoundOffer) then
				continue
			end
			if Progress.settlePetIncome(TargetPlayer) == nil then
				break
			end
			const ForwardingId = HttpService:GenerateGUID(false)
			const Decision = Context.commit(TargetPlayer, "gift:" .. RawId, function(CurrentData: Progress.PlayerData)
				Rules.grantGift(CurrentData, FoundOffer, ForwardingId)
			end)
			if Decision == GRANTED and MailboxStore then
				const Removed: boolean, Reason: any = pcall(MailboxStore.UpdateAsync, MailboxStore, tostring(TargetPlayer.UserId), function(CurrentMailbox: any): any
					if type(CurrentMailbox) ~= "table" then
						return nil
					end
					CurrentMailbox[RawId] = nil
					return CurrentMailbox
				end)
				if not Removed then
					warn("[Commerce] gift cleanup will retry on next join", Reason)
				end
			end
		end
	elseif not Ok then
		warn("[Commerce] gift inbox unavailable", TargetPlayer.UserId, EntriesOrErr)
	end

	Context.draining[TargetPlayer] = nil
	if Ok then
		CommerceMailboxHelper.CancelRetry(Context.retryOwners, TargetPlayer, "inbox", Data)
	elseif not Retrying then
		CommerceMailboxHelper.RetryInbox(Context, TargetPlayer, Data)
	end
	if Context.redrain[TargetPlayer] then
		Context.redrain[TargetPlayer] = nil
		task.defer(CommerceMailboxHelper.Deliver, Context, TargetPlayer, false)
	end
	return not Ok
end

--[=[
	Writes a durably bound gift credit into the recipient's DataStore mailbox and
	publishes a cross-server MessagingService notification.

	@param Context MailboxContext -- Shared Commerce mailbox state.
	@param TargetPlayer Player -- Sender player.
	@param CreditId string -- Gift credit ID.
	@return boolean -- True when dispatched and marked durably on the sender profile.
]=]
function CommerceMailboxHelper.Dispatch(Context: MailboxContext, TargetPlayer: Player, CreditId: string): boolean
	if TargetPlayer:GetAttribute("CanGiftPaidItems") ~= true then
		return false
	end
	const Data = Progress.dataOf(TargetPlayer)
	const Credit = if Data then Data.GiftCredits[CreditId] else nil
	const FoundOffer = if Credit then Catalog.byKey[Credit.offer] else nil
	if not Data or not Credit or Credit.dispatched or Credit.targetId <= 0 or not FoundOffer or not Context.allowed(TargetPlayer, FoundOffer) then
		return false
	end
	const TargetId = Credit.targetId
	if not Progress.giftRecipientSaved(TargetPlayer, CreditId, TargetId) and not Context.commitGiftState(TargetPlayer, function(_Current: Progress.PlayerData) end) then
		return false
	end
	if Progress.dataOf(TargetPlayer) ~= Data or Credit.targetId ~= TargetId or Credit.dispatched or not MailboxStore then
		return false
	end

	const Ok: boolean, StoredOrErr: any = pcall(MailboxStore.UpdateAsync, MailboxStore, tostring(Credit.targetId), function(RawEntries: any): any
		const Entries: { [string]: any } = if type(RawEntries) == "table" then RawEntries else {}
		local Count = 0 :: number
		for _ in Entries do
			Count += 1
		end
		if not Entries[CreditId] and Count >= 1000 then
			return nil
		end
		Entries[CreditId] = { offer = Credit.offer, senderId = TargetPlayer.UserId }
		return Entries
	end)
	if not Ok or type(StoredOrErr) ~= "table" or not StoredOrErr[CreditId] then
		warn("[Commerce] gift remains reserved for delivery", CreditId, StoredOrErr)
		return false
	end

	const Saved = Context.commitGiftState(TargetPlayer, function(CurrentData: Progress.PlayerData)
		CurrentData.GiftCredits[CreditId].dispatched = true
	end)
	const OnlineRecipient = Players:GetPlayerByUserId(Credit.targetId)
	if OnlineRecipient then
		task.spawn(CommerceMailboxHelper.Deliver, Context, OnlineRecipient, false)
	end
	task.spawn(function()
		const Published: boolean, Problem: any = pcall(MessagingService.PublishAsync, MessagingService, GIFT_TOPIC, Credit.targetId)
		if not Published then
			warn("[Commerce] gift saved; remote delivery notification failed", Problem)
		end
	end)
	return Saved
end

--[=[
	Subscribes to cross-server gift notifications on MessagingService with exponential backoff.

	@param Context MailboxContext -- Shared Commerce mailbox state.
]=]
function CommerceMailboxHelper.SubscribeGifts(Context: MailboxContext)
	local Stopped = false :: boolean
	local Subscription = nil :: RBXScriptConnection?
	local Worker = nil :: thread?
	game:BindToClose(function()
		Stopped = true
		if Worker then
			task.cancel(Worker)
			Worker = nil
		end
		if Subscription then
			Subscription:Disconnect()
			Subscription = nil
		end
	end)
	Worker = task.defer(function()
		if not MailboxStore or game.GameId == 0 then
			return
		end
		local RetryDelay = 1 :: number
		while not Stopped do
			const Ok: boolean, Result: any = pcall(MessagingService.SubscribeAsync, MessagingService, GIFT_TOPIC, function(Message: any)
				if not Stopped and type(Message.Data) == "number" then
					const Recipient = Players:GetPlayerByUserId(Message.Data)
					if Recipient then
						task.spawn(CommerceMailboxHelper.Deliver, Context, Recipient, false)
					end
				end
			end)
			if Ok then
				Subscription = Result :: RBXScriptConnection
				for _, ConnectedPlayer: Player in Players:GetPlayers() do
					task.spawn(CommerceMailboxHelper.Deliver, Context, ConnectedPlayer, false)
				end
				break
			end
			warn("[Commerce] cross-server gift subscription failed; retrying", Result)
			task.wait(RetryDelay)
			RetryDelay = math.min(RetryDelay * 2, 30)
		end
		Worker = nil
	end)
end

return CommerceMailboxHelper
