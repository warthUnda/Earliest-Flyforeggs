--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const ServerScriptService = game:GetService("ServerScriptService") :: ServerScriptService
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const SharedUtilities = SharedFolder:WaitForChild("Utilities") :: Folder
const EconomyCore = SharedUtilities:WaitForChild("Economy"):WaitForChild("Core") :: Folder
const NetworkCore = SharedUtilities:WaitForChild("Network"):WaitForChild("Core") :: Folder
const NetworkController = SharedUtilities:WaitForChild("Network"):WaitForChild("Controller") :: Folder

const ServerRoot = ServerScriptService:WaitForChild("Server") :: Folder
const ObjectsFolder = ServerRoot:WaitForChild("Objects") :: Folder
const StationController = ObjectsFolder:WaitForChild("Station"):WaitForChild("Controller") :: Folder
const FlightController = ObjectsFolder:WaitForChild("Flight"):WaitForChild("Controller") :: Folder
const EggsPetsController = ObjectsFolder:WaitForChild("EggsPets"):WaitForChild("Controller") :: Folder

-- Libraries --
const GearRules = require(EconomyCore:WaitForChild("GearRules"))
const OnboardingRules = require(EconomyCore:WaitForChild("OnboardingRules"))
const Network = require(NetworkController:WaitForChild("GliderNetwork"))
const EggsPetsNetwork = require(NetworkController:WaitForChild("EggsPetsNetwork"))
const NetworkSchema = require(NetworkCore:WaitForChild("NetworkSchema"))
const Berths = require(StationController:WaitForChild("Berths"))
const RideState = require(FlightController:WaitForChild("RideState"))
const GliderEquipment = require(FlightController:WaitForChild("GliderEquipment"))
const BoosterEquipment = require(FlightController:WaitForChild("BoosterEquipment"))
const EggPets = require(EggsPetsController:WaitForChild("EggPets"))
const BossProgress = require(script.Parent:WaitForChild("BossProgress"))
const GearShopHelper = require(script.Parent:WaitForChild("GearShopHelper"))

-- Configs --
const RANGE = 16 :: number

-- Variables --
local Started = false :: boolean

-- Tables --
const Shops = {} :: { [number]: Model }
const Connections = {} :: { [Player]: { RBXScriptConnection } }
const LastRequests = {} :: { [Player]: number }
const GearShop = {}

-- Local Functions --
const function ShopOf(TargetPlayer: Player): Model?
	const Berth = Berths.berthOf(TargetPlayer)
	return if Berth then Shops[Berth] else nil
end

const function Refresh(TargetPlayer: Player)
	const BerthShop = ShopOf(TargetPlayer)
	const Counter = if BerthShop then BerthShop:FindFirstChild("CounterTop", true) else nil
	const Anchor = if Counter then Counter:FindFirstChild("GearShopAnchor") else nil
	const ShopPrompt = if Anchor then Anchor:FindFirstChild("GearShopPrompt") else nil
	if not BerthShop or not Anchor or not ShopPrompt or not ShopPrompt:IsA("ProximityPrompt") then
		return
	end

	const Stage = TargetPlayer:GetAttribute("OnboardingStage") or ""
	BerthShop:SetAttribute("OwnerUserId", TargetPlayer.UserId)
	ShopPrompt:SetAttribute("OwnerUserId", TargetPlayer.UserId)
	ShopPrompt.Enabled = BossProgress.dataOf(TargetPlayer) ~= nil
		and TargetPlayer:GetAttribute("UiAtStation") == true
		and OnboardingRules.shopAllowed(Stage)

	const SellPrompt = Anchor:FindFirstChild("SellPetsPrompt")
	if SellPrompt and SellPrompt:IsA("ProximityPrompt") then
		SellPrompt:SetAttribute("OwnerUserId", TargetPlayer.UserId)
		SellPrompt.Enabled = ShopPrompt.Enabled and Stage == "Complete"
	end
end

const function Watch(TargetPlayer: Player)
	Connections[TargetPlayer] = {
		TargetPlayer:GetAttributeChangedSignal("PlayerDataReady"):Connect(function()
			Refresh(TargetPlayer)
		end),
		TargetPlayer:GetAttributeChangedSignal("OnboardingStage"):Connect(function()
			Refresh(TargetPlayer)
		end),
		TargetPlayer:GetAttributeChangedSignal("UiAtStation"):Connect(function()
			Refresh(TargetPlayer)
		end),
	}
	Refresh(TargetPlayer)
end

-- Functions --

-- ============================================================================
-- 1. SHOP ACCESS, GEAR PURCHASES & PET SELLING
-- ============================================================================

--[=[
	Validates whether a player is standing within range of their station's ShopStand
	while idle at station and permitted by onboarding rules.

	@param TargetPlayer Player -- Player attempting to access the shop.
	@return boolean -- True when shop access is allowed.
]=]
function GearShop.canAccess(TargetPlayer: Player): boolean
	const BerthShop = ShopOf(TargetPlayer)
	const Berth = Berths.berthOf(TargetPlayer)
	const World = if Berth then Berths.worldOf(Berth) else nil
	const Counter = if BerthShop then BerthShop:FindFirstChild("CounterTop", true) else nil
	const Anchor = if Counter then Counter:FindFirstChild("GearShopAnchor") else nil
	const Character = TargetPlayer.Character
	const Root = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
	const Humanoid = if Character then Character:FindFirstChildOfClass("Humanoid") else nil
	if
		TargetPlayer.Parent ~= Players
		or not BerthShop
		or not World
		or World.plate:FindFirstChild("ShopStand") ~= BerthShop
		or not World.plate:IsDescendantOf(Workspace)
		or TargetPlayer:GetAttribute("UiAtStation") ~= true
		or RideState.get().phaseOf(TargetPlayer) ~= nil
		or not BossProgress.dataOf(TargetPlayer)
		or not OnboardingRules.shopAllowed(TargetPlayer:GetAttribute("OnboardingStage") or "")
		or not Anchor
		or not Anchor:IsA("Attachment")
		or not Character
		or not Character:IsDescendantOf(Workspace)
		or not Root
		or not Root:IsA("BasePart")
		or not Humanoid
		or Humanoid.Health <= 0
	then
		return false
	end
	const Distance = (Root.Position - Anchor.WorldPosition).Magnitude
	return Distance == Distance and Distance <= RANGE
end

--[=[
	Processes a rate-limited pet sale request at the player's station shop counter.

	@param TargetPlayer Player -- Player selling a pet.
	@param PetId any -- Candidate pet ID string.
	@return boolean -- True when sold.
	@return string -- Status message for UI feedback.
]=]
function GearShop.sell(TargetPlayer: Player, PetId: any): (boolean, string)
	const Now = os.clock()
	if Now - (LastRequests[TargetPlayer] or -math.huge) < 0.2 then
		return false, "Please wait a moment."
	end
	LastRequests[TargetPlayer] = Now
	if not GearShop.canAccess(TargetPlayer) or TargetPlayer:GetAttribute("OnboardingStage") ~= "Complete" then
		return false, "Finish onboarding and return to your shop to sell pets."
	end
	return EggPets.sellPet(TargetPlayer, PetId)
end

--[=[
	Purchases and equips a glider or booster at the player's station shop counter.

	@param TargetPlayer Player -- Player buying gear.
	@param Kind GearRules.Kind -- "gliders" or "boosters".
	@param ItemId string -- Catalog item identifier.
	@return boolean -- True when purchased and equipped.
]=]
function GearShop.buy(TargetPlayer: Player, Kind: GearRules.Kind, ItemId: string): boolean
	const Now = os.clock()
	if Now - (LastRequests[TargetPlayer] or -math.huge) < 0.2 then
		return false
	end
	LastRequests[TargetPlayer] = Now
	if not GearShop.canAccess(TargetPlayer) or not GearRules.Entries[Kind][ItemId] then
		return false
	end
	const IsPrepared = if Kind == "gliders"
		then GliderEquipment.prepared(ItemId)
		else BoosterEquipment.prepared(ItemId)
	if not IsPrepared then
		return false
	end
	if not BossProgress.buyGear(TargetPlayer, Kind, ItemId) then
		return false
	end
	return if Kind == "gliders"
		then GliderEquipment.equip(TargetPlayer, ItemId)
		else BoosterEquipment.equip(TargetPlayer, ItemId)
end

-- ============================================================================
-- 2. STATION SHOP STARTUP & CLEANUP
-- ============================================================================

--[=[
	Provisions ShopStand booths across all berths and binds buy/sell remote callbacks.
]=]
function GearShop.start()
	if Started then
		return
	end
	Started = true

	if not GearShopHelper.ProvisionStations(Shops, ShopOf, GearShop.canAccess) then
		return
	end

	EggsPetsNetwork.packets.SellPetsRequest.listen(function(PetId: string, TargetPlayer: Player?)
		if not TargetPlayer then
			return
		end
		const Success: boolean, Message: string = GearShop.sell(TargetPlayer, PetId)
		EggsPetsNetwork.packets.SellPetsResult.sendTo({
			ok = Success,
			message = Message,
		}, TargetPlayer)
	end)

	Network.packets.BuyGlider.listen(function(ItemId: string, TargetPlayer: Player?)
		if TargetPlayer and TargetPlayer.Parent == Players and NetworkSchema.ValidString(ItemId, 1, 256) then
			GearShop.buy(TargetPlayer, "gliders", ItemId)
		end
	end)
	Network.packets.BuyBooster.listen(function(ItemId: string, TargetPlayer: Player?)
		if TargetPlayer and TargetPlayer.Parent == Players and NetworkSchema.ValidString(ItemId, 1, 256) then
			GearShop.buy(TargetPlayer, "boosters", ItemId)
		end
	end)

	Players.PlayerAdded:Connect(Watch)
	Players.PlayerRemoving:Connect(function(LeavingPlayer: Player)
		const OwnedConnections = Connections[LeavingPlayer]
		if OwnedConnections then
			for _, Connection: RBXScriptConnection in OwnedConnections do
				Connection:Disconnect()
			end
		end
		Connections[LeavingPlayer] = nil
		LastRequests[LeavingPlayer] = nil
		GearShopHelper.ClearOwnerPrompts(Shops, LeavingPlayer.UserId)
	end)

	for _, ExistingPlayer: Player in Players:GetPlayers() do
		Watch(ExistingPlayer)
	end
end

return GearShop
