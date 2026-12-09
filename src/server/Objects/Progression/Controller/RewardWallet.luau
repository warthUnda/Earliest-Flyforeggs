--!strict
--!native
--!optimize 2

-- Services --
const HttpService = game:GetService("HttpService") :: HttpService

-- Configs --
type Wallet = {
	coins: number,
	luck: number,
	runId: number,
	queued: boolean,
	connections: { RBXScriptConnection },
}

-- Tables --
const Wallets = {} :: { [Player]: Wallet }
const RewardWallet = {}

-- Functions --

-- ============================================================================
-- 1. WALLET PROJECTION & REWARD HANDOFF
-- ============================================================================

--[=[
	Mounts deferred Coins/Luck attribute observers for a player so live balances and
	cinematic reward counters replicate atomically in a single UiWallet JSON attribute.

	@param TargetPlayer Player -- Player whose wallet should be projected.
]=]
function RewardWallet.watch(TargetPlayer: Player)
	const ActiveWallet: Wallet = {
		coins = 0,
		luck = 0,
		runId = 0,
		queued = false,
		connections = {},
	}
	Wallets[TargetPlayer] = ActiveWallet

	const function QueueSync()
		if ActiveWallet.queued then
			return
		end
		ActiveWallet.queued = true
		task.defer(function()
			ActiveWallet.queued = false
			if Wallets[TargetPlayer] ~= ActiveWallet then
				return
			end
			const Coins = TargetPlayer:GetAttribute("Coins")
			const Luck = TargetPlayer:GetAttribute("Luck")
			if type(Coins) == "number" and type(Luck) == "number" then
				TargetPlayer:SetAttribute(
					"UiWallet",
					HttpService:JSONEncode({
						coins = Coins,
						luck = Luck,
						rewardCoins = ActiveWallet.coins,
						rewardLuck = ActiveWallet.luck,
						lastRunId = ActiveWallet.runId,
					})
				)
			end
		end)
	end

	for _, AttrName: string in { "Coins", "Luck" } do
		table.insert(ActiveWallet.connections, TargetPlayer:GetAttributeChangedSignal(AttrName):Connect(QueueSync))
	end
	QueueSync()
end

--[=[
	Records cumulative cinematic reward coins, luck, and optional run ID prior to
	updating the player's Coins/Luck attributes.

	@param TargetPlayer Player -- Player receiving the award.
	@param Coins number -- Awarded coin delta.
	@param Luck number -- Awarded internal luck delta.
	@param RunId number? -- Optional flight run ID associated with the award.
]=]
function RewardWallet.award(TargetPlayer: Player, Coins: number, Luck: number, RunId: number?)
	const ActiveWallet = assert(Wallets[TargetPlayer], "Wallet must be mounted before awarding a reward")
	ActiveWallet.coins += Coins
	ActiveWallet.luck += Luck
	if RunId then
		ActiveWallet.runId = RunId
	end
end

--[=[
	Disconnects wallet observers and clears the replicated UiWallet attribute.

	@param TargetPlayer Player -- Player leaving or ending their profile session.
]=]
function RewardWallet.stop(TargetPlayer: Player)
	const ActiveWallet = Wallets[TargetPlayer]
	if ActiveWallet then
		Wallets[TargetPlayer] = nil
		for _, Connection: RBXScriptConnection in ActiveWallet.connections do
			Connection:Disconnect()
		end
	end
	TargetPlayer:SetAttribute("UiWallet", nil)
end

return RewardWallet
