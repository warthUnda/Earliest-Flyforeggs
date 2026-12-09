--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players

-- Libraries --
const SchemaHelper = require(script.Parent:WaitForChild("BossProgressSchemaHelper"))

-- Configs --
type Profile = SchemaHelper.Profile
type PlayerData = SchemaHelper.PlayerData

export type PersistenceContext = {
	profiles: { [Player]: Profile },
	dataOf: (Player) -> PlayerData?,
}

-- Tables --
const BossProgressPersistenceHelper = {}

-- Functions --

-- ============================================================================
-- 1. DURABLE RECEIPT, APEX & GIFT PERSISTENCE VERIFICATION
-- ============================================================================

--[=[
	Forces a ProfileStore save and waits up to 60s for LastSavedData to confirm
	an Apex egg ID is durably persisted.

	@param Context PersistenceContext -- Shared BossProgress profile state.
	@param TargetPlayer Player -- Player owning the Apex egg.
	@param EggId string -- Pending or planted Apex egg ID.
	@return boolean -- True once confirmed in LastSavedData.
]=]
function BossProgressPersistenceHelper.AwaitApexSaved(
	Context: PersistenceContext,
	TargetPlayer: Player,
	EggId: string
): boolean
	const ActiveProfile = Context.profiles[TargetPlayer]
	const PendingApex = if ActiveProfile then ActiveProfile.Data.EggPets.pendingApex else nil
	const LiveMatches = (PendingApex ~= nil and PendingApex.id == EggId)
		or (ActiveProfile ~= nil and ActiveProfile.Data.EggPets.eggs[EggId] ~= nil)
		or (ActiveProfile ~= nil and ActiveProfile.Data.EggPets.pets[EggId] ~= nil)
	if not ActiveProfile or not ActiveProfile:IsActive() or not LiveMatches then
		return false
	end

	ActiveProfile:Save()
	const Deadline = os.clock() + 60
	repeat
		const SavedEggs = ActiveProfile.LastSavedData.EggPets
		const SavedPending = if SavedEggs then SavedEggs.pendingApex else nil
		const IsSaved = SavedEggs ~= nil
			and ((SavedPending ~= nil and SavedPending.id == EggId) or SavedEggs.eggs[EggId] ~= nil or SavedEggs.pets[EggId] ~= nil)
		if IsSaved then
			return true
		end
		if Context.profiles[TargetPlayer] ~= ActiveProfile or not ActiveProfile:IsActive() then
			return false
		end
		task.wait(0.1)
	until os.clock() >= Deadline
	return false
end

--[=[
	Applies a gift intent/credit mutation, increments GiftStateVersion, and waits
	until LastSavedData confirms that version is durably saved.

	@param Context PersistenceContext -- Shared BossProgress profile state.
	@param TargetPlayer Player -- Player mutating gift state.
	@param Change (PlayerData) -> () -- Synchronous gift mutation callback.
	@return boolean -- True once LastSavedData reaches the new GiftStateVersion.
]=]
function BossProgressPersistenceHelper.UpdateGiftState(
	Context: PersistenceContext,
	TargetPlayer: Player,
	Change: (PlayerData) -> ()
): boolean
	const Data = Context.dataOf(TargetPlayer)
	if not Data or Data.GiftStateVersion >= 9007199254740991 then
		return false
	end
	const ActiveProfile = Context.profiles[TargetPlayer]
	Change(Data)
	Data.GiftStateVersion += 1
	const TargetVersion = Data.GiftStateVersion
	ActiveProfile:Save()

	const Deadline = os.clock() + 60
	repeat
		if Context.profiles[TargetPlayer] ~= ActiveProfile or not ActiveProfile:IsActive() then
			return false
		end
		if (ActiveProfile.LastSavedData.GiftStateVersion or 0) >= TargetVersion then
			return true
		end
		task.wait(0.1)
	until os.clock() >= Deadline
	return false
end

--[=[
	Verifies whether a gift credit's recipient binding is already confirmed in LastSavedData.

	@param Context PersistenceContext -- Shared BossProgress profile state.
	@param TargetPlayer Player -- Sender player.
	@param CreditId string -- Gift credit ID.
	@param TargetId number -- Expected recipient UserId.
	@return boolean -- True when durably saved.
]=]
function BossProgressPersistenceHelper.GiftRecipientSaved(
	Context: PersistenceContext,
	TargetPlayer: Player,
	CreditId: string,
	TargetId: number
): boolean
	if not Context.dataOf(TargetPlayer) then
		return false
	end
	const SavedCredits = Context.profiles[TargetPlayer].LastSavedData.GiftCredits
	const SavedCredit = if SavedCredits then SavedCredits[CreditId] else nil
	return SavedCredit ~= nil and SavedCredit.targetId == TargetId
end

--[=[
	Idempotently applies a Robux product/pass/gift grant and waits until the PurchaseId
	is durably recorded in LastSavedData.PurchaseIds.

	@param Context PersistenceContext -- Shared BossProgress profile state.
	@param TargetPlayer Player -- Purchasing player.
	@param PurchaseId string -- Unique receipt or entitlement key.
	@param Grant (PlayerData) -> () -- Synchronous reward grant callback.
	@return Enum.ProductPurchaseDecision -- PurchaseGranted once durably saved.
]=]
function BossProgressPersistenceHelper.ProcessPurchase(
	Context: PersistenceContext,
	TargetPlayer: Player,
	PurchaseId: string,
	Grant: (PlayerData) -> ()
): Enum.ProductPurchaseDecision
	local Data = Context.dataOf(TargetPlayer)
	const LoadDeadline = os.clock() + 30
	while not Data and TargetPlayer.Parent == Players and os.clock() < LoadDeadline do
		task.wait(0.1)
		Data = Context.dataOf(TargetPlayer)
	end
	if not Data or PurchaseId == "" then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	const ActiveProfile = Context.profiles[TargetPlayer]
	if not Data.PurchaseIds[PurchaseId] then
		Grant(Data)
		Data.PurchaseIds[PurchaseId] = true
	end
	if ActiveProfile.LastSavedData.PurchaseIds and ActiveProfile.LastSavedData.PurchaseIds[PurchaseId] then
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end

	ActiveProfile:Save()
	const SaveDeadline = os.clock() + 60
	repeat
		if ActiveProfile.LastSavedData.PurchaseIds and ActiveProfile.LastSavedData.PurchaseIds[PurchaseId] then
			return Enum.ProductPurchaseDecision.PurchaseGranted
		end
		if not ActiveProfile:IsActive() or Context.profiles[TargetPlayer] ~= ActiveProfile then
			break
		end
		task.wait(0.1)
	until os.clock() >= SaveDeadline
	return Enum.ProductPurchaseDecision.NotProcessedYet
end

return BossProgressPersistenceHelper
