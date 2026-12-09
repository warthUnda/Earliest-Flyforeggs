--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const Packages = ReplicatedStorage:WaitForChild("Packages") :: Folder
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const Utilities = Shared:WaitForChild("Utilities") :: Folder

-- Libraries --
const Charm = require(Packages:WaitForChild("Charm"))
const Janitor = require(Packages:WaitForChild("Janitor"))
const OnboardingRules = require(Utilities:WaitForChild("Economy"):WaitForChild("Core"):WaitForChild("OnboardingRules"))
const UiMath = require(Utilities:WaitForChild("UI"):WaitForChild("Core"):WaitForChild("UiMath"))
const GameUiCommonHelper = require(script.Parent:WaitForChild("GameUiCommonHelper"))
const GameUiHudHelper = require(script.Parent:WaitForChild("GameUiHudHelper"))
const GameUiEquipmentHelper = require(script.Parent:WaitForChild("GameUiEquipmentHelper"))

-- Configs --
export type Category = GameUiCommonHelper.Category
export type Equipment = GameUiCommonHelper.Equipment
export type Product = GameUiCommonHelper.Product
export type Boost = GameUiCommonHelper.Boost
export type Config = GameUiCommonHelper.Config
export type ActionButton = GameUiCommonHelper.ActionButton

export type GameUiController = {
	openGearShop: (requestedCategory: Category?) -> (),
	updateEquipment: (items: { Equipment }) -> (),
	updateDistance: (value: number?, target: number?) -> (),
	updateRunPhase: (phase: string?) -> (),
	updateBoosts: (serverExpiries: { [string]: number }) -> (),
	destroy: () -> (),
}

type DistanceState = {
	fraction: number?,
	phase: string?,
}

const GEAR_SHOP_EXCLUSIVE_PANELS = table.freeze({ "WeaponsGui", "ShopGui", "GearShopGui" })

-- Tables --
const GameUi = {}

-- Local Functions --
const function CopyEquipment(Items: { Equipment }): { Equipment }
	const Snapshot = table.create(#Items) :: { Equipment }
	for Index, Entry: Equipment in ipairs(Items) do
		Snapshot[Index] = table.clone(Entry)
	end
	return Snapshot
end

-- Functions --

-- ============================================================================
-- 1. NAVIGATION BUTTON FACTORY & MAIN GAME UI MOUNT
-- ============================================================================

--[=[
	Creates a sidebar navigation button matching GameUiNavigation styling.
	@param parent Sidebar container Frame.
	@param name Button instance name.
	@param title Button caption text.
	@param icon Optional rbxassetid icon string.
	@return Styled ActionButton.
]=]
function GameUi.navigationButton(parent: Instance, name: string, title: string, icon: string?): ActionButton
	return GameUiCommonHelper.createNavigationButton(parent, name, title, icon)
end

--[=[
	Mounts the GameUiNavigation sidebar, WeaponsGui/GearShopGui equipment catalogs, DistanceBarGui, and BoostGui HUDs.
	@param playerGui Target PlayerGui container.
	@param config GameUi.Config initial state and purchase/equip handlers.
	@return GameUiController handle.
]=]
function GameUi.mount(playerGui: PlayerGui, config: Config): GameUiController
	assert(not playerGui:FindFirstChild("GameUiNavigation"), "GameUi is already mounted")

	const Lifetime = Janitor.new()
	const BoundScreens = {} :: { [Instance]: () -> () }
	const EquipmentAtom = Charm.atom(CopyEquipment(config.equipment))
	const DistanceAtom = Charm.atom({ fraction = nil, phase = nil } :: DistanceState)
	const ExpiriesAtom = Charm.atom({} :: { [string]: number })
	local IsDestroyed = false
	local ShopCategorySetter: ((Category) -> ())? = nil

	const function CheckDestroyed(): boolean
		return IsDestroyed
	end

	GameUiCommonHelper.mountNavigationSidebar(playerGui, Lifetime, CheckDestroyed)

	const function BindScreen(Candidate: Instance)
		if IsDestroyed or BoundScreens[Candidate] or not Candidate:IsA("ScreenGui") then
			return
		end

		if Candidate.Name == "ShopGui" then
			BoundScreens[Candidate] = function() end
			return
		end

		const IsGearShop = Candidate.Name == "GearShopGui"
		if Candidate.Name == "WeaponsGui" or IsGearShop then
			const RenderFn = GameUiEquipmentHelper.bindEquipmentScreen(
				Candidate,
				config,
				Lifetime,
				EquipmentAtom,
				IsGearShop,
				function(Setter: (Category) -> ())
					ShopCategorySetter = Setter
				end
			)
			if RenderFn then
				BoundScreens[Candidate] = RenderFn
			end
		elseif Candidate.Name == "DistanceBarGui" then
			const RenderFn = GameUiHudHelper.bindDistanceBar(Candidate, playerGui, Lifetime, DistanceAtom, CheckDestroyed)
			if RenderFn then
				BoundScreens[Candidate] = RenderFn
			end
		elseif Candidate.Name == "BoostGui" then
			const RenderFn = GameUiHudHelper.bindBoostHud(Candidate, config.boosts, Lifetime, ExpiriesAtom)
			if RenderFn then
				BoundScreens[Candidate] = RenderFn
			end
		end
	end

	local IsBindQueued = false
	const function QueueBind()
		if IsBindQueued then
			return
		end
		IsBindQueued = true
		task.defer(function()
			IsBindQueued = false
			if not IsDestroyed then
				for _, ChildScreen: Instance in ipairs(playerGui:GetChildren()) do
					BindScreen(ChildScreen)
				end
			end
		end)
	end

	Lifetime:Add(playerGui.DescendantAdded:Connect(QueueBind))
	Lifetime:Add(playerGui.ChildRemoved:Connect(function(Removed: Instance)
		if BoundScreens[Removed] then
			BoundScreens[Removed] = nil
			Lifetime:Remove(Removed)
		end
	end))
	QueueBind()

	return {
		openGearShop = function(requestedCategory: Category?)
			const RawStage = Players.LocalPlayer:GetAttribute("OnboardingStage")
			const Stage = if type(RawStage) == "string" then RawStage else ""
			if
				IsDestroyed
				or Players.LocalPlayer:GetAttribute("UiAtStation") ~= true
				or not OnboardingRules.shopAllowed(Stage)
			then
				return
			end
			if ShopCategorySetter then
				ShopCategorySetter(
					if Stage == "BuyBooster"
						then "Boosters"
						elseif Stage == "BuyGlider" then "Gliders"
						else (requestedCategory or "Gliders")
				)
			end
			for _, PanelName: string in ipairs(GEAR_SHOP_EXCLUSIVE_PANELS) do
				const Panel = playerGui:FindFirstChild(PanelName)
				if Panel and Panel:IsA("ScreenGui") then
					Panel.Enabled = PanelName == "GearShopGui"
				end
			end
		end,

		updateEquipment = function(items: { Equipment })
			if not IsDestroyed then
				EquipmentAtom(CopyEquipment(items))
			end
		end,

		updateDistance = function(value: number?, target: number?)
			if not IsDestroyed then
				const NextFraction = UiMath.distanceFraction(value, target)
				const Previous = DistanceAtom()
				if NextFraction ~= Previous.fraction then
					DistanceAtom({ fraction = NextFraction, phase = Previous.phase })
				end
			end
		end,

		updateRunPhase = function(phase: string?)
			if not IsDestroyed then
				const Previous = DistanceAtom()
				if phase ~= Previous.phase then
					DistanceAtom({ fraction = Previous.fraction, phase = phase })
				end
			end
		end,

		updateBoosts = function(serverExpiries: { [string]: number })
			if not IsDestroyed then
				ExpiriesAtom(table.clone(serverExpiries))
			end
		end,

		destroy = function()
			if IsDestroyed then
				return
			end
			IsDestroyed = true
			Lifetime:Destroy()
			table.clear(BoundScreens)
		end,
	}
end

return GameUi
