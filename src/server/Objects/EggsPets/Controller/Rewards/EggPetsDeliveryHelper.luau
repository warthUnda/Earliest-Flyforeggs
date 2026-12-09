--!strict
--!native
--!optimize 2

-- Services --
const MarketplaceService = game:GetService("MarketplaceService") :: MarketplaceService
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const ServerScriptService = game:GetService("ServerScriptService") :: ServerScriptService
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const SystemsConfigs = require(SharedFolder:WaitForChild("SystemsConfigs"))
const SharedUtilities = SharedFolder:WaitForChild("Utilities") :: Folder
const EconomyCore = SharedUtilities:WaitForChild("Economy"):WaitForChild("Core") :: Folder
const EggsPetsCore = SharedUtilities:WaitForChild("EggsPets") :: Folder

const ServerRoot = ServerScriptService:WaitForChild("Server") :: Folder
const ObjectsFolder = ServerRoot:WaitForChild("Objects") :: Folder
const ProgressionController = ObjectsFolder:WaitForChild("Progression"):WaitForChild("Controller") :: Folder

-- Libraries --
const EggPetPools = require(EggsPetsCore.info.EggPetPools)
const EggPetIncomeHelper = require(EggsPetsCore.Rewards.EggPetIncomeHelper)
const CommerceRules = require(EconomyCore:WaitForChild("CommerceRules"))
const BossProgress = require(ProgressionController:WaitForChild("BossProgress"))
const AssetHelper = require(script.Parent.Parent:WaitForChild("SpawnerService"):WaitForChild("EggPetsAssetHelper"))
const DeliveryState = require(script.Parent.Parent:WaitForChild("DeliveryState"))

-- Configs --
const MonetizationCatalog = SystemsConfigs.Monetization

type Projection = AssetHelper.Projection

export type DeliveryContext = {
	projections: { [Player]: Projection },
	hasClips: () -> boolean,
	isBusy: (Player) -> boolean,
	reconcile: (Player, string?) -> (),
}

-- Tables --
const EggPetsDeliveryHelper = {}

-- Functions --

-- ============================================================================
-- 1. PENDING APEX & FUSION EGG RESTORATION
-- ============================================================================

--[=[
	Constructs a carryable Apex egg visual model annotated with pending Apex attributes.

	@param TargetPlayer Player -- Owning player.
	@param PendingRecord { id: string, egg: EggPetPools.Egg } -- Saved pending Apex record.
	@return Model -- Configured Apex egg model.
]=]
function EggPetsDeliveryHelper.BuildApexModel(
	TargetPlayer: Player,
	PendingRecord: { id: string, egg: EggPetPools.Egg }
): Model
	const EggModel = AssetHelper.BuildEggModel(PendingRecord.egg)
	EggModel:SetAttribute("EggId", PendingRecord.id)
	EggModel:SetAttribute("OwnerUserId", TargetPlayer.UserId)
	EggModel:SetAttribute("EggRarity", PendingRecord.egg.rarity)
	EggModel:SetAttribute("EggNumber", PendingRecord.egg.zone)
	EggModel:SetAttribute("Apex", true)
	EggModel:SetAttribute("Mutation", PendingRecord.egg.mutation)
	return EggModel
end

--[=[
	Restores a saved pending fusion or Apex egg onto the player's hands when idle at station.

	@param Context DeliveryContext -- EggPets controller state bindings.
	@param TargetPlayer Player -- Player whose pending egg should be restored.
	@param IsApex boolean -- True for pendingApex, false for pendingFusion.
	@param PreparedModel Model? -- Optional pre-built egg model.
	@return boolean -- True when restored onto the character.
]=]
function EggPetsDeliveryHelper.RestorePending(
	Context: DeliveryContext,
	TargetPlayer: Player,
	IsApex: boolean,
	PreparedModel: Model?
): boolean
	const Data = BossProgress.dataOf(TargetPlayer)
	const PendingRecord = if Data
		then (if IsApex then Data.EggPets.pendingApex else Data.EggPets.pendingFusion)
		else nil
	const Character = TargetPlayer.Character
	const Root = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
	const Humanoid = if Character then Character:FindFirstChildOfClass("Humanoid") else nil
	if
		not PendingRecord
		or not Context.projections[TargetPlayer]
		or not Context.hasClips()
		or not Root
		or not Root:IsA("BasePart")
		or not Root:IsDescendantOf(Workspace)
		or not Humanoid
		or Humanoid.Health <= 0
		or (IsApex and TargetPlayer:GetAttribute("UiAtStation") ~= true)
		or Context.isBusy(TargetPlayer)
	then
		if PreparedModel then
			PreparedModel:Destroy()
		end
		return false
	end

	const RequiredParts: { string } = if Humanoid.RigType == Enum.HumanoidRigType.R15
		then { "Head", "LeftUpperArm", "LeftLowerArm", "LeftHand", "RightUpperArm", "RightLowerArm", "RightHand" }
		else { "Head" }
	for _, PartName: string in RequiredParts do
		const FoundPart = if Character then Character:FindFirstChild(PartName) else nil
		if not FoundPart or not FoundPart:IsA("BasePart") then
			if PreparedModel then
				PreparedModel:Destroy()
			end
			return false
		end
	end

	const EggModel = PreparedModel
		or (
			if IsApex
				then EggPetsDeliveryHelper.BuildApexModel(TargetPlayer, PendingRecord)
				else AssetHelper.BuildEggModel(PendingRecord.egg)
		)
	if not IsApex then
		EggModel:SetAttribute("EggId", PendingRecord.id)
		EggModel:SetAttribute("OwnerUserId", TargetPlayer.UserId)
		EggModel:SetAttribute("EggRarity", PendingRecord.egg.fusionRarity)
		EggModel:SetAttribute("Fusion", true)
		EggModel:SetAttribute("Mutation", PendingRecord.egg.mutation)
	end

	const CaptureApi = DeliveryState.get()
	const Carried = if IsApex
		then CaptureApi.carryApex(TargetPlayer, PendingRecord.id, EggModel)
		else CaptureApi.carryFusion(TargetPlayer, PendingRecord.id, EggModel)
	if not Carried then
		EggModel:Destroy()
		return false
	end
	return true
end

-- ============================================================================
-- 2. GROWTH RETIMING, INSTANT GROWTH & RECEIPTS
-- ============================================================================

--[=[
	Retimes all planted unhatched eggs when a player's Growth pass entitlement changes.

	@param Context DeliveryContext -- EggPets controller state bindings.
	@param TargetPlayer Player -- Player whose planted eggs should be retimed.
]=]
function EggPetsDeliveryHelper.RefreshGrowth(Context: DeliveryContext, TargetPlayer: Player)
	const Data = BossProgress.dataOf(TargetPlayer)
	if not Data then
		return
	end
	const Rate = if BossProgress.passBonus(TargetPlayer, Data.Entitlements.Growth) then 2.5 else 1
	const Now = Workspace:GetServerTimeNow()
	local Changed = false :: boolean
	for _, EggRecord in Data.EggPets.eggs do
		if EggPetIncomeHelper.retimeGrowth(EggRecord, Rate, Now) then
			Changed = true
		end
	end
	if Changed then
		BossProgress.save(TargetPlayer)
		Context.reconcile(TargetPlayer, nil)
	end
end

--[=[
	Redeems an InstantGrowthCredit or opens the Developer Product prompt for a planted egg.

	@param Context DeliveryContext -- EggPets controller state bindings.
	@param TargetPlayer Player -- Player requesting instant growth.
	@param EggId string -- Target planted egg ID.
	@param RedeemOnly boolean -- True to forbid prompting a Robux purchase when out of credits.
	@return boolean -- True when redeemed or prompt opened.
	@return string -- Status message for UI feedback.
]=]
function EggPetsDeliveryHelper.RequestInstantGrowth(
	Context: DeliveryContext,
	TargetPlayer: Player,
	EggId: string,
	RedeemOnly: boolean
): (boolean, string)
	const Data = BossProgress.dataOf(TargetPlayer)
	const ActiveProjection = Context.projections[TargetPlayer]
	const EggRecord = if Data then Data.EggPets.eggs[EggId] else nil
	const EggModel = if ActiveProjection then ActiveProjection.eggs:FindFirstChild(EggId) else nil
	const Character = TargetPlayer.Character
	const Root = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
	const Humanoid = if Character then Character:FindFirstChildOfClass("Humanoid") else nil
	const Now = Workspace:GetServerTimeNow()

	if not Data or not EggModel or not CommerceRules.canInstantGrow(EggRecord, Now) then
		return false,
			`Choose one of your eggs with more than {MonetizationCatalog.instantGrowth.minimumRemaining} seconds remaining.`
	end
	if not Root or not Root:IsA("BasePart") or not Humanoid or Humanoid.Health <= 0 or Context.isBusy(TargetPlayer) then
		return false, "Return to your station to grow an egg."
	end

	const Foot = EggModel:GetAttribute("FootPosition")
	if typeof(Foot) ~= "Vector3" then
		return false, "Your egg is still loading."
	end
	const Offset = Foot - Root.Position
	const Flat = Vector3.new(Offset.X, 0, Offset.Z)
	const Look = Vector3.new(Root.CFrame.LookVector.X, 0, Root.CFrame.LookVector.Z)
	if
		not (Offset.Magnitude <= MonetizationCatalog.instantGrowth.range)
		or (Flat.Magnitude > 0.1 and Look:Dot(Flat.Unit) < 0.35)
	then
		return false, "Stand in front of your egg to grow it."
	end

	if Data.InstantGrowthCredits > 0 then
		assert(CommerceRules.useInstantGrowth(Data, EggId, Now))
		BossProgress.save(TargetPlayer)
		TargetPlayer:SetAttribute("InstantGrowthCredits", Data.InstantGrowthCredits)
		Context.reconcile(TargetPlayer, EggId)
		return true, "Your egg is ready to hatch!"
	end
	if RedeemOnly then
		return false, "No instant growth credit is available."
	end

	const ProductId = MonetizationCatalog.instantGrowth.productId
	if ProductId <= 0 then
		return false, "This offer is coming soon."
	end
	const Ok = pcall(MarketplaceService.PromptProductPurchase, MarketplaceService, TargetPlayer, ProductId)
	return Ok, if Ok then "Purchase prompt opened." else "The purchase prompt could not open."
end

--[=[
	Processes the GrowAll Developer Product receipt fallback when invoked by Commerce.

	@param Context DeliveryContext -- EggPets controller state bindings.
	@param ReceiptInfo any -- MarketplaceService receipt payload.
	@return Enum.ProductPurchaseDecision -- Durable receipt settlement outcome.
]=]
function EggPetsDeliveryHelper.ProcessReceipt(
	Context: DeliveryContext,
	ReceiptInfo: any
): Enum.ProductPurchaseDecision
	if EggPetPools.growAllProductId <= 0 or ReceiptInfo.ProductId ~= EggPetPools.growAllProductId then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	const TargetPlayer = Players:GetPlayerByUserId(ReceiptInfo.PlayerId)
	if not TargetPlayer or type(ReceiptInfo.PurchaseId) ~= "string" or ReceiptInfo.PurchaseId == "" then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	const Ok: boolean, DecisionOrErr: any = pcall(
		BossProgress.processPurchase,
		TargetPlayer,
		ReceiptInfo.PurchaseId,
		function(Data: BossProgress.PlayerData)
			CommerceRules.grantGrowAll(Data)
			CommerceRules.useGrowAll(Data, Workspace:GetServerTimeNow())
		end
	)
	if not Ok then
		warn(`[EggPets] unable to fulfill purchase {ReceiptInfo.PurchaseId}: {tostring(DecisionOrErr)}`)
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	const Data = BossProgress.dataOf(TargetPlayer)
	if Data then
		TargetPlayer:SetAttribute("GrowAllCredits", Data.GrowAllCredits)
		Context.reconcile(TargetPlayer, nil)
	end
	return DecisionOrErr :: Enum.ProductPurchaseDecision
end

return EggPetsDeliveryHelper
