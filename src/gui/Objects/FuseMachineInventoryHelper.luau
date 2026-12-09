--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Libraries --
const Janitor = require(ReplicatedStorage:WaitForChild("Packages"):WaitForChild("Janitor"))

-- Configs --
const RECORD_ATTRIBUTES = table.freeze({
	"Active", "IncomePerSecond", "HatchReadyAt", "PetName", "Mutation", "WeightKg", "RewardOrigin",
})

-- Tables --
const FuseMachineInventoryHelper = {}

-- Functions --
-- ============================================================================
-- 1. INVENTORY & MAJOR-MENU WATCHERS
-- ============================================================================

--[=[
	Binds PetInventory child/attribute watchers and major-menu auto-close listeners for FuseMachineGui.
	@return Getter returning the currently bound PetInventory Instance.
]=]
function FuseMachineInventoryHelper.bindWatchers(
	player: Player,
	playerGui: PlayerGui,
	cleanup: any,
	cardsCleanup: any,
	selectedIds: { [number]: string? },
	majorMenus: { [string]: boolean },
	onInventoryChanged: () -> (),
	onHideModal: () -> ()
): () -> Instance
	const InventoryCleanup = cleanup:Add(Janitor.new())
	local ActiveInventory: Instance = player:WaitForChild("PetInventory")

	const function WatchInventoryRecord(Record: Instance)
		if Record.Parent ~= ActiveInventory then
			return
		end
		const Owned = Janitor.new()
		InventoryCleanup:Add(Owned, "Destroy", Record)
		for _, AttrName: string in ipairs(RECORD_ATTRIBUTES) do
			Owned:Add(Record:GetAttributeChangedSignal(AttrName):Connect(onInventoryChanged))
		end
		const function SyncReadyDeadline()
			Owned:Remove("Ready")
			const RawReadyAt = Record:GetAttribute("HatchReadyAt")
			const Remaining = (if type(RawReadyAt) == "number" then RawReadyAt else 0) - Workspace:GetServerTimeNow()
			if Remaining > 0 then
				Owned:Add(task.delay(Remaining + 0.01, onInventoryChanged), true, "Ready")
			end
		end
		Owned:Add(Record:GetAttributeChangedSignal("HatchReadyAt"):Connect(SyncReadyDeadline))
		SyncReadyDeadline()
	end

	const function BindInventoryFolder(NextInventory: Instance)
		InventoryCleanup:Cleanup()
		ActiveInventory = NextInventory
		table.clear(selectedIds)
		cardsCleanup:Cleanup()
		InventoryCleanup:Add(NextInventory.ChildAdded:Connect(function(Added: Instance)
			WatchInventoryRecord(Added)
			onInventoryChanged()
		end))
		InventoryCleanup:Add(NextInventory.ChildRemoved:Connect(function(Removed: Instance)
			InventoryCleanup:Remove(Removed)
			onInventoryChanged()
		end))
		for _, ChildRecord: Instance in ipairs(NextInventory:GetChildren()) do
			WatchInventoryRecord(ChildRecord)
		end
		onInventoryChanged()
	end

	cleanup:Add(player.ChildAdded:Connect(function(Child: Instance)
		if Child.Name == "PetInventory" then
			BindInventoryFolder(Child)
		end
	end))
	cleanup:Add(player.ChildRemoved:Connect(function(Child: Instance)
		if Child == ActiveInventory then
			InventoryCleanup:Cleanup()
			table.clear(selectedIds)
			onHideModal()
		end
	end))
	BindInventoryFolder(ActiveInventory)

	cleanup:Add(player:GetAttributeChangedSignal("PaidRandomAllowed"):Connect(onInventoryChanged))

	const function WatchMajorMenu(Candidate: Instance)
		if Candidate:IsA("ScreenGui") and majorMenus[Candidate.Name] then
			cleanup:Add(Candidate:GetPropertyChangedSignal("Enabled"):Connect(function()
				if Candidate.Enabled then
					onHideModal()
				end
			end), "Disconnect", Candidate)
		end
	end
	cleanup:Add(playerGui.ChildAdded:Connect(WatchMajorMenu))
	cleanup:Add(playerGui.ChildRemoved:Connect(function(Removed: Instance)
		if majorMenus[Removed.Name] then
			cleanup:Remove(Removed)
		end
	end))
	for _, ChildScreen: Instance in ipairs(playerGui:GetChildren()) do
		WatchMajorMenu(ChildScreen)
	end

	return function(): Instance
		return ActiveInventory
	end
end

return FuseMachineInventoryHelper
