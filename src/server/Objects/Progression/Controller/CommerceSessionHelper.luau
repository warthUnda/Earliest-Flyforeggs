--!strict
--!native
--!optimize 2

-- Services --
const MarketplaceService = game:GetService("MarketplaceService") :: MarketplaceService
const Players = game:GetService("Players") :: Players
const PolicyService = game:GetService("PolicyService") :: PolicyService
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const SystemsConfigs = require(SharedFolder:WaitForChild("SystemsConfigs"))
const EconomyCore = SharedFolder:WaitForChild("Utilities"):WaitForChild("Economy"):WaitForChild("Core") :: Folder

-- Libraries --
const Rules = require(EconomyCore:WaitForChild("CommerceRules"))
const Progress = require(script.Parent:WaitForChild("BossProgress"))
const MailboxHelper = require(script.Parent:WaitForChild("CommerceMailboxHelper"))

-- Configs --
const Catalog = SystemsConfigs.Monetization
type Offer = MailboxHelper.Offer
type RetryEntry = MailboxHelper.RetryEntry
type RetryOwner = MailboxHelper.RetryOwner

export type SessionContext = {
	watchers: { [Player]: RBXScriptConnection },
	policyTasks: { [Player]: thread },
	retryOwners: { [Player]: RetryOwner },
	mailboxContext: MailboxHelper.MailboxContext,
	project: (Player) -> (),
	commit: (Player, string, (Progress.PlayerData) -> ()) -> Enum.ProductPurchaseDecision,
	cancelReadRetries: (Player) -> (),
}

-- Tables --
const CommerceSessionHelper = {}

-- Functions --

-- ============================================================================
-- 1. GAMEPASS OWNERSHIP RECONCILIATION & POLICY COMPLIANCE WATCHERS
-- ============================================================================

--[=[
	Checks MarketplaceService GamePass ownership for all catalog pass offers (or a single
	freshly purchased pass ID) and commits new entitlements durably.

	@param Context SessionContext -- Shared Commerce session state.
	@param TargetPlayer Player -- Player to check.
	@param OnlyPassId number? -- Optional single pass ID filter.
	@param Retrying boolean? -- True when called from an active retry loop.
	@return boolean -- True when one or more ownership queries failed.
]=]
function CommerceSessionHelper.RefreshPasses(
	Context: SessionContext,
	TargetPlayer: Player,
	OnlyPassId: number?,
	Retrying: boolean?
): boolean
	const Data = Progress.dataOf(TargetPlayer)
	if not Data or TargetPlayer.Parent ~= Players then
		MailboxHelper.CancelRetry(Context.retryOwners, TargetPlayer, "pass", nil)
		return false
	end

	local Failed = false :: boolean
	for _, CurrentOffer: Offer in Catalog.offers do
		const PassId = CurrentOffer.passId or 0
		if CurrentOffer.kind ~= "Pass" or PassId <= 0 or (OnlyPassId and OnlyPassId ~= PassId) then
			continue
		end
		const Ok: boolean, Owns: any = pcall(MarketplaceService.UserOwnsGamePassAsync, MarketplaceService, TargetPlayer.UserId, PassId)
		if TargetPlayer.Parent ~= Players or Progress.dataOf(TargetPlayer) ~= Data then
			MailboxHelper.CancelRetry(Context.retryOwners, TargetPlayer, "pass", Data)
			return false
		end
		Failed = Failed or not Ok
		if Ok and Owns == true and Progress.settlePetIncome(TargetPlayer) ~= nil then
			Context.commit(TargetPlayer, "pass:" .. tostring(PassId), function(CurrentData: Progress.PlayerData)
				Rules.grant(CurrentData, CurrentOffer)
			end)
		end
	end

	if TargetPlayer.Parent ~= Players or Progress.dataOf(TargetPlayer) ~= Data then
		MailboxHelper.CancelRetry(Context.retryOwners, TargetPlayer, "pass", Data)
		return false
	end
	Context.project(TargetPlayer)

	if not Failed and not OnlyPassId then
		MailboxHelper.CancelRetry(Context.retryOwners, TargetPlayer, "pass", Data)
	elseif Failed and not Retrying then
		const ExistingOwner = Context.retryOwners[TargetPlayer]
		if not (ExistingOwner and ExistingOwner.pass and ExistingOwner.pass.data == Data) then
			MailboxHelper.CancelRetry(Context.retryOwners, TargetPlayer, "pass", nil)
			const NextOwner: RetryOwner = Context.retryOwners[TargetPlayer] or {}
			Context.retryOwners[TargetPlayer] = NextOwner
			const State: RetryEntry = { data = Data, waiting = true, thread = nil }
			NextOwner.pass = State
			State.thread = task.defer(function()
				for Attempt = 1, MailboxHelper.MAX_LOADING_RETRIES do
					if Context.retryOwners[TargetPlayer] ~= NextOwner or NextOwner.pass ~= State then
						return
					end
					State.waiting = true
					task.wait(2 ^ (Attempt - 1))
					State.waiting = false
					if TargetPlayer.Parent ~= Players or Progress.dataOf(TargetPlayer) ~= Data or Context.retryOwners[TargetPlayer] ~= NextOwner or NextOwner.pass ~= State then
						MailboxHelper.CancelRetry(Context.retryOwners, TargetPlayer, "pass", Data)
						return
					end
					if not CommerceSessionHelper.RefreshPasses(Context, TargetPlayer, nil, true) then
						return
					end
				end
				if Context.retryOwners[TargetPlayer] == NextOwner and NextOwner.pass == State then
					MailboxHelper.CancelRetry(Context.retryOwners, TargetPlayer, "pass", Data)
					warn("[Commerce] pass ownership remains unavailable after retries", TargetPlayer.UserId)
				end
			end)
		end
	end
	return Failed
end

--[=[
	Mounts PolicyService compliance polling, PlayerDataReady observers, pass checks,
	inbox delivery, and pending gift credit dispatch for a joining player.

	@param Context SessionContext -- Shared Commerce session state.
	@param TargetPlayer Player -- Joining player.
]=]
function CommerceSessionHelper.WatchPlayer(Context: SessionContext, TargetPlayer: Player)
	local PolicyReady = false :: boolean
	local Initializing = false :: boolean

	const function Ready()
		if not Progress.dataOf(TargetPlayer) then
			return
		end
		CommerceSessionHelper.RefreshPasses(Context, TargetPlayer, nil, false)
		MailboxHelper.Deliver(Context.mailboxContext, TargetPlayer, false)
		const Data = Progress.dataOf(TargetPlayer)
		if Data then
			for CreditId: string, Credit in Data.GiftCredits do
				if Credit.targetId > 0 and not Credit.dispatched then
					MailboxHelper.Dispatch(Context.mailboxContext, TargetPlayer, CreditId)
				end
			end
		end
	end

	const function Initialize()
		if TargetPlayer.Parent ~= Players or not Progress.dataOf(TargetPlayer) then
			return
		end
		Context.project(TargetPlayer)
		if Initializing or not PolicyReady then
			return
		end
		Initializing = true
		task.spawn(Ready)
	end

	TargetPlayer:SetAttribute("PaidRandomAllowed", false)
	TargetPlayer:SetAttribute("CanGiftPaidItems", false)
	Context.watchers[TargetPlayer] = TargetPlayer:GetAttributeChangedSignal("PlayerDataReady"):Connect(function()
		if not Progress.dataOf(TargetPlayer) then
			Context.cancelReadRetries(TargetPlayer)
		end
		Initialize()
	end)
	Initialize()

	Context.policyTasks[TargetPlayer] = task.defer(function()
		local RetryDelay = 1 :: number
		while TargetPlayer.Parent == Players do
			const Ok: boolean, PolicyOrErr: any = pcall(PolicyService.GetPolicyInfoForPlayerAsync, PolicyService, TargetPlayer)
			if TargetPlayer.Parent ~= Players then
				break
			end
			if Ok and type(PolicyOrErr) == "table" then
				TargetPlayer:SetAttribute("PaidRandomAllowed", PolicyOrErr.ArePaidRandomItemsRestricted == false)
				TargetPlayer:SetAttribute("CanGiftPaidItems", PolicyOrErr.IsPaidItemTradingAllowed == true)
				PolicyReady = true
				Initialize()
				break
			end
			warn("[Commerce] account policy unavailable; paid random offers remain disabled", TargetPlayer.UserId)
			task.wait(RetryDelay)
			RetryDelay = math.min(RetryDelay * 2, 30)
		end
		Context.policyTasks[TargetPlayer] = nil
	end)
end

return CommerceSessionHelper
