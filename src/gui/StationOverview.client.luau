--!strict
--!native
--!optimize 2

-- Services --
const GuiService = game:GetService("GuiService") :: GuiService
const MarketplaceService = game:GetService("MarketplaceService") :: MarketplaceService
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService
const TweenService = game:GetService("TweenService") :: TweenService
const UserInputService = game:GetService("UserInputService") :: UserInputService
const Workspace = game:GetService("Workspace") :: Workspace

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
const Charm = require(Packages:WaitForChild("Charm"))
const Janitor = require(Packages:WaitForChild("Janitor"))
const EggPetPools = require(EggsPetsCore.info.EggPetPools)
const EggsPetsNetwork = require(NetworkController:WaitForChild("EggsPetsNetwork"))
const StationOverviewWidgetsHelper = require(GuiObjects:WaitForChild("StationOverviewWidgetsHelper"))
const StationOverviewCurrencyHelper = require(GuiObjects:WaitForChild("StationOverviewCurrencyHelper"))
const StationOverviewRowsHelper = require(GuiObjects:WaitForChild("StationOverviewRowsHelper"))
const StationOverviewLayoutHelper = require(GuiObjects:WaitForChild("StationOverviewLayoutHelper"))
const StationOverviewHeaderHelper = require(GuiObjects:WaitForChild("StationOverviewHeaderHelper"))

-- Configs --
type OverviewRow = StationOverviewWidgetsHelper.OverviewRow
type OverviewCounts = StationOverviewHeaderHelper.OverviewCounts

-- Variables --
local DrawerRightInset, DrawerRevision, PollTimer = 126, 0, 0
local ActiveInventory: Instance? = nil
local IsRefreshQueued = false

-- Tables --
const Cleanup = Janitor.new()
const WatchedRecords = Cleanup:Add(Janitor.new())

script.Destroying:Connect(function()
	Cleanup:Destroy()
end)

const AtStationAtom = Charm.atom(LocalPlayer:GetAttribute("UiAtStation") == true)
const ActiveTabAtom = Charm.atom(nil :: string?)
const PurchasePendingAtom = Charm.atom(false)
const OverviewAtom = Charm.atom({ eggs = 0, pets = 0, capacity = nil, ready = false } :: OverviewCounts)

const Rows = {} :: { [Instance]: OverviewRow }
const Ui = StationOverviewWidgetsHelper.buildOverviewUi(PlayerGui, Cleanup)
const Currency = StationOverviewCurrencyHelper.mountCurrencyTrackers(Ui, Cleanup)
const HeaderController = StationOverviewHeaderHelper.createHeaderController(
	LocalPlayer, Ui, Cleanup, OverviewAtom, ActiveTabAtom, PurchasePendingAtom
)

-- Local Functions --
const function ToggleTab(RequestedTab: string?)
	const IsStationVisible = AtStationAtom()
	if RequestedTab and not IsStationVisible then
		return
	end

	DrawerRevision += 1
	const Token = DrawerRevision
	ActiveTabAtom(if ActiveTabAtom() == RequestedTab then nil else RequestedTab)

	const NextTab = ActiveTabAtom()
	if NextTab == "Eggs" and not PurchasePendingAtom() then
		HeaderController.RequestPrice()
	end
	for ListName: string, List: ScrollingFrame in pairs(Ui.Lists) do
		List.Visible = ListName == NextTab
	end

	if not IsStationVisible then
		Cleanup:Remove("DrawerTween")
		Cleanup:Remove("DrawerCompletion")
		Cleanup:Remove("HeaderTween")
		Ui.Drawer.Visible, Ui.Drawer.Position = false, UDim2.new(1, 500, 0.5, 0)
		if GuiService.SelectedObject and GuiService.SelectedObject:IsDescendantOf(Ui.Gui) then
			GuiService.SelectedObject = nil
		end
		return
	end

	const IsOpening = NextTab ~= nil
	if IsOpening then
		Ui.Drawer.Visible = true
		local EntranceIndex = 0
		for _, Row: OverviewRow in pairs(Rows) do
			if Row.kind == NextTab then
				Row.frame.Rotation = -1.5
				const Delay = math.min(EntranceIndex * 0.035, 0.21)
				const RowTween = TweenService:Create(Row.frame, TweenInfo.new(0.28, Enum.EasingStyle.Quint, Enum.EasingDirection.Out, 0, false, Delay), { Rotation = 0 })
				Row.owned:Add(RowTween, "Cancel", "Entrance")
				RowTween:Play()
				EntranceIndex += 1
			end
		end
		Ui.Header.Rotation = -2
		StationOverviewWidgetsHelper.playTween(Ui.Header, 0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out, { Rotation = 0 }, Cleanup, "HeaderTween")
	elseif GuiService.SelectedObject and GuiService.SelectedObject:IsDescendantOf(Ui.Drawer) then
		GuiService.SelectedObject = nil
	end

	const SlideStyle = if IsOpening then Enum.EasingStyle.Back else Enum.EasingStyle.Quint
	const SlideDir = if IsOpening then Enum.EasingDirection.Out else Enum.EasingDirection.In
	const GoalPos = { Position = UDim2.new(1, if IsOpening then -DrawerRightInset else 500, 0.5, 0) }
	const SlideTween = StationOverviewWidgetsHelper.playTween(Ui.Drawer, if IsOpening then 0.35 else 0.22, SlideStyle, SlideDir, GoalPos, Cleanup, "DrawerTween")
	Cleanup:Add(SlideTween.Completed:Connect(function(PlaybackState: Enum.PlaybackState)
		if PlaybackState == Enum.PlaybackState.Completed and Token == DrawerRevision and not ActiveTabAtom() then
			Ui.Drawer.Visible = false
		end
	end), "Disconnect", "DrawerCompletion")
end

local RefreshRows: () -> ()
RefreshRows = function()
	const EggCount, PetCount, Capacity, IsReady = StationOverviewRowsHelper.reconcileRows(
		Ui, Cleanup, Rows, ActiveInventory, LocalPlayer, RefreshRows
	)
	const Previous = OverviewAtom()
	if Previous.eggs ~= EggCount or Previous.pets ~= PetCount or Previous.capacity ~= Capacity or Previous.ready ~= IsReady then
		OverviewAtom({ eggs = EggCount, pets = PetCount, capacity = Capacity, ready = IsReady })
	end
end

const function QueueRefresh()
	if not IsRefreshQueued then
		IsRefreshQueued = true
		Cleanup:Add(task.defer(function()
			Cleanup:RemoveNoClean("InventoryRefresh")
			IsRefreshQueued = false
			RefreshRows()
		end), true, "InventoryRefresh")
	end
end

const function BindInventory()
	const Found = LocalPlayer:FindFirstChild("PetInventory")
	if Found == ActiveInventory then
		return
	end
	WatchedRecords:Cleanup()
	ActiveInventory = Found
	if Found then
		const function ObserveRecord(Record: Instance)
			WatchedRecords:Add(Record.AttributeChanged:Connect(QueueRefresh), "Disconnect", Record)
		end
		for _, ChildRecord: Instance in ipairs(Found:GetChildren()) do
			ObserveRecord(ChildRecord)
		end
		WatchedRecords:Add(Found.ChildAdded:Connect(function(Added: Instance)
			ObserveRecord(Added)
			QueueRefresh()
		end))
		WatchedRecords:Add(Found.ChildRemoved:Connect(function(Removed: Instance)
			WatchedRecords:Remove(Removed)
			QueueRefresh()
		end))
		WatchedRecords:Add(Found.AttributeChanged:Connect(QueueRefresh))
	end
	RefreshRows()
end

const function ResizeAll()
	DrawerRightInset = StationOverviewLayoutHelper.resizeOverview(Ui, Cleanup, Rows, DrawerRightInset, AtStationAtom(), ActiveTabAtom(), Currency.ResizeCurrency)
end

-- Functions --
-- ============================================================================
-- 1. SUBSCRIPTIONS, ACTIONS & HEARTBEAT LOOP
-- ============================================================================
Cleanup:Add(Charm.subscribe(ActiveTabAtom, HeaderController.UpdateHeader), true)
Cleanup:Add(Charm.subscribe(PurchasePendingAtom, HeaderController.UpdateHeader), true)
Cleanup:Add(Charm.subscribe(OverviewAtom, HeaderController.UpdateHeader), true)
Cleanup:Add(LocalPlayer:GetAttributeChangedSignal("GrowAllCredits"):Connect(HeaderController.UpdateHeader))
HeaderController.UpdateHeader()
HeaderController.RequestPrice()

const function RenderStationVisibility(IsVisible: boolean)
	Ui.Tabs.Visible = IsVisible
	if not Ui.Tabs.Visible then
		ToggleTab(nil)
	end
end
Cleanup:Add(Charm.subscribe(AtStationAtom, RenderStationVisibility), true)
Cleanup:Add(LocalPlayer:GetAttributeChangedSignal("UiAtStation"):Connect(function()
	AtStationAtom(LocalPlayer:GetAttribute("UiAtStation") == true)
end))
RenderStationVisibility(AtStationAtom())

Cleanup:Add(Ui.PetTab.Activated:Connect(function() ToggleTab("Pets") end))
Cleanup:Add(Ui.EggTab.Activated:Connect(function() ToggleTab("Eggs") end))
Cleanup:Add(Ui.Close.Activated:Connect(function() ToggleTab(nil) end))

Cleanup:Add(UserInputService.InputBegan:Connect(function(Input: InputObject, Processed: boolean)
	if not Processed and Input.KeyCode == Enum.KeyCode.ButtonL3 and not GuiService.MenuIsOpen and PlayerGui:GetAttribute("ControllerUiActive") ~= true then
		ToggleTab("Pets")
	end
end))

const ControllerBack = Instance.new("BindableEvent")
ControllerBack.Name, ControllerBack.Parent = "ControllerBack", Ui.Gui
Cleanup:Add(ControllerBack.Event:Connect(function() ToggleTab(nil) end))

Cleanup:Add(Ui.Grow.Activated:Connect(function()
	if not Ui.Grow.Active or LocalPlayer:GetAttribute("UiAtStation") ~= true then
		return
	end
	const RawCredits = LocalPlayer:GetAttribute("GrowAllCredits")
	if (if type(RawCredits) == "number" then RawCredits else 0) > 0 then
		EggsPetsNetwork.packets.PetInventoryAction.send({ action = "GrowAll" })
	elseif HeaderController.GetLivePrice() == nil then
		HeaderController.RequestPrice()
	else
		PurchasePendingAtom(true)
		const Ok, Failure = pcall(MarketplaceService.PromptProductPurchase, MarketplaceService, LocalPlayer, EggPetPools.growAllProductId)
		if not Ok then
			PurchasePendingAtom(false)
			warn(`[StationOverview] Purchase unavailable: {tostring(Failure)}`)
		end
	end
end))

Cleanup:Add(Ui.EquipBest.Activated:Connect(function()
	if Ui.EquipBest.Active and LocalPlayer:GetAttribute("UiAtStation") == true then
		EggsPetsNetwork.packets.PetInventoryAction.send({ action = "EquipBest" })
	end
end))

Cleanup:Add(MarketplaceService.PromptProductPurchaseFinished:Connect(function(UserId: number, ProductId: number)
	if UserId == LocalPlayer.UserId and ProductId == EggPetPools.growAllProductId then
		PurchasePendingAtom(false)
	end
end))

Cleanup:Add(Ui.Gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(ResizeAll))
Cleanup:Add(UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(ResizeAll))
Cleanup:Add(UserInputService:GetPropertyChangedSignal("TouchEnabled"):Connect(ResizeAll))
Cleanup:Add(Charm.subscribe(ActiveTabAtom, ResizeAll), true)

const function OnCameraChanged()
	Cleanup:Remove("ViewportCamera")
	if Workspace.CurrentCamera then
		Cleanup:Add(Workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(ResizeAll), "Disconnect", "ViewportCamera")
	end
	ResizeAll()
end
Cleanup:Add(Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(OnCameraChanged))
OnCameraChanged()

Cleanup:Add(RunService.Heartbeat:Connect(function(DeltaTime: number)
	PollTimer += DeltaTime
	if PollTimer >= 1 then
		PollTimer = 0
		BindInventory()
		RefreshRows()
	end
end))

Cleanup:Add(LocalPlayer.ChildAdded:Connect(BindInventory))
Cleanup:Add(LocalPlayer.ChildRemoved:Connect(BindInventory))
Cleanup:Add(LocalPlayer:GetAttributeChangedSignal("PlayerDataReady"):Connect(function()
	Currency.RefreshCash()
	Currency.RefreshLuck()
	RefreshRows()
end))

BindInventory()
Currency.RefreshCash()
Currency.RefreshLuck()
