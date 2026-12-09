--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const ServerScriptService = game:GetService("ServerScriptService") :: ServerScriptService
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const PackagesFolder = ReplicatedStorage:WaitForChild("Packages") :: Folder
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const SharedUtilities = SharedFolder:WaitForChild("Utilities") :: Folder
const EggsPetsCore = SharedUtilities:WaitForChild("EggsPets") :: Folder
const NetworkController = SharedUtilities:WaitForChild("Network"):WaitForChild("Controller") :: Folder

const ServerRoot = ServerScriptService:WaitForChild("Server") :: Folder
const ObjectsFolder = ServerRoot:WaitForChild("Objects") :: Folder
const StationController = ObjectsFolder:WaitForChild("Station"):WaitForChild("Controller") :: Folder
const FlightController = ObjectsFolder:WaitForChild("Flight"):WaitForChild("Controller") :: Folder
const ProgressionController = ObjectsFolder:WaitForChild("Progression"):WaitForChild("Controller") :: Folder

-- Libraries --
const Charm = require(PackagesFolder:WaitForChild("Charm"))
const EggsPetsNetwork = require(NetworkController:WaitForChild("EggsPetsNetwork"))
const EggPetPools = require(EggsPetsCore.info.EggPetPools)
const BossProgress = require(ProgressionController:WaitForChild("BossProgress"))
const Berths = require(StationController:WaitForChild("Berths"))
const RideState = require(FlightController:WaitForChild("RideState"))
const DeliveryState = require(script.Parent:WaitForChild("DeliveryState"))
const AssetHelper = require(script.Parent:WaitForChild("SpawnerService"):WaitForChild("EggPetsAssetHelper"))
const ProjectionHelper = require(script.Parent:WaitForChild("Rewards"):WaitForChild("EggPetsProjectionHelper"))
const InventoryHelper = require(script.Parent:WaitForChild("EggPetsInventoryHelper"))
const DeliveryHelper = require(script.Parent:WaitForChild("Rewards"):WaitForChild("EggPetsDeliveryHelper"))
const CreationHelper = require(script.Parent:WaitForChild("SpawnerService"):WaitForChild("EggPetsCreationHelper"))
const RewardHelper = require(script.Parent:WaitForChild("Rewards"):WaitForChild("EggPetsRewardHelper"))
const WatcherHelper = require(script.Parent:WaitForChild("EggPetsWatcherHelper"))

-- Configs --
const HATCH_DISTANCE = 12 :: number
type Projection = AssetHelper.Projection

-- Variables --
local ClipsFolder = nil :: Folder?
local Started = false :: boolean
const Rng = Random.new()

-- Tables --
const Projections = {} :: { [Player]: Projection }
const Templates = {} :: { [string]: Model }
const SelectedPets = Charm.atom({} :: { [Player]: string? })
const LastInventoryAction = {} :: { [Player]: number }
const EggPets = {}

-- Local Functions --
const function SelectPet(TargetPlayer: Player, PetId: string?)
	const Previous = SelectedPets()
	if Previous[TargetPlayer] == PetId then
		return
	end
	const NextSelection = table.clone(Previous)
	NextSelection[TargetPlayer] = PetId
	SelectedPets(NextSelection)
end

const function GetSelectedPet(TargetPlayer: Player): string?
	return SelectedPets()[TargetPlayer]
end

const function IsBusy(TargetPlayer: Player): boolean
	return DeliveryState.get().phaseOf(TargetPlayer) ~= nil or RideState.get().phaseOf(TargetPlayer) ~= nil
end

const function HasClips(): boolean
	return ClipsFolder ~= nil
end

const function ClearPlayer(TargetPlayer: Player)
	SelectPet(TargetPlayer, nil)
	LastInventoryAction[TargetPlayer] = nil
	const ActiveProjection = Projections[TargetPlayer]
	if not ActiveProjection then
		return
	end
	for _, Deadline in ActiveProjection.deadlines do
		task.cancel(Deadline.thread)
	end
	for _, Connection: RBXScriptConnection in ActiveProjection.connections do
		Connection:Disconnect()
	end
	ActiveProjection.eggs:Destroy()
	ActiveProjection.pets:Destroy()
	ActiveProjection.inventory:Destroy()
	Projections[TargetPlayer] = nil
end

const function ForwardReconcile(TargetPlayer: Player, ChangedId: string?)
	EggPets.reconcile(TargetPlayer, ChangedId)
end

const function ForwardRestoreFusion(TargetPlayer: Player, PreparedModel: Model?): boolean
	return EggPets.restoreFusion(TargetPlayer, PreparedModel)
end

const function ForwardRestoreApex(TargetPlayer: Player): boolean
	return EggPets.restoreApex(TargetPlayer)
end

const DeliveryContext: DeliveryHelper.DeliveryContext = {
	projections = Projections,
	hasClips = HasClips,
	isBusy = IsBusy,
	reconcile = ForwardReconcile,
}

const CreationContext: CreationHelper.CreationContext = {
	projections = Projections,
	templates = Templates,
	rng = Rng,
	hasClips = HasClips,
	isBusy = IsBusy,
	selectPet = SelectPet,
	reconcile = ForwardReconcile,
	restoreFusion = ForwardRestoreFusion,
}

const InventoryContext: InventoryHelper.InventoryContext = {
	projections = Projections,
	templates = Templates,
	lastInventoryAction = LastInventoryAction,
	isBusy = IsBusy,
	getSelectedPet = GetSelectedPet,
	selectPet = SelectPet,
	reconcile = ForwardReconcile,
}

const ReconcileContext: ProjectionHelper.ReconcileContext = {
	projections = Projections,
	clear = ClearPlayer,
	hatch = function(TargetPlayer: Player, EggId: string): boolean?
		return EggPets.hatch(TargetPlayer, EggId)
	end,
	reconcile = ForwardReconcile,
	isBusy = IsBusy,
	getSelectedPet = GetSelectedPet,
	selectPet = SelectPet,
	restoreFusion = ForwardRestoreFusion,
	restoreApex = ForwardRestoreApex,
}

const LifecycleContext: WatcherHelper.LifecycleContext = {
	projections = Projections,
	isBusy = IsBusy,
	getSelectedPet = GetSelectedPet,
	selectPet = SelectPet,
	clearPlayer = ClearPlayer,
	reconcile = ForwardReconcile,
	restoreFusion = ForwardRestoreFusion,
	restoreApex = ForwardRestoreApex,
}

-- Functions --

-- ============================================================================
-- 1. PUBLIC EGG & PET CONTROLLER FACADE
-- ============================================================================

--[=[
	Validates an authored pet model and KeyframeSequence bone hierarchy.

	@param TargetModel Model -- Rigged pet model.
	@param Sequence KeyframeSequence -- Authored animation clip.
]=]
function EggPets.validateClip(TargetModel: Model, Sequence: KeyframeSequence)
	AssetHelper.ValidateClip(TargetModel, Sequence)
end

--[=[
	Reconciles a player's station egg models, active pets, and replicated inventory folder.

	@param TargetPlayer Player -- Player to reconcile.
	@param ChangedId string? -- Optional single egg/pet ID to refresh.
]=]
function EggPets.reconcile(TargetPlayer: Player, ChangedId: string?)
	ProjectionHelper.Reconcile(ReconcileContext, TargetPlayer, ChangedId)
end

--[=[
	Begins the hatching sequence for a mature planted egg when the owner is within range.

	@param TargetPlayer Player -- Owning player.
	@param EggId string -- Planted egg ID.
	@return boolean? -- True when hatching started, or nil if ineligible.
]=]
function EggPets.hatch(TargetPlayer: Player, EggId: string): boolean?
	const Data = BossProgress.dataOf(TargetPlayer)
	const ActiveProjection = Projections[TargetPlayer]
	const Berth = Berths.berthOf(TargetPlayer)
	const World = if Berth then Berths.worldOf(Berth) else nil
	const Character = TargetPlayer.Character
	const Humanoid = if Character then Character:FindFirstChildOfClass("Humanoid") else nil
	const Root = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
	const EggRecord = if Data then Data.EggPets.eggs[EggId] else nil
	if not EggRecord or not ActiveProjection or not World or ActiveProjection.patch.Parent ~= World.plate or not Humanoid or Humanoid.Health <= 0 or not Root or not Root:IsA("BasePart") or not Templates[EggRecord.pet] or not ClipsFolder or not ClipsFolder:FindFirstChild(EggRecord.pet) or EggRecord.hatchStartedAt ~= nil or Workspace:GetServerTimeNow() < EggRecord.readyAt then
		return nil
	end
	const EggWorldPos = ActiveProjection.patch.CFrame:PointToWorldSpace(Vector3.new(EggRecord.placement.x, EggRecord.placement.y, EggRecord.placement.z))
	if not ((Root.Position - EggWorldPos).Magnitude <= HATCH_DISTANCE) then
		return nil
	end
	EggRecord.hatchStartedAt = Workspace:GetServerTimeNow()
	BossProgress.save(TargetPlayer)
	EggPets.reconcile(TargetPlayer, EggId)
	return true
end

--[=[
	Places a captured world or starter nest egg onto the player's GrowPatch.

	@param TargetPlayer Player -- Owning player.
	@param Carried Model -- Carried egg visual model.
	@param SourceNest Model -- Reserved nest model.
	@param Placement CFrame -- Patch-local placement CFrame.
	@param FullScale number -- Mature egg scale.
	@return string? -- Planted egg ID on success.
]=]
function EggPets.place(TargetPlayer: Player, Carried: Model, SourceNest: Model, Placement: CFrame, FullScale: number): string?
	return CreationHelper.PlaceWorldEgg(CreationContext, TargetPlayer, Carried, SourceNest, Placement, FullScale)
end

--[=[
	Places a carried pending fusion egg onto the player's GrowPatch.

	@param TargetPlayer Player -- Owning player.
	@param Carried Model -- Carried fusion egg model.
	@param EggId string -- Pending fusion egg ID.
	@param Placement CFrame -- Patch-local placement CFrame.
	@return string? -- Planted egg ID on success.
]=]
function EggPets.placeFusion(TargetPlayer: Player, Carried: Model, EggId: string, Placement: CFrame): string?
	return CreationHelper.PlaceSavedEgg(CreationContext, TargetPlayer, Carried, EggId, Placement, false)
end

--[=[
	Places a carried pending Apex egg onto the player's GrowPatch.

	@param TargetPlayer Player -- Owning player.
	@param Carried Model -- Carried Apex egg model.
	@param EggId string -- Pending Apex egg ID.
	@param Placement CFrame -- Patch-local placement CFrame.
	@return string? -- Planted egg ID on success.
]=]
function EggPets.placeApex(TargetPlayer: Player, Carried: Model, EggId: string, Placement: CFrame): string?
	return CreationHelper.PlaceSavedEgg(CreationContext, TargetPlayer, Carried, EggId, Placement, true)
end

--[=[
	Secures an intercepted Apex bird egg into the player's pendingApex profile slot.

	@param TargetPlayer Player -- Gliding player.
	@param Zone number -- Apex route zone.
	@param Rarity EggPetPools.EggRarity -- Apex egg rarity.
	@param Mutation EggPetPools.Mutation -- Rolled mutation.
	@param WeightRoll number? -- Optional pre-rolled weight scalar.
	@return string? -- Pending Apex egg ID on success.
]=]
function EggPets.secureApex(TargetPlayer: Player, Zone: number, Rarity: EggPetPools.EggRarity, Mutation: EggPetPools.Mutation, WeightRoll: number?): string?
	return RewardHelper.SecureApex(CreationContext, TargetPlayer, Zone, Rarity, Mutation, WeightRoll)
end

--[=[
	Builds a visual Model for a saved pending Apex egg record.

	@param TargetPlayer Player -- Owning player.
	@param PendingRecord { id: string, egg: EggPetPools.Egg } -- Pending Apex record.
	@return Model -- Configured Apex egg model.
]=]
function EggPets.apexModel(TargetPlayer: Player, PendingRecord: { id: string, egg: EggPetPools.Egg }): Model
	return DeliveryHelper.BuildApexModel(TargetPlayer, PendingRecord)
end

--[=[
	Restores a pending Apex egg onto the player's hands when idle at station.

	@param TargetPlayer Player -- Owning player.
	@return boolean -- True when restored.
]=]
function EggPets.restoreApex(TargetPlayer: Player): boolean
	return DeliveryHelper.RestorePending(DeliveryContext, TargetPlayer, true, nil)
end

--[=[
	Restores a pending fusion egg onto the player's hands when idle.

	@param TargetPlayer Player -- Owning player.
	@param PreparedModel Model? -- Optional pre-built fusion egg model.
	@return boolean -- True when restored.
]=]
function EggPets.restoreFusion(TargetPlayer: Player, PreparedModel: Model?): boolean
	return DeliveryHelper.RestorePending(DeliveryContext, TargetPlayer, false, PreparedModel)
end

--[=[
	Prepares a Legendary or Premium reward egg on a free spot of the player's GrowPatch.

	@param TargetPlayer Player -- Owning player.
	@param Zone number -- Egg zone index.
	@param PremiumPet string? -- Optional guaranteed premium pet name.
	@return EggPetPools.Egg? -- Prepared egg record.
	@return string? -- Failure reason if unavailable.
]=]
function EggPets.prepareReward(TargetPlayer: Player, Zone: number, PremiumPet: string?): (EggPetPools.Egg?, string?)
	return RewardHelper.PrepareReward(CreationContext, TargetPlayer, Zone, PremiumPet)
end

--[=[
	Prepares a fusion egg record and carryable visual model.

	@param TargetPlayer Player -- Owning player.
	@param Zone number -- Output egg zone.
	@param PetName string -- Output species name.
	@param Rarity EggPetPools.PetRarity -- Output pet rarity.
	@param OneIn number -- Rounded odds denominator.
	@return EggPetPools.Egg? -- Prepared fusion egg record.
	@return Model? -- Prepared fusion egg model.
]=]
function EggPets.prepareFusion(TargetPlayer: Player, Zone: number, PetName: string, Rarity: EggPetPools.PetRarity, OneIn: number): (EggPetPools.Egg?, Model?)
	return RewardHelper.PrepareFusion(CreationContext, TargetPlayer, Zone, PetName, Rarity, OneIn)
end

--[=[
	Fuses three matching inactive pets into a carried fusion egg.

	@param TargetPlayer Player -- Owning player.
	@param Ids any -- Array of three pet IDs.
	@return boolean -- True on success.
	@return string -- Status message.
	@return string? -- Pending fusion egg ID.
]=]
function EggPets.fuse(TargetPlayer: Player, Ids: any): (boolean, string, string?)
	return RewardHelper.Fuse(CreationContext, TargetPlayer, Ids)
end

--[=[
	Claims one Earned or Paid Premium Egg onto the player's GrowPatch.

	@param TargetPlayer Player -- Owning player.
	@return boolean -- True when planted.
	@return string -- Status message.
]=]
function EggPets.claimPremium(TargetPlayer: Player): (boolean, string)
	return RewardHelper.ClaimPremium(CreationContext, TargetPlayer)
end

--[=[
	Retimes all planted eggs when a player's Growth entitlement changes.

	@param TargetPlayer Player -- Owning player.
]=]
function EggPets.refreshGrowth(TargetPlayer: Player)
	DeliveryHelper.RefreshGrowth(DeliveryContext, TargetPlayer)
end

--[=[
	Redeems an InstantGrowthCredit or opens the Developer Product prompt for a planted egg.

	@param TargetPlayer Player -- Owning player.
	@param EggId string -- Planted egg ID.
	@param RedeemOnly boolean -- True to skip Robux prompting when out of credits.
	@return boolean -- True when redeemed or prompted.
	@return string -- Status message.
]=]
function EggPets.requestInstantGrowth(TargetPlayer: Player, EggId: string, RedeemOnly: boolean): (boolean, string)
	return DeliveryHelper.RequestInstantGrowth(DeliveryContext, TargetPlayer, EggId, RedeemOnly)
end

--[=[
	Processes the GrowAll Developer Product receipt fallback.

	@param ReceiptInfo any -- MarketplaceService receipt payload.
	@return Enum.ProductPurchaseDecision -- Receipt settlement decision.
]=]
function EggPets.processReceipt(ReceiptInfo: any): Enum.ProductPurchaseDecision
	return DeliveryHelper.ProcessReceipt(DeliveryContext, ReceiptInfo)
end

--[=[
	Processes a client PetInventoryAction event.

	@param TargetPlayer Player -- Player issuing the action.
	@param Action any -- Action name.
	@param Value any -- Action payload.
	@return boolean -- True when handled cleanly.
]=]
function EggPets.inventoryAction(TargetPlayer: Player, Action: any, Value: any): boolean
	return InventoryHelper.HandleAction(InventoryContext, TargetPlayer, Action, Value)
end

--[=[
	Sells an inactive pet from the player's inventory for cash.

	@param TargetPlayer Player -- Owning player.
	@param PetId any -- Pet ID string.
	@return boolean -- True when sold.
	@return string -- Status message.
]=]
function EggPets.sellPet(TargetPlayer: Player, PetId: any): (boolean, string)
	return InventoryHelper.SellPet(InventoryContext, TargetPlayer, PetId)
end

--[=[
	Validates pet assets, binds inventory remote events, and starts player/berth
	reconciliation watchers.
]=]
function EggPets.start()
	if Started then
		return
	end
	ClipsFolder = AssetHelper.PrepareAssets(Templates)
	Started = true
	EggsPetsNetwork.packets.PetInventoryAction.listen(function(Payload: EggsPetsNetwork.PetInventoryActionPayload, TargetPlayer: Player?)
		if not TargetPlayer then
			return
		end
		const Action = Payload.action
		const Value: any = if Action == "ReadIndex"
			then Payload.mask
			elseif Action == "EquipTrail" then Payload.trail
			elseif Action == "Place" then Payload.point
			else Payload.id
		EggPets.inventoryAction(TargetPlayer, Action, Value)
	end)
	WatcherHelper.StartWatchers(LifecycleContext)
end

return EggPets
