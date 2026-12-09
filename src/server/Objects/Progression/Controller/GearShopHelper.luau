--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const ServerScriptService = game:GetService("ServerScriptService") :: ServerScriptService

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const NetworkController = SharedFolder:WaitForChild("Utilities"):WaitForChild("Network"):WaitForChild("Controller") :: Folder

const ServerRoot = ServerScriptService:WaitForChild("Server") :: Folder
const ObjectsFolder = ServerRoot:WaitForChild("Objects") :: Folder
const StationController = ObjectsFolder:WaitForChild("Station"):WaitForChild("Controller") :: Folder

-- Libraries --
const Network = require(NetworkController:WaitForChild("GliderNetwork"))
const EggsPetsNetwork = require(NetworkController:WaitForChild("EggsPetsNetwork"))
const Berths = require(StationController:WaitForChild("Berths"))

-- Configs --
const RANGE = 16 :: number

-- Tables --
const GearShopHelper = {}

-- Functions --

-- ============================================================================
-- 1. BOOTH BAKING & PROXIMITY PROMPT INSTALLATION
-- ============================================================================

--[=[
	Strips scripts from a shop booth model and anchors all BasePart descendants.

	@param ShopModel Model -- Booth model to make static.
]=]
function GearShopHelper.MakeStatic(ShopModel: Model)
	for _, Descendant: Instance in ShopModel:GetDescendants() do
		if Descendant:IsA("LuaSourceContainer") then
			Descendant:Destroy()
		elseif Descendant:IsA("BasePart") then
			Descendant.Anchored = true
		end
	end
end

--[=[
	Bakes a ProceduralModel shop booth's Generated child into a clean static Model.

	@param SourceModel Model -- Procedural booth model.
	@return Model? -- Baked static Model, or nil if CounterTop geometry is missing.
]=]
function GearShopHelper.Bake(SourceModel: Model): Model?
	const Generated = SourceModel:FindFirstChild("Generated")
	if not Generated or not Generated:FindFirstChild("CounterTop", true) then
		warn(`[GearShop] {SourceModel:GetFullName()} has no completed authored booth geometry`)
		return nil
	end
	const BakedShop = Instance.new("Model")
	BakedShop.Name = SourceModel.Name
	Generated:Clone().Parent = BakedShop
	BakedShop.WorldPivot = SourceModel:GetPivot()
	GearShopHelper.MakeStatic(BakedShop)
	return BakedShop
end

--[=[
	Clones or bakes ShopStand models across all station berths and attaches
	GearShopPrompt and SellPetsPrompt proximity interactions.

	@param Shops { [number]: Model } -- Destination berth-to-shop map.
	@param ShopOf (Player) -> Model? -- Lookup returning a player's owned shop model.
	@param CanAccess (Player) -> boolean -- Access predicate for prompt validation.
	@return boolean -- True when station booths were provisioned cleanly.
]=]
function GearShopHelper.ProvisionStations(
	Shops: { [number]: Model },
	ShopOf: (Player) -> Model?,
	CanAccess: (Player) -> boolean
): boolean
	const SourceWorld = Berths.worldOf(1)
	const RawSource = if SourceWorld then SourceWorld.plate:FindFirstChild("ShopStand") else nil
	if not SourceWorld or not RawSource or not RawSource:IsA("Model") then
		warn("[GearShop] Authored PlayerPlate1.ShopStand is missing; purchases remain disabled")
		return false
	end

	local SourceShop: Model = RawSource
	const RelativeOffset = SourceWorld.plate.CFrame:ToObjectSpace(SourceShop:GetPivot())
	if SourceShop:IsA("ProceduralModel") then
		const Baked = GearShopHelper.Bake(SourceShop)
		if not Baked then
			return false
		end
		SourceShop:Destroy()
		Baked.Parent = SourceWorld.plate
		SourceShop = Baked
	else
		GearShopHelper.MakeStatic(SourceShop)
	end

	for Berth = 1, Berths.stationCount do
		const World = Berths.worldOf(Berth)
		if not World then
			continue
		end
		const Existing = World.plate:FindFirstChild("ShopStand")
		local BerthShop: Model
		if Existing then
			if not Existing:IsA("Model") then
				continue
			end
			if Existing:IsA("ProceduralModel") then
				const Baked = GearShopHelper.Bake(Existing)
				if not Baked then
					continue
				end
				Existing:Destroy()
				Baked.Parent = World.plate
				BerthShop = Baked
			else
				BerthShop = Existing
				GearShopHelper.MakeStatic(BerthShop)
			end
		else
			BerthShop = SourceShop:Clone()
			BerthShop:PivotTo(World.plate.CFrame * RelativeOffset)
			BerthShop.Parent = World.plate
		end

		Shops[Berth] = BerthShop
		const Counter = BerthShop:FindFirstChild("CounterTop", true)
		if not Counter or not Counter:IsA("BasePart") then
			warn(`[GearShop] berth {Berth} is missing its authored CounterTop`)
			continue
		end
		const PreviousAnchor = Counter:FindFirstChild("GearShopAnchor")
		if PreviousAnchor then
			PreviousAnchor:Destroy()
		end

		const Anchor = Instance.new("Attachment")
		Anchor.Name = "GearShopAnchor"
		Anchor.Position = Vector3.new(0, Counter.Size.Y / 2 + 2, 0)
		Anchor.Parent = Counter

		const ShopPrompt = Instance.new("ProximityPrompt")
		ShopPrompt.Name = "GearShopPrompt"
		ShopPrompt.ActionText = "Shop"
		ShopPrompt.ObjectText = "Gear shop"
		ShopPrompt.KeyboardKeyCode = Enum.KeyCode.E
		ShopPrompt.MaxActivationDistance = RANGE
		ShopPrompt.RequiresLineOfSight = false
		ShopPrompt.Enabled = false
		ShopPrompt.Parent = Anchor
		ShopPrompt.Triggered:Connect(function(TriggeringPlayer: Player)
			if ShopOf(TriggeringPlayer) == BerthShop and CanAccess(TriggeringPlayer) then
				Network.packets.OpenGearShop.sendTo(nil, TriggeringPlayer)
			end
		end)

		const SellPrompt = Instance.new("ProximityPrompt")
		SellPrompt.Name = "SellPetsPrompt"
		SellPrompt.ActionText = "Sell pets"
		SellPrompt.ObjectText = "Gear shop"
		SellPrompt.KeyboardKeyCode = Enum.KeyCode.F
		SellPrompt.GamepadKeyCode = Enum.KeyCode.ButtonY
		SellPrompt.MaxActivationDistance = RANGE
		SellPrompt.RequiresLineOfSight = false
		SellPrompt.UIOffset = Vector2.new(0, 80)
		SellPrompt.Enabled = false
		SellPrompt.Parent = Anchor
		SellPrompt.Triggered:Connect(function(TriggeringPlayer: Player)
			if
				ShopOf(TriggeringPlayer) == BerthShop
				and CanAccess(TriggeringPlayer)
				and TriggeringPlayer:GetAttribute("OnboardingStage") == "Complete"
			then
				EggsPetsNetwork.packets.SellPetsOpen.sendTo(nil, TriggeringPlayer)
			end
		end)
	end

	return true
end

--[=[
	Clears owner attributes and disables shop/sell prompts for any shop owned by a leaving player.

	@param Shops { [number]: Model } -- Berth-to-shop map.
	@param UserId number -- Leaving player's UserId.
]=]
function GearShopHelper.ClearOwnerPrompts(Shops: { [number]: Model }, UserId: number)
	for _, BerthShop: Model in Shops do
		if BerthShop:GetAttribute("OwnerUserId") ~= UserId then
			continue
		end
		BerthShop:SetAttribute("OwnerUserId", nil)
		const Counter = BerthShop:FindFirstChild("CounterTop", true)
		const Anchor = if Counter then Counter:FindFirstChild("GearShopAnchor") else nil
		const ShopPrompt = if Anchor then Anchor:FindFirstChild("GearShopPrompt") else nil
		if ShopPrompt and ShopPrompt:IsA("ProximityPrompt") then
			ShopPrompt.Enabled = false
			ShopPrompt:SetAttribute("OwnerUserId", nil)
		end
		const SellPrompt = if Anchor then Anchor:FindFirstChild("SellPetsPrompt") else nil
		if SellPrompt and SellPrompt:IsA("ProximityPrompt") then
			SellPrompt.Enabled = false
			SellPrompt:SetAttribute("OwnerUserId", nil)
		end
	end
end

return GearShopHelper
