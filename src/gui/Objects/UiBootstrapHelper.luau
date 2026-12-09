--!strict
--!native
--!optimize 2

-- Services --
const HttpService = game:GetService("HttpService") :: HttpService
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const Utilities = Shared:WaitForChild("Utilities") :: Folder
const EconomyCore = Utilities:WaitForChild("Economy"):WaitForChild("Core") :: Folder
const FlightCore = Utilities:WaitForChild("Flight"):WaitForChild("Core") :: Folder

-- Libraries --
const GearRules = require(EconomyCore:WaitForChild("GearRules"))
const NumberFormat = require(EconomyCore:WaitForChild("NumberFormat"))
const OnboardingRules = require(EconomyCore:WaitForChild("OnboardingRules"))
const UpgradeEconomy = require(EconomyCore:WaitForChild("UpgradeEconomy"))
const BoosterCatalog = require(FlightCore:WaitForChild("BoosterCatalog"))
const GliderCatalog = require(FlightCore:WaitForChild("GliderCatalog"))
const SledCatalog = require(FlightCore:WaitForChild("SledCatalog"))
const RusticAssets = require(Utilities:WaitForChild("UI"):WaitForChild("Core"):WaitForChild("RusticAssets"))
const GameUi = require(script.Parent:WaitForChild("GameUi"))
const UiBootstrapWorldHelper = require(script.Parent:WaitForChild("UiBootstrapWorldHelper"))

-- Configs --
const STATION_SCREENS: { [string]: boolean } = table.freeze({
	GameUiNavigation = true,
	SettingsButtonGui = true,
	BoostGui = true,
	PetInventoryGui = true,
	WeaponsGui = false,
	GearShopGui = false,
	ShopGui = false,
	CodeGui = false,
	DailyRewardsGui = false,
	GenericPopupGui = false,
	SettingsGui = false,
	PetIndexGui = false,
	DistanceBarGui = false,
})

const GLIDER_ITEMS_BY_ID = {} :: { [string]: any }
for _, GliderEntry in ipairs(GliderCatalog.Items) do
	GLIDER_ITEMS_BY_ID[GliderEntry.Id] = GliderEntry
end

-- Tables --
const UiBootstrapHelper = {
	watchStationPrompts = UiBootstrapWorldHelper.watchStationPrompts,
	attachUnreadIndexBadge = UiBootstrapWorldHelper.attachUnreadIndexBadge,
}

-- Local Functions --
const function DecodeOwnedSet(AttributeName: string): { [string]: boolean }
	const Encoded = Players.LocalPlayer:GetAttribute(AttributeName)
	if type(Encoded) ~= "string" then
		return {}
	end
	const Ok, Decoded = pcall(HttpService.JSONDecode, HttpService, Encoded)
	return if Ok and type(Decoded) == "table" then Decoded else {}
end

const function ReadOnboardingStage(TargetPlayer: Player): string
	const RawStage = TargetPlayer:GetAttribute("OnboardingStage")
	return if type(RawStage) == "string" then RawStage else ""
end

const function GateScreen(Screen: ScreenGui)
	if Screen.Name == "GuiScripts" then
		return
	end
	const LocalPlayer = Players.LocalPlayer
	const Stage = ReadOnboardingStage(LocalPlayer)
	if
		LocalPlayer:GetAttribute("UiAtStation") ~= true
		or (Screen.Name == "DailyRewardsGui" and LocalPlayer:GetAttribute("OnboardingComplete") ~= true)
		or (Screen.Name == "GearShopGui" and not OnboardingRules.shopAllowed(Stage))
	then
		Screen.Enabled = false
	elseif STATION_SCREENS[Screen.Name] then
		Screen.Enabled = true
	end
end

-- Functions --

-- ============================================================================
-- 1. STATION GATING & EQUIPMENT SNAPSHOT
-- ============================================================================

--[=[
	Binds station visibility gating to all tracked HUD/modal ScreenGuis while explicitly ignoring GuiScripts.
	@param playerGui Target PlayerGui container.
	@param cleanup Owning Janitor.
]=]
function UiBootstrapHelper.bindStationScreens(playerGui: PlayerGui, cleanup: any)
	const function BindCandidate(Candidate: Instance)
		if
			not Candidate:IsA("ScreenGui")
			or Candidate.Name == "GuiScripts"
			or STATION_SCREENS[Candidate.Name] == nil
		then
			return
		end
		cleanup:Add(
			Candidate:GetPropertyChangedSignal("Enabled"):Connect(function()
				GateScreen(Candidate)
			end),
			"Disconnect",
			Candidate
		)
		GateScreen(Candidate)
	end

	for _, ChildScreen: Instance in ipairs(playerGui:GetChildren()) do
		BindCandidate(ChildScreen)
	end
	cleanup:Add(playerGui.ChildAdded:Connect(BindCandidate))
	cleanup:Add(playerGui.ChildRemoved:Connect(function(Removed: Instance)
		cleanup:Remove(Removed)
	end))
	cleanup:Add(Players.LocalPlayer:GetAttributeChangedSignal("UiAtStation"):Connect(function()
		for _, ChildScreen: Instance in ipairs(playerGui:GetChildren()) do
			if
				ChildScreen:IsA("ScreenGui")
				and ChildScreen.Name ~= "GuiScripts"
				and STATION_SCREENS[ChildScreen.Name] ~= nil
			then
				GateScreen(ChildScreen)
			end
		end
	end))
end

--[=[
	Builds the normalized GameUi.Equipment snapshot across Gliders, Sleds, and Boosters for LocalPlayer.
	@return Array of GameUi.Equipment records.
]=]
function UiBootstrapHelper.buildEquipmentSnapshot(): { GameUi.Equipment }
	const LocalPlayer = Players.LocalPlayer
	const RawGlider = LocalPlayer:GetAttribute("EquippedGliderId")
	const SelectedGlider = if type(RawGlider) == "string" then RawGlider else GliderCatalog.DefaultId
	const RawStage = LocalPlayer:GetAttribute("OnboardingStage")
	const StageArg: string? = if type(RawStage) == "string" then RawStage else nil

	const Items = {} :: { GameUi.Equipment }
	const OwnedGliders = DecodeOwnedSet("OwnedGliders")
	const OwnedBoosters = DecodeOwnedSet("OwnedBoosters")
	const GearItemsArt = RusticAssets.GearItems :: { [string]: { preview: string, previewLocked: string } }

	for _, Entry in ipairs(GearRules.Items.gliders) do
		const Item = GLIDER_ITEMS_BY_ID[Entry.Id]
		const Art = GearItemsArt[Entry.Id]
		const Cost = UpgradeEconomy.gearCost("gliders", Entry.Id, StageArg) or 0
		table.insert(Items, {
			id = Item.Id,
			name = Item.Name,
			image = if Art then Art.preview else "",
			lockedImage = if Art then Art.previewLocked else "",
			rarity = Entry.Rarity,
			category = "Gliders",
			priceText = "$" .. NumberFormat(Cost),
			owned = OwnedGliders[Item.Id] == true,
			equipped = Item.Id == SelectedGlider,
		})
	end

	const RawSled = LocalPlayer:GetAttribute("EquippedSledId")
	const SelectedSled = if type(RawSled) == "string" then RawSled else SledCatalog.DefaultId
	const RawUpgrade = LocalPlayer:GetAttribute("SledUpgradeId")
	const UpgradeId = if type(RawUpgrade) == "string" then RawUpgrade else SledCatalog.DefaultId
	const UnlockedSled = SledCatalog.Entries[UpgradeId] or SledCatalog.Entries[SledCatalog.DefaultId]

	for _, SledItem in ipairs(SledCatalog.Items) do
		table.insert(Items, {
			id = SledItem.Id,
			name = SledItem.Name,
			image = "",
			category = "Sleds",
			priceText = "",
			owned = SledItem.Speed <= UnlockedSled.Speed,
			equipped = SledItem.Id == SelectedSled,
		})
	end

	const SelectedBooster = LocalPlayer:GetAttribute("EquippedBoosterId")
	for _, Entry in ipairs(GearRules.Items.boosters) do
		const Item = BoosterCatalog.Entries[Entry.Id]
		const Art = GearItemsArt[Entry.Id]
		const Cost = UpgradeEconomy.gearCost("boosters", Entry.Id, StageArg) or 0
		table.insert(Items, {
			id = Item.Id,
			name = Item.Name,
			image = if Art then Art.preview else "",
			lockedImage = if Art then Art.previewLocked else "",
			rarity = Entry.Rarity,
			category = "Boosters",
			priceText = "$" .. NumberFormat(Cost),
			owned = OwnedBoosters[Item.Id] == true,
			equipped = Item.Id == SelectedBooster,
		})
	end

	return Items
end

return UiBootstrapHelper
