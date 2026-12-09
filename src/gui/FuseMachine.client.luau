--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const UserInputService = game:GetService("UserInputService") :: UserInputService

-- Static References --
const LocalPlayer = Players.LocalPlayer
const PlayerGui = LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui
const Packages = ReplicatedStorage:WaitForChild("Packages") :: Folder
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const Utilities = Shared:WaitForChild("Utilities") :: Folder
const EggsPetsCore = Utilities:WaitForChild("EggsPets") :: Folder
const NetworkController = Utilities:WaitForChild("Network"):WaitForChild("Controller") :: Folder
const GuiObjects = script.Parent:WaitForChild("Objects") :: Folder

-- Libraries --
const Janitor = require(Packages:WaitForChild("Janitor"))
const EggsPetsNetwork = require(NetworkController:WaitForChild("EggsPetsNetwork"))
const EggOddsDisclosure = require(EggsPetsCore:WaitForChild("info"):WaitForChild("EggOddsDisclosure"))
const EggPetPools = require(EggsPetsCore.info.EggPetPools)
const FuseMachineWidgetsHelper = require(GuiObjects:WaitForChild("FuseMachineWidgetsHelper"))
const FuseMachineLayoutHelper = require(GuiObjects:WaitForChild("FuseMachineLayoutHelper"))
const FuseMachinePickerHelper = require(GuiObjects:WaitForChild("FuseMachinePickerHelper"))
const FuseMachinePromptsHelper = require(GuiObjects:WaitForChild("FuseMachinePromptsHelper"))
const FuseMachineStateHelper = require(GuiObjects:WaitForChild("FuseMachineStateHelper"))
const FuseMachineInventoryHelper = require(GuiObjects:WaitForChild("FuseMachineInventoryHelper"))

-- Configs --
const MAJOR_MENUS = FuseMachineWidgetsHelper.MAJOR_MENUS

-- Variables --
local IsStopped, IsBusy, IsSelling, IsInventoryRefreshQueued = false, false, false, false
local PickerSlot: number? = nil
local RevealedCount = 0
local OddsSpecies: string? = nil
local OddsDisclosureText = ""

-- Tables --
const Cleanup = Janitor.new()
const CardsCleanup = Cleanup:Add(Janitor.new())
Cleanup:Add(function() IsStopped = true end, true)
script.Destroying:Connect(function() Cleanup:Destroy() end)

const SelectedIds = {} :: { [number]: string? }
const Ui = FuseMachineWidgetsHelper.buildFuseWindowUi(PlayerGui, Cleanup)
const LayoutController = FuseMachineLayoutHelper.createResizeController(Ui, function(): boolean
	return IsSelling
end)

local GetActiveInventory: () -> Instance = function()
	return LocalPlayer:WaitForChild("PetInventory")
end

-- Local Functions --
const function GetChosenSpecies(): string?
	return FuseMachineStateHelper.getChosenSpecies(GetActiveInventory(), SelectedIds)
end

const function IsFusionBlocked(): boolean
	return FuseMachineStateHelper.isFusionBlocked(LocalPlayer, GetActiveInventory(), SelectedIds)
end

const function DismissMajorMenus()
	for MenuName: string in pairs(MAJOR_MENUS) do
		const Screen = PlayerGui:FindFirstChild(MenuName)
		if Screen and Screen:IsA("ScreenGui") then
			Screen.Enabled = false
		end
	end
end

const function RefreshFusionState()
	RevealedCount, OddsSpecies, OddsDisclosureText = FuseMachineStateHelper.refreshState({
		player = LocalPlayer, ui = Ui, cleanup = Cleanup, selectedIds = SelectedIds,
		activeInventory = GetActiveInventory(), isSelling = IsSelling, isBusy = IsBusy,
		pickerSlot = PickerSlot, revealedCount = RevealedCount, oddsSpecies = OddsSpecies,
		oddsDisclosureText = OddsDisclosureText, resize = LayoutController.Resize,
	})
end

const function RefreshPickerCards()
	FuseMachinePickerHelper.populatePicker(
		Ui, CardsCleanup, GetActiveInventory(), SelectedIds, IsSelling, GetChosenSpecies(),
		LayoutController.ClearPickerLayout, LayoutController.Resize,
		function(Record: Instance, PetId: string)
			if IsSelling then
				if not IsBusy and Record.Parent and Record:GetAttribute("Active") ~= true then
					SelectedIds[1], Ui.Message.Text = PetId, ""
					RefreshFusionState()
					RefreshPickerCards()
				end
				return
			end
			if IsBusy or not PickerSlot or not Record.Parent then
				return
			end
			SelectedIds[PickerSlot], Ui.Message.Text, PickerSlot = PetId, "", nil
			Ui.Picker.Visible, Ui.Fusion.Visible = false, true
			RefreshFusionState()
		end
	)
end

const function HideModal()
	Ui.Gui.Enabled, Ui.Picker.Visible, Ui.Fusion.Visible, Ui.OddsPanel.Visible, PickerSlot = false, false, true, false, nil
	CardsCleanup:Cleanup()
end

const function CloseOdds()
	Ui.OddsPanel.Visible, Ui.Fusion.Visible, Ui.Heading.Text = false, true, "Fuse Machine"
	RefreshFusionState()
end

const function NavigateBack()
	if Ui.OddsPanel.Visible then
		CloseOdds()
	elseif Ui.Picker.Visible and not IsSelling then
		PickerSlot, Ui.Picker.Visible, Ui.Fusion.Visible, Ui.Message.Text = nil, false, true, ""
		RefreshFusionState()
	else
		HideModal()
	end
end

const function RequestFusion()
	if IsBusy or IsSelling or Ui.OddsPanel.Visible or Ui.Gui:GetAttribute("SelectedCount") ~= 3 or IsFusionBlocked() then
		return
	end
	IsBusy, Ui.Message.Text = true, "Three selected pets will become one egg."
	RefreshFusionState()
	const FirstId = SelectedIds[1]
	const SecondId = SelectedIds[2]
	const ThirdId = SelectedIds[3]
	if FirstId and SecondId and ThirdId then
		EggsPetsNetwork.packets.FuseMachineRequest.send({ FirstId, SecondId, ThirdId })
	end
end

-- Functions --
-- ============================================================================
-- 1. SLOT, REMOTE & INVENTORY EVENT BINDINGS
-- ============================================================================
for SlotIdx, Slot in ipairs(Ui.Slots) do
	Cleanup:Add(Slot.frame.Activated:Connect(function()
		if IsBusy then
			return
		end
		PickerSlot, Ui.Picker.Visible, Ui.Fusion.Visible = SlotIdx, true, false
		Ui.Message.Text, Ui.Message.Visible, Ui.Hint.Visible = "", false, true
		const Matching = GetChosenSpecies()
		Ui.Hint.Text = if Matching then "Choose another " .. EggPetPools.displayName(Matching) else "Select a pet to fuse"
		RefreshPickerCards()
		Ui.List.CanvasPosition = Vector2.zero
	end))
	Cleanup:Add(Slot.remove.Activated:Connect(function()
		if not IsBusy then
			Ui.Message.Text, SelectedIds[SlotIdx] = "", nil
			RefreshFusionState()
		end
	end))
end

const ControllerBack = Cleanup:Add(Instance.new("BindableEvent")) :: BindableEvent
ControllerBack.Name, ControllerBack.Parent = "ControllerBack", Ui.Gui
Cleanup:Add(ControllerBack.Event:Connect(NavigateBack))
Cleanup:Add(Ui.Back.Activated:Connect(NavigateBack))
Cleanup:Add(Ui.Close.Activated:Connect(function()
	if Ui.OddsPanel.Visible then
		CloseOdds()
	else
		HideModal()
	end
end))
Cleanup:Add(Ui.OddsClose.Activated:Connect(CloseOdds))

Cleanup:Add(Ui.OddsButton.Activated:Connect(function()
	const Species = GetChosenSpecies()
	if IsSelling or IsBusy or not Species then
		return
	end
	if OddsSpecies ~= Species or OddsDisclosureText == "" then
		OddsSpecies, OddsDisclosureText = Species, EggOddsDisclosure.fusion(Species)
	end
	Ui.OddsText.Text, Ui.OddsScroll.CanvasPosition = OddsDisclosureText, Vector2.zero
	Ui.OddsPanel.Visible, Ui.Fusion.Visible, Ui.Hint.Visible, Ui.Message.Visible = true, false, false, false
	Ui.Heading.Text = "Fusion odds"
end))

Cleanup:Add(Ui.SellButton.Activated:Connect(function()
	const TargetPetId = SelectedIds[1]
	if not IsBusy and IsSelling and TargetPetId then
		IsBusy = true
		RefreshFusionState()
		EggsPetsNetwork.packets.SellPetsRequest.send(TargetPetId)
	end
end))
Cleanup:Add(Ui.FuseButton.Activated:Connect(RequestFusion))
Cleanup:Add(Ui.Output.Activated:Connect(RequestFusion))

Cleanup:Add(EggsPetsNetwork.packets.FuseMachineOpen.listen(function()
	Ui.OddsPanel.Visible, IsSelling, Ui.SellButton.Visible, IsBusy = false, false, false, false
	Ui.Grid.CellSize, Ui.Heading.Text, Ui.Back.Label.Text = UDim2.fromOffset(160, 196), "Fuse Machine", "Back"
	Ui.Gui:SetAttribute("Mode", "Fuse")
	table.clear(SelectedIds)
	PickerSlot, Ui.Picker.Visible, Ui.Fusion.Visible = nil, false, true
	CardsCleanup:Cleanup()
	DismissMajorMenus()
	Ui.Gui.Enabled, Ui.Message.Text = true, ""
	RefreshFusionState()
end), true)

Cleanup:Add(EggsPetsNetwork.packets.FuseMachineResult.listen(function(Payload: EggsPetsNetwork.FuseMachineResultPayload)
	if IsSelling then
		return
	end
	IsBusy = false
	Ui.Message.Text = if type(Payload.message) == "string" then Payload.message else "Please try again."
	Ui.Gui:SetAttribute("LastRequestSucceeded", Payload.ok == true)
	Ui.Gui:SetAttribute("LastEggId", Payload.eggId)
	if Payload.ok then
		table.clear(SelectedIds)
		HideModal()
	end
	RefreshFusionState()
end), true)

Cleanup:Add(EggsPetsNetwork.packets.SellPetsOpen.listen(function()
	if LocalPlayer:GetAttribute("OnboardingStage") ~= "Complete" then
		return
	end
	Ui.OddsPanel.Visible, IsSelling, IsBusy, PickerSlot = false, true, false, nil
	table.clear(SelectedIds)
	Ui.Grid.CellSize = UDim2.fromOffset(160, 220)
	DismissMajorMenus()
	Ui.Heading.Text, Ui.Back.Label.Text = "Sell Pets", "Close"
	Ui.Gui:SetAttribute("Mode", "Sell")
	Ui.Gui.Enabled, Ui.Picker.Visible, Ui.Fusion.Visible, Ui.SellButton.Visible, Ui.Message.Text = true, true, false, true, ""
	RefreshFusionState()
	RefreshPickerCards()
	Ui.List.CanvasPosition = Vector2.zero
end), true)

Cleanup:Add(EggsPetsNetwork.packets.SellPetsResult.listen(function(Payload: EggsPetsNetwork.SellPetsResultPayload)
	if not IsSelling then
		return
	end
	IsBusy = false
	Ui.Message.Text = if type(Payload.message) == "string" then Payload.message else "Please try again."
	Ui.Gui:SetAttribute("LastRequestSucceeded", Payload.ok == true)
	if Payload.ok then
		table.clear(SelectedIds)
	end
	RefreshFusionState()
	if Ui.Gui.Enabled then
		RefreshPickerCards()
	end
end), true)

const function QueueInventoryChanged()
	if IsInventoryRefreshQueued or not Ui.Gui.Enabled then
		return
	end
	IsInventoryRefreshQueued = true
	Cleanup:Add(task.defer(function()
		IsInventoryRefreshQueued = false
		if not IsStopped and Ui.Gui.Enabled then
			RefreshFusionState()
			if PickerSlot or IsSelling then
				RefreshPickerCards()
			end
		end
	end), true, "InventoryRefresh")
end

GetActiveInventory = FuseMachineInventoryHelper.bindWatchers(
	LocalPlayer, PlayerGui, Cleanup, CardsCleanup, SelectedIds, MAJOR_MENUS, QueueInventoryChanged, HideModal
)

Cleanup:Add(LocalPlayer:GetAttributeChangedSignal("UiAtStation"):Connect(function()
	if LocalPlayer:GetAttribute("UiAtStation") ~= true then
		HideModal()
	end
end))
Cleanup:Add(LocalPlayer.CharacterRemoving:Connect(HideModal))
Cleanup:Add(UserInputService.InputBegan:Connect(function(Input: InputObject, Processed: boolean)
	if not Processed and Ui.Gui.Enabled and Input.KeyCode == Enum.KeyCode.Escape then
		NavigateBack()
	end
end))

Cleanup:Add(Ui.Overlay:GetPropertyChangedSignal("AbsoluteSize"):Connect(LayoutController.Resize))
Cleanup:Add(UserInputService:GetPropertyChangedSignal("TouchEnabled"):Connect(LayoutController.Resize))
LayoutController.Resize()
RefreshFusionState()

FuseMachinePromptsHelper.mountWorldPrompts(LocalPlayer, PlayerGui, Ui.Gui, Cleanup)
