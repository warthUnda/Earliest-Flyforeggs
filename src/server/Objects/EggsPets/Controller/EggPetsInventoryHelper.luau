--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const ServerScriptService = game:GetService("ServerScriptService") :: ServerScriptService
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const SharedUtilities = SharedFolder:WaitForChild("Utilities") :: Folder
const EconomyCore = SharedUtilities:WaitForChild("Economy"):WaitForChild("Core") :: Folder
const EggsPetsCore = SharedUtilities:WaitForChild("EggsPets") :: Folder
const NetworkController = SharedUtilities:WaitForChild("Network"):WaitForChild("Controller") :: Folder

const ServerRoot = ServerScriptService:WaitForChild("Server") :: Folder
const ObjectsFolder = ServerRoot:WaitForChild("Objects") :: Folder
const StationController = ObjectsFolder:WaitForChild("Station"):WaitForChild("Controller") :: Folder
const ProgressionController = ObjectsFolder:WaitForChild("Progression"):WaitForChild("Controller") :: Folder

-- Libraries --
const EggPetIncomeHelper = require(EggsPetsCore.Rewards.EggPetIncomeHelper)
const EggPetValidationHelper = require(EggsPetsCore.InputEntry.EggPetValidationHelper)
const EggsPetsNetwork = require(NetworkController:WaitForChild("EggsPetsNetwork"))
const CommerceRules = require(EconomyCore:WaitForChild("CommerceRules"))
const BossProgress = require(ProgressionController:WaitForChild("BossProgress"))
const Berths = require(StationController:WaitForChild("Berths"))
const AssetHelper = require(script.Parent:WaitForChild("SpawnerService"):WaitForChild("EggPetsAssetHelper"))
const PlacementHelper = require(script.Parent:WaitForChild("EggPetsPlacementHelper"))

-- Configs --
type Projection = AssetHelper.Projection

export type InventoryContext = {
	projections: { [Player]: Projection },
	templates: { [string]: Model },
	lastInventoryAction: { [Player]: number },
	isBusy: (Player) -> boolean,
	getSelectedPet: (Player) -> string?,
	selectPet: (Player, string?) -> (),
	reconcile: (Player, string?) -> (),
}

-- Tables --
const EggPetsInventoryHelper = {}

-- Local Functions --
const function EquipBestOrGrowAll(
	Context: InventoryContext,
	TargetPlayer: Player,
	Action: string,
	Data: BossProgress.PlayerData,
	ActiveProjection: Projection,
	Root: BasePart,
	SendWarning: (string) -> boolean
): boolean
	const StationWarning = if Action == "GrowAll"
		then "Stand on your own station to use Grow All."
		else "Stand on your own station to equip your best pets."
	const Berth = Berths.berthOf(TargetPlayer)
	const World = if Berth then Berths.worldOf(Berth) else nil
	if not World or ActiveProjection.patch.Parent ~= World.plate or not Berths.contains(World.plate, Root.Position) then
		return SendWarning(StationWarning)
	end
	if Action == "GrowAll" then
		if not CommerceRules.useGrowAll(Data, Workspace:GetServerTimeNow()) then
			return SendWarning("A Grow All credit and a planted egg are required.")
		end
		BossProgress.save(TargetPlayer)
		TargetPlayer:SetAttribute("GrowAllCredits", Data.GrowAllCredits)
		Context.reconcile(TargetPlayer, nil)
		return true
	end

	const Wanted = {} :: { [string]: boolean }
	for _, BestId: string in EggPetIncomeHelper.bestPetIds(Data.EggPets, Workspace:GetServerTimeNow()) do
		Wanted[BestId] = true
	end
	local Changed = false :: boolean
	for PetId: string, PetRecord in Data.EggPets.pets do
		if PetRecord.active ~= (Wanted[PetId] == true) or (PetRecord.active and not PetRecord.origin) then
			Changed = true
			break
		end
	end
	if not Changed then
		Context.selectPet(TargetPlayer, nil)
		ActiveProjection.inventory:SetAttribute("SelectedPetId", nil)
		const TutorialPet = Data.EggPets.pets[Data.Onboarding.petId]
		if TutorialPet and TutorialPet.active then
			BossProgress.onboardingEvent(TargetPlayer, "PetPlaced", Data.Onboarding.petId)
		end
		return true
	end

	BossProgress.settlePetIncome(TargetPlayer)
	for PetId: string, PetRecord in Data.EggPets.pets do
		PetRecord.active = Wanted[PetId] == true
		if PetRecord.active and not PetRecord.origin then
			PetRecord.origin = { x = 0, y = ActiveProjection.patch.Size.Y / 2 + 0.1, z = 0, yaw = 0 }
		end
	end
	Context.selectPet(TargetPlayer, nil)
	const TutorialPet = Data.EggPets.pets[Data.Onboarding.petId]
	if TutorialPet and TutorialPet.active then
		BossProgress.onboardingEvent(TargetPlayer, "PetPlaced", Data.Onboarding.petId)
	end
	BossProgress.save(TargetPlayer)
	Context.reconcile(TargetPlayer, nil)
	return true
end

-- Functions --

-- ============================================================================
-- 1. PET SELLING & INVENTORY ACTIONS
-- ============================================================================

--[=[
	Sells an inactive pet from a player's inventory for cash after settling passive income.

	@param Context InventoryContext -- EggPets controller state bindings.
	@param TargetPlayer Player -- Player selling a pet.
	@param PetId any -- Candidate pet ID string.
	@return boolean -- True when sold.
	@return string -- Status or failure message.
]=]
function EggPetsInventoryHelper.SellPet(Context: InventoryContext, TargetPlayer: Player, PetId: any): (boolean, string)
	const Data = BossProgress.dataOf(TargetPlayer)
	if not Data or Data.Onboarding.step ~= "Complete" or Context.isBusy(TargetPlayer) then
		return false, "Finish onboarding and return to your shop to sell pets."
	end
	if BossProgress.settlePetIncome(TargetPlayer) == nil then
		return false, "Your balance is not ready yet."
	end
	const MoneyMultiplier = if BossProgress.passBonus(TargetPlayer, Data.Entitlements.Money) then 2 else 1
	const Balance = EggPetIncomeHelper.sellPet(Data.EggPets, PetId, Workspace:GetServerTimeNow(), Data.Coins, MoneyMultiplier)
	if not Balance then
		return false, "That pet is unavailable. Only inactive pets can be sold."
	end
	Data.Coins = Balance
	if Context.getSelectedPet(TargetPlayer) == PetId then
		Context.selectPet(TargetPlayer, nil)
	end
	TargetPlayer:SetAttribute("Coins", Balance)
	BossProgress.save(TargetPlayer)
	Context.reconcile(TargetPlayer, nil)
	return true, "Pet sold!"
end

--[=[
	Processes client PetInventoryAction requests (ReadIndex, Select, Place, Unequip,
	EquipBest, EquipTrail, GrowAll).

	@param Context InventoryContext -- EggPets controller state bindings.
	@param TargetPlayer Player -- Player issuing the inventory action.
	@param Action any -- Action name string.
	@param Value any -- Action payload (pet ID, world Vector3, trail zone, or bitmask).
	@return boolean -- True when the action succeeded.
]=]
function EggPetsInventoryHelper.HandleAction(
	Context: InventoryContext,
	TargetPlayer: Player,
	Action: any,
	Value: any
): boolean
	if Action == "ReadIndex" then
		const Data = BossProgress.dataOf(TargetPlayer)
		if Data and EggPetValidationHelper.readTrails(Data.EggPets, Value) then
			TargetPlayer:SetAttribute("UnreadIndexTrails", Data.EggPets.unreadTrails)
			BossProgress.save(TargetPlayer)
			return true
		end
		return false
	end

	const Now = os.clock()
	if Now - (Context.lastInventoryAction[TargetPlayer] or -math.huge) < 0.1 then
		return false
	end
	Context.lastInventoryAction[TargetPlayer] = Now

	const function SendWarning(Message: string): boolean
		EggsPetsNetwork.packets.PetInventoryWarning.sendTo(Message, TargetPlayer)
		return false
	end

	if Action ~= "Select" and Action ~= "Place" and Action ~= "Unequip" and Action ~= "EquipBest" and Action ~= "EquipTrail" and Action ~= "GrowAll" then
		return SendWarning("Invalid pet action.")
	end
	if Action == "Select" and Value == nil then
		Context.selectPet(TargetPlayer, nil)
		const CurrentProjection = Context.projections[TargetPlayer]
		if CurrentProjection then
			CurrentProjection.inventory:SetAttribute("SelectedPetId", nil)
		end
		return true
	end

	const Data = BossProgress.dataOf(TargetPlayer)
	const ActiveProjection = Context.projections[TargetPlayer]
	if not Data or not ActiveProjection then
		return SendWarning("Your pet inventory is not ready yet.")
	end

	if Action == "EquipTrail" then
		const PreviousTrail = Data.EggPets.equippedTrail
		const GuideCompleted = Data.EggPets.trailGuideCompleted
		if not EggPetValidationHelper.equipTrail(Data.EggPets, Value) then
			return SendWarning("Discover every pet in that zone to unlock its trail.")
		end
		if Data.EggPets.equippedTrail ~= PreviousTrail or Data.EggPets.trailGuideCompleted ~= GuideCompleted then
			BossProgress.save(TargetPlayer)
		end
		TargetPlayer:SetAttribute("EquippedIndexTrail", Data.EggPets.equippedTrail)
		TargetPlayer:SetAttribute("IndexTrailGuideCompleted", Data.EggPets.trailGuideCompleted)
		return true
	end

	if Action == "Unequip" then
		const TargetPet = if type(Value) == "string" then Data.EggPets.pets[Value] else nil
		if not TargetPet then
			return SendWarning("That pet is not in your inventory.")
		end
		if TargetPet.active then
			BossProgress.settlePetIncome(TargetPlayer)
			TargetPet.active = false
			BossProgress.save(TargetPlayer)
			Context.reconcile(TargetPlayer, Value)
		end
		return true
	end

	const Character = TargetPlayer.Character
	const Root = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
	const Humanoid = if Character then Character:FindFirstChildOfClass("Humanoid") else nil
	if not Character or not Root or not Root:IsA("BasePart") or not Humanoid or Humanoid.Health <= 0 or Context.isBusy(TargetPlayer) then
		return SendWarning(if Action == "GrowAll" then "Return to your station to use Grow All." else "Finish your current activity before placing a pet.")
	end

	if Action == "EquipBest" or Action == "GrowAll" then
		return EquipBestOrGrowAll(Context, TargetPlayer, Action, Data, ActiveProjection, Root, SendWarning)
	end

	const TargetId = if Action == "Select" then Value else Context.getSelectedPet(TargetPlayer)
	const TargetPet = if type(TargetId) == "string" then Data.EggPets.pets[TargetId] else nil
	if not TargetPet then
		return SendWarning("Select a pet from your inventory first.")
	end
	if TargetPet.active then
		return SendWarning("That pet is already roaming your station.")
	end
	if Workspace:GetServerTimeNow() < EggPetIncomeHelper.petReadyAt(TargetPet) then
		return SendWarning("Wait for this pet to finish hatching.")
	end
	if Action == "Select" then
		Context.selectPet(TargetPlayer, TargetId :: string)
		ActiveProjection.inventory:SetAttribute("SelectedPetId", TargetId)
		return true
	end

	return PlacementHelper.PlaceSelectedPet(
		TargetPlayer,
		Data,
		ActiveProjection,
		Context.templates,
		Character,
		Root,
		Humanoid,
		TargetId :: string,
		TargetPet,
		Value,
		Context.selectPet,
		Context.reconcile,
		SendWarning
	)
end

return EggPetsInventoryHelper
