--!strict
--!native
--!optimize 2

-- Services --
const GamepadService = game:GetService("GamepadService") :: GamepadService
const GuiService = game:GetService("GuiService") :: GuiService
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService
const UserInputService = game:GetService("UserInputService") :: UserInputService

-- Static References --
const LocalPlayer = Players.LocalPlayer
const PlayerGui = LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui
const PlayerScripts = LocalPlayer:WaitForChild("PlayerScripts") :: PlayerScripts
const ClientEggsPetsController = PlayerScripts:WaitForChild("Client"):WaitForChild("Objects"):WaitForChild("EggsPets"):WaitForChild("Controller") :: Folder
const Packages = ReplicatedStorage:WaitForChild("Packages") :: Folder
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const Utilities = Shared:WaitForChild("Utilities") :: Folder
const GuiObjects = script.Parent:WaitForChild("Objects") :: Folder

-- Libraries --
const Janitor = require(Packages:WaitForChild("Janitor"))
const SystemsConfigs = require(Shared:WaitForChild("SystemsConfigs"))
const GliderNetwork = require(Utilities:WaitForChild("Network"):WaitForChild("Controller"):WaitForChild("GliderNetwork"))
const EggsPetsNetwork = require(Utilities:WaitForChild("Network"):WaitForChild("Controller"):WaitForChild("EggsPetsNetwork"))
const RewardHandoff = require(Utilities:WaitForChild("UI"):WaitForChild("Controller"):WaitForChild("RewardHandoff"))
const EggPets = require(ClientEggsPetsController:WaitForChild("EggPets"))
const PetInventoryViewHelper = require(GuiObjects:WaitForChild("PetInventoryViewHelper"))
const PetInventoryStateHelper = require(GuiObjects:WaitForChild("PetInventoryStateHelper"))

-- Configs --
type PetCard = PetInventoryViewHelper.PetCard

const PREMIUM_ICON = SystemsConfigs.Monetization.premiumIcon
const NUMBER_KEYS = table.freeze({
	Enum.KeyCode.One, Enum.KeyCode.Two, Enum.KeyCode.Three, Enum.KeyCode.Four, Enum.KeyCode.Five,
	Enum.KeyCode.Six, Enum.KeyCode.Seven, Enum.KeyCode.Eight, Enum.KeyCode.Nine,
})
const PREMIUM_ATTRIBUTES = table.freeze({ "PremiumEggs", "EarnedPremiumEggs", "PlayerDataReady", "PaidRandomAllowed" })

-- Variables --
local IsStopped, IsPremiumBusy, IsInventoryDirty = false, false, true
local WarningUntil, Elapsed = 0, 0
local InventoryFolder: Instance? = nil
local PreviousPremiumStock: number? = nil

-- Tables --
const Cleanup = Janitor.new()
const InventoryOwner = Cleanup:Add(Janitor.new())
const Cards = {} :: { [string]: PetCard }
const OrderedButtons = {} :: { TextButton }
local InventoryRecords = {} :: { Instance }

const Ui = PetInventoryViewHelper.createHotbarUi(PlayerGui, Cleanup, PREMIUM_ICON)

Cleanup:Add(function()
	IsStopped = true
	if GuiService.SelectedObject and GuiService.SelectedObject:IsDescendantOf(Ui.Gui) then
		GuiService.SelectedObject = nil
	end
end, true)

script.Destroying:Connect(function()
	Cleanup:Destroy()
end)

-- Local Functions --
const function SyncBarLayout()
	PetInventoryViewHelper.layoutBar(Ui)
end

const function GetSelectedPetId(): string?
	const Inventory = LocalPlayer:FindFirstChild("PetInventory")
	const RawId = if Inventory then Inventory:GetAttribute("SelectedPetId") else nil
	return if type(RawId) == "string" then RawId else nil
end

const function IsInputBlocked(): boolean
	return IsStopped
		or LocalPlayer:GetAttribute("UiAtStation") ~= true
		or GuiService.MenuIsOpen
		or UserInputService:GetFocusedTextBox() ~= nil
		or PlayerGui:GetAttribute("ControllerUiActive") == true
end

const function WarnPlayer(Message: string)
	if IsStopped or LocalPlayer:GetAttribute("UiAtStation") ~= true then
		return
	end
	Ui.Warning.Text = if Message == "Your station is full. Upgrade your pen to place more pets."
		then "Station is full, upgrade pen to place more pets!"
		else Message
	Ui.Warning.Visible, WarningUntil = true, os.clock() + 3
end

const function GetSortedInventory(Inventory: Instance?): { Instance }
	if Inventory ~= InventoryFolder then
		InventoryOwner:Cleanup()
		InventoryFolder, IsInventoryDirty = Inventory, true
		if Inventory then
			const function Invalidate()
				IsInventoryDirty = true
			end
			InventoryOwner:Add(Inventory.ChildAdded:Connect(Invalidate))
			InventoryOwner:Add(Inventory.ChildRemoved:Connect(Invalidate))
		end
	end
	if IsInventoryDirty then
		InventoryRecords = if Inventory then Inventory:GetChildren() else {}
		table.sort(InventoryRecords, function(First: Instance, Second: Instance): boolean
			return (tonumber(First.Name) or 0) < (tonumber(Second.Name) or 0)
		end)
		IsInventoryDirty = false
	end
	return InventoryRecords
end

const function ClaimPremiumEgg()
	if IsPremiumBusy or IsInputBlocked() or PetInventoryStateHelper.getAvailablePremiumCount(LocalPlayer) <= 0 then
		return
	end
	if LocalPlayer:GetAttribute("NestCaptureState") == "Carrying" then
		WarnPlayer("Place your egg before placing another egg.")
		return
	end

	IsPremiumBusy = true
	const Ok, Result = pcall(GliderNetwork.queries.ClaimPremiumEgg.invoke, nil)
	IsPremiumBusy = false
	if IsStopped then
		return
	end
	if not Ok or not Result or not Result.ok then
		WarnPlayer(
			if Ok and Result and type(Result.message) == "string"
				then Result.message
				else "Your Premium Egg could not be placed. Try again."
		)
	elseif UserInputService.PreferredInput == Enum.PreferredInput.Gamepad then
		GamepadService:DisableGamepadCursor()
	end
end

const function ActivatePetCard(PetId: string, Button: TextButton)
	if IsInputBlocked() then
		return
	end
	if LocalPlayer:GetAttribute("NestCaptureState") == "Carrying" then
		WarnPlayer("Place your egg before picking up a pet.")
		return
	end
	EggsPetsNetwork.packets.PetInventoryAction.send({
		action = "Select",
		id = if GetSelectedPetId() == PetId then nil else PetId,
	})
	if UserInputService.PreferredInput == Enum.PreferredInput.Gamepad then
		GamepadService:DisableGamepadCursor()
	end
	if GuiService.SelectedObject == Button then
		GuiService.SelectedObject = nil
	end
end

const function RefreshHotbar()
	if not IsStopped then
		const Sorted = GetSortedInventory(LocalPlayer:FindFirstChild("PetInventory"))
		PetInventoryStateHelper.refreshHotbar(
			LocalPlayer, PlayerGui, Ui, Cards, OrderedButtons, Sorted, GetSelectedPetId(), WarningUntil, EggPets.inventoryReady, ActivatePetCard
		)
	end
end

const function PlaceAtPosition(Position: Vector2, Processed: boolean)
	PetInventoryViewHelper.placeAtScreenPoint(LocalPlayer, PlayerGui, GetSelectedPetId(), Position, Processed, IsStopped)
end

-- Functions --
-- ============================================================================
-- 1. EVENT BINDINGS & POLLING LOOP
-- ============================================================================
Cleanup:Add(Ui.Gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(SyncBarLayout))
Cleanup:Add(UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(SyncBarLayout))
Cleanup:Add(UserInputService:GetPropertyChangedSignal("TouchEnabled"):Connect(SyncBarLayout))
SyncBarLayout()

Cleanup:Add(Ui.PremiumButton.Activated:Connect(ClaimPremiumEgg))
Cleanup:Add(EggsPetsNetwork.packets.PetInventoryWarning.listen(function(Message: string)
	if type(Message) == "string" then
		WarnPlayer(Message)
	end
end), true)

Cleanup:Add(UserInputService.InputBegan:Connect(function(Input: InputObject, Processed: boolean)
	if Processed or IsInputBlocked() then
		return
	end
	if Input.KeyCode == Enum.KeyCode.ButtonB then
		if GamepadService.GamepadCursorEnabled then
			return
		end
		if GuiService.SelectedObject and GuiService.SelectedObject:IsDescendantOf(Ui.Gui) then
			GuiService.SelectedObject = nil
		elseif GetSelectedPetId() then
			EggsPetsNetwork.packets.PetInventoryAction.send({ action = "Select" })
		end
		return
	end
	if Input.KeyCode == Enum.KeyCode.ButtonR2 and not GamepadService.GamepadCursorEnabled and GetSelectedPetId() ~= nil then
		if LocalPlayer:GetAttribute("NestCaptureState") ~= "Carrying" then
			EggsPetsNetwork.packets.PetInventoryAction.send({ action = "Place" })
		end
		return
	end
	if Input.UserInputType == Enum.UserInputType.MouseButton1 then
		PlaceAtPosition(Vector2.new(Input.Position.X, Input.Position.Y), Processed)
		return
	end
	if not Ui.Bar.Visible or GamepadService.GamepadCursorEnabled then
		return
	end

	const SlotIndex = table.find(NUMBER_KEYS, Input.KeyCode)
	const TargetButton = if SlotIndex then OrderedButtons[SlotIndex] else nil
	if TargetButton == Ui.PremiumButton then
		ClaimPremiumEgg()
	elseif TargetButton then
		const PetId = TargetButton.Name:sub(5)
		if LocalPlayer:GetAttribute("NestCaptureState") == "Carrying" then
			WarnPlayer("Place your egg before picking up a pet.")
		else
			EggsPetsNetwork.packets.PetInventoryAction.send({
				action = "Select",
				id = if GetSelectedPetId() == PetId then nil else PetId,
			})
		end
	end
end))

Cleanup:Add(UserInputService.TouchTapInWorld:Connect(PlaceAtPosition))

const function OnPremiumStockChanged()
	const HasCounts = LocalPlayer:GetAttribute("PlayerDataReady") == true
		and type(LocalPlayer:GetAttribute("PremiumEggs")) == "number"
		and type(LocalPlayer:GetAttribute("EarnedPremiumEggs")) == "number"
	const CurrentTotal = if HasCounts then PetInventoryStateHelper.computePremiumStock(LocalPlayer, true) else nil
	const Previous = PreviousPremiumStock
	PreviousPremiumStock = CurrentTotal
	RefreshHotbar()
	if CurrentTotal and Previous and CurrentTotal > Previous then
		Ui.List.CanvasPosition = Vector2.zero
		if Ui.Bar.Visible and Ui.PremiumButton.Visible then
			RewardHandoff.play("premiumEgg", CurrentTotal - Previous, Cleanup, function() end)
		end
	end
end

for _, AttributeName: string in ipairs(PREMIUM_ATTRIBUTES) do
	Cleanup:Add(LocalPlayer:GetAttributeChangedSignal(AttributeName):Connect(OnPremiumStockChanged))
end
OnPremiumStockChanged()

Cleanup:Add(PlayerGui:GetAttributeChangedSignal("ControllerUiActive"):Connect(RefreshHotbar))
Cleanup:Add(LocalPlayer:GetAttributeChangedSignal("UiAtStation"):Connect(function()
	if IsStopped then
		return
	end
	if LocalPlayer:GetAttribute("UiAtStation") ~= true then
		WarningUntil = 0
		if GuiService.SelectedObject and GuiService.SelectedObject:IsDescendantOf(Ui.Gui) then
			GuiService.SelectedObject = nil
		end
	end
	RefreshHotbar()
end))

Cleanup:Add(RunService.Heartbeat:Connect(function(DeltaTime: number)
	Elapsed += DeltaTime
	if Elapsed >= 0.1 then
		Elapsed = 0
		RefreshHotbar()
	end
end))
