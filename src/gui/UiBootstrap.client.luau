--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const LocalPlayer = Players.LocalPlayer
const PlayerGui = LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui
const PlayerScripts = LocalPlayer:WaitForChild("PlayerScripts") :: PlayerScripts
const ClientObjects = PlayerScripts:WaitForChild("Client"):WaitForChild("Objects") :: Folder
const Packages = ReplicatedStorage:WaitForChild("Packages") :: Folder
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const Utilities = Shared:WaitForChild("Utilities") :: Folder
const EconomyCore = Utilities:WaitForChild("Economy"):WaitForChild("Core") :: Folder
const FlightCore = Utilities:WaitForChild("Flight"):WaitForChild("Core") :: Folder
const GuiObjects = script.Parent:WaitForChild("Objects") :: Folder

-- Libraries --
const Janitor = require(Packages:WaitForChild("Janitor"))

-- Variables --
local StartupThread: thread? = coroutine.running()
local IsStopped = false
local IsEquipmentRefreshQueued = false

-- Tables --
const Cleanup = Janitor.new()
Cleanup:Add(function()
	IsStopped = true
	const Worker = StartupThread
	StartupThread = nil
	if Worker and Worker ~= coroutine.running() and coroutine.status(Worker) ~= "dead" then
		task.cancel(Worker)
	end
end, true)

script.Destroying:Connect(function()
	Cleanup:Destroy()
end)

if IsStopped then
	return
end

const GearRules = require(EconomyCore:WaitForChild("GearRules"))
const BoosterCatalog = require(FlightCore:WaitForChild("BoosterCatalog"))
const SledCatalog = require(FlightCore:WaitForChild("SledCatalog"))
const GliderNetwork = require(Utilities:WaitForChild("Network"):WaitForChild("Controller"):WaitForChild("GliderNetwork"))
const RusticAssets = require(Utilities:WaitForChild("UI"):WaitForChild("Core"):WaitForChild("RusticAssets"))
const Music = require(ClientObjects:WaitForChild("World"):WaitForChild("Controller"):WaitForChild("Music"))
const PremiumEggVisuals = require(
	ClientObjects:WaitForChild("EggsPets"):WaitForChild("Controller"):WaitForChild("PremiumEggVisuals")
)
const GameUi = require(GuiObjects:WaitForChild("GameUi"))
const InstantGrowth = require(GuiObjects:WaitForChild("InstantGrowth"))
const PetIndex = require(GuiObjects:WaitForChild("PetIndex"))
const PlayerSettings = require(GuiObjects:WaitForChild("PlayerSettings"))
const RobuxShop = require(GuiObjects:WaitForChild("RobuxShop"))
const RunResults = require(GuiObjects:WaitForChild("RunResults"))
const RusticInteraction = require(GuiObjects:WaitForChild("RusticInteraction"))
const UiAssets = require(GuiObjects:WaitForChild("UiAssets"))
const UiBootstrapHelper = require(GuiObjects:WaitForChild("UiBootstrapHelper"))
const UtilityUi = require(GuiObjects:WaitForChild("UtilityUi"))

-- Configs --
const EQUIPMENT_ATTRIBUTES = table.freeze({
	"EquippedGliderId",
	"EquippedSledId",
	"SledUpgradeId",
	"EquippedBoosterId",
	"OwnedGliders",
	"OwnedBoosters",
	"PlayerDataReady",
	"OnboardingStage",
})
const DAILY_ATTRIBUTES = table.freeze({ "DailyClaims", "DailyLastClaimDay", "PlayerDataReady" })
const BOOST_ATTRIBUTES = table.freeze({ "LuckBoostUntil", "EarningsBoostUntil" })

-- Functions --

-- ============================================================================
-- 1. GUI SUBSYSTEM BOOTSTRAP & STATE SYNCHRONIZATION
-- ============================================================================

PlayerGui:SetAttribute("UiBootstrapReady", false)
Cleanup:Add(UiAssets.mount(PlayerGui), true)

const EquipmentSource = PlayerGui:WaitForChild("WeaponsGui") :: ScreenGui
repeat
	const ExpectedCount = ReplicatedStorage:GetAttribute("EquipmentUiDescendantCount")
	if type(ExpectedCount) == "number" and #EquipmentSource:GetDescendants() >= ExpectedCount then
		break
	end
	task.wait(0.05)
until IsStopped

if IsStopped then
	return
end

const GearShopClone = EquipmentSource:Clone()
GearShopClone.Name = "GearShopGui"
GearShopClone.Enabled = false
GearShopClone.Parent = PlayerGui
Cleanup:Add(GearShopClone)

UiBootstrapHelper.bindStationScreens(PlayerGui, Cleanup)

const GameUiHandle = GameUi.mount(PlayerGui, {
	equipment = UiBootstrapHelper.buildEquipmentSnapshot(),
	products = {},
	boosts = {
		{ id = "luck", slot = "Skip", name = "2× Luck", image = RusticAssets.Clover },
		{ id = "earnings", slot = "Gem", name = "2× Earnings", image = RusticAssets.Cash },
	},
	requestPurchase = function(ItemId: string)
		if GearRules.Entries.boosters[ItemId] then
			GliderNetwork.packets.BuyBooster.send(ItemId)
		else
			GliderNetwork.packets.BuyGlider.send(ItemId)
		end
	end,
	requestEquip = function(ItemId: string)
		if SledCatalog.Entries[ItemId] then
			GliderNetwork.packets.EquipSled.send(ItemId)
		elseif BoosterCatalog.Entries[ItemId] then
			GliderNetwork.packets.EquipBooster.send(ItemId)
		else
			GliderNetwork.packets.EquipGlider.send(ItemId)
		end
	end,
})
Cleanup:Add(GameUiHandle.destroy, true)

for _, AttributeName: string in ipairs(EQUIPMENT_ATTRIBUTES) do
	Cleanup:Add(LocalPlayer:GetAttributeChangedSignal(AttributeName):Connect(function()
		if IsEquipmentRefreshQueued then
			return
		end
		IsEquipmentRefreshQueued = true
		Cleanup:Add(
			task.defer(function()
				IsEquipmentRefreshQueued = false
				GameUiHandle.updateEquipment(UiBootstrapHelper.buildEquipmentSnapshot())
			end),
			true,
			"EquipmentRefresh"
		)
	end))
end

Cleanup:Add(
	GliderNetwork.packets.OpenGearShop.listen(function(CategoryName: string?)
		const ValidCategory: GameUi.Category? = if CategoryName == "Gliders"
				or CategoryName == "Sleds"
				or CategoryName == "Boosters"
			then CategoryName
			else nil
		GameUiHandle.openGearShop(ValidCategory)
	end),
	true
)

UiBootstrapHelper.watchStationPrompts(Cleanup)

const UtilityUiHandle = UtilityUi.mount(PlayerGui, {
	claimDailyReward = function(DayIndex: number): UtilityUi.Result
		const Ok, Result = pcall(GliderNetwork.queries.ClaimDailyReward.invoke, DayIndex)
		return if Ok and Result then Result else { ok = false, message = "Please try again." }
	end,
})
Cleanup:Add(UtilityUiHandle.destroy, true)

const function SyncDailyRewards()
	const Claimed = LocalPlayer:GetAttribute("DailyClaims")
	const LastClaimDay = LocalPlayer:GetAttribute("DailyLastClaimDay")
	UtilityUiHandle.setDailyRewards(
		if LocalPlayer:GetAttribute("PlayerDataReady") == true
				and type(Claimed) == "number"
				and type(LastClaimDay) == "number"
			then { claimed = Claimed, lastClaimDay = LastClaimDay }
			else nil
	)
end
for _, AttributeName: string in ipairs(DAILY_ATTRIBUTES) do
	Cleanup:Add(LocalPlayer:GetAttributeChangedSignal(AttributeName):Connect(SyncDailyRewards))
end
SyncDailyRewards()

const function SyncBoostExpiries()
	const RawLuck = LocalPlayer:GetAttribute("LuckBoostUntil")
	const RawEarnings = LocalPlayer:GetAttribute("EarningsBoostUntil")
	GameUiHandle.updateBoosts({
		luck = if type(RawLuck) == "number" then RawLuck else 0,
		earnings = if type(RawEarnings) == "number" then RawEarnings else 0,
	})
end
for _, AttributeName: string in ipairs(BOOST_ATTRIBUTES) do
	Cleanup:Add(LocalPlayer:GetAttributeChangedSignal(AttributeName):Connect(SyncBoostExpiries))
end
SyncBoostExpiries()

const SettingsHandle = PlayerSettings.mount(PlayerGui)
Cleanup:Add(SettingsHandle.destroy, true)
Cleanup:Add(RobuxShop.mount(PlayerGui), true)
Cleanup:Add(PremiumEggVisuals.mount(), true)
Cleanup:Add(InstantGrowth.mount(PlayerGui), true)

const MusicHandle = Music.mount()
Cleanup:Add(MusicHandle.destroy, true)

const NavigationGui = PlayerGui:FindFirstChild("GameUiNavigation") :: ScreenGui
const IndexButton = GameUi.navigationButton(
	NavigationGui:WaitForChild("Sidebar"),
	"Pet index",
	"Index",
	RusticAssets.BookIcon
)
IndexButton.Position = UDim2.fromOffset(0, 172)

const PetIndexHandle = PetIndex.mount(PlayerGui, IndexButton)
Cleanup:Add(PetIndexHandle.destroy, true)

const RunResultsHandle = RunResults.mount(PlayerGui)
Cleanup:Add(RunResultsHandle.destroy, true)

const InteractionHandle = RusticInteraction.mount(PlayerGui)
Cleanup:Add(InteractionHandle.destroy, true)

Cleanup:Add(IndexButton.Activated:Connect(PetIndexHandle.toggle))
UiBootstrapHelper.attachUnreadIndexBadge(IndexButton, Cleanup)

const function SyncRunDistance()
	const DistanceVec = LocalPlayer:GetAttribute("UiRunDistance")
	if typeof(DistanceVec) == "Vector2" then
		GameUiHandle.updateDistance(DistanceVec.X, DistanceVec.Y)
	else
		GameUiHandle.updateDistance(nil, nil)
	end
end
Cleanup:Add(LocalPlayer:GetAttributeChangedSignal("UiRunDistance"):Connect(SyncRunDistance))
SyncRunDistance()

const function SyncRunPhase()
	const Phase = LocalPlayer:GetAttribute("UiRunPhase")
	GameUiHandle.updateRunPhase(if type(Phase) == "string" then Phase else nil)
end
Cleanup:Add(LocalPlayer:GetAttributeChangedSignal("UiRunPhase"):Connect(SyncRunPhase))
SyncRunPhase()

StartupThread = nil
PlayerGui:SetAttribute("UiBootstrapReady", true)
