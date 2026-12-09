--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const UserInputService = game:GetService("UserInputService") :: UserInputService

-- Static References --
const Packages = ReplicatedStorage:WaitForChild("Packages") :: Folder
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const Utilities = Shared:WaitForChild("Utilities") :: Folder

-- Libraries --
const Charm = require(Packages:WaitForChild("Charm"))
const Janitor = require(Packages:WaitForChild("Janitor"))
const EggPetPools = require(Utilities:WaitForChild("EggsPets"):WaitForChild("info"):WaitForChild("EggPetPools"))
const EggPetIncomeHelper = require(Utilities:WaitForChild("EggsPets"):WaitForChild("Rewards"):WaitForChild("EggPetIncomeHelper"))
const EggsPetsNetwork = require(Utilities:WaitForChild("Network"):WaitForChild("Controller"):WaitForChild("EggsPetsNetwork"))
const UiAssets = require(script.Parent:WaitForChild("UiAssets"))
const PetIndexLayoutHelper = require(script.Parent:WaitForChild("PetIndexLayoutHelper"))
const PetIndexPreviewHelper = require(script.Parent:WaitForChild("PetIndexPreviewHelper"))
const PetIndexUnlockHelper = require(script.Parent:WaitForChild("PetIndexUnlockHelper"))

-- Configs --
type IndexTree = PetIndexLayoutHelper.IndexTree

export type PetIndexController = {
	destroy: () -> (),
	refresh: () -> (),
	toggle: () -> (),
}

const TREE_PATHS = table.freeze({
	root = { "IndexFrame" },
	list = { "IndexFrame", "PetList" },
	preview = { "IndexFrame", "SelectedPetPreview" },
	previewImage = { "IndexFrame", "SelectedPetPreview", "PetImage" },
	previewName = { "IndexFrame", "SelectedPetPreview", "PetName" },
	previewRarity = { "IndexFrame", "SelectedPetPreview", "Rarity" },
	previewZone = { "IndexFrame", "SelectedPetPreview", "ZoneText" },
	footer = { "IndexFrame", "Footer" },
	close = { "IndexFrame", "CloseButton" },
	rewardPanel = { "IndexFrame", "ZoneReward" },
	rewardTitle = { "IndexFrame", "ZoneReward", "ZoneRewardTitle" },
	rewardText = { "IndexFrame", "ZoneReward", "ZoneRewardText" },
})

-- Tables --
const PetIndex = {}

-- Local Functions --
const function FirstTrailGuideZone(Discoveries: { [string]: boolean }): number?
	for ZoneIndex in ipairs(EggPetPools.pools) do
		const Found, Total = EggPetIncomeHelper.zoneProgress(Discoveries, ZoneIndex)
		if Total > 0 and Found == Total then
			return ZoneIndex
		end
	end
	return nil
end

-- Functions --

-- ============================================================================
-- 1. PET INDEX CONTROLLER MOUNT
-- ============================================================================

--[=[
	Mounts the PetIndexGui discovery catalog, zone trail equip rewards, and responsive layout bindings.
	@param playerGui Target PlayerGui container.
	@param indexButton HUD Index GuiButton for trail unlock flyover targeting.
	@return PetIndexController with destroy, refresh, and toggle callbacks.
]=]
function PetIndex.mount(playerGui: PlayerGui, indexButton: GuiButton): PetIndexController
	const LocalPlayer = Players.LocalPlayer
	const Gui, RawTree = UiAssets.waitForTree(playerGui, "PetIndexGui", TREE_PATHS :: any)
	Gui:SetAttribute("MenuScale", 0.8)

	const Tree: IndexTree = {
		Root = RawTree.root :: Frame,
		List = RawTree.list :: ScrollingFrame,
		Preview = RawTree.preview :: Frame,
		PreviewImage = RawTree.previewImage :: ImageLabel,
		PreviewName = RawTree.previewName :: TextLabel,
		PreviewRarity = RawTree.previewRarity :: TextLabel,
		PreviewZone = RawTree.previewZone :: TextLabel,
		Footer = RawTree.footer :: TextLabel,
		Close = RawTree.close :: GuiButton,
		RewardPanel = RawTree.rewardPanel :: Frame,
		RewardTitle = RawTree.rewardTitle :: TextLabel,
		RewardText = RawTree.rewardText :: TextLabel,
	}

	const Cleanup, InventoryCleanup, GuideCleanup = Janitor.new(), Janitor.new(), Janitor.new()
	Cleanup:Add(InventoryCleanup, "Destroy")
	Cleanup:Add(GuideCleanup, "Destroy")

	const Controls = PetIndexLayoutHelper.buildRewardControls(Tree.RewardPanel, Tree.RewardText, Cleanup)
	const DiscoveredAtom = Charm.atom({} :: { [string]: boolean })
	const SelectedAtom = Charm.atom(EggPetPools.pools[1][1][1])
	local IsDestroyed, IsCondensedReward = false, false
	local GuideZone: number? = nil

	Tree.PreviewImage.ScaleType, Tree.PreviewImage.AnchorPoint = Enum.ScaleType.Fit, Vector2.new(0.5, 0.5)
	Tree.PreviewImage.Size, Tree.PreviewImage.Position = UDim2.fromOffset(207, 190), UDim2.fromOffset(109, 93)
	Tree.PreviewName.TextColor3, Tree.PreviewName.TextStrokeColor3 = Color3.fromRGB(255, 241, 211), Color3.new(0, 0, 0)
	Tree.PreviewName.TextStrokeTransparency, Tree.PreviewZone.TextColor3 = 0, Color3.new(1, 1, 1)

	const ListLayout = Instance.new("UIListLayout")
	ListLayout.SortOrder, ListLayout.Padding, ListLayout.Parent = Enum.SortOrder.LayoutOrder, UDim.new(0, 12), Tree.List
	Cleanup:Add(ListLayout)

	Tree.List.AutomaticCanvasSize, Tree.List.CanvasSize = Enum.AutomaticSize.Y, UDim2.new()
	Tree.List.ScrollingDirection, Tree.List.ScrollBarThickness = Enum.ScrollingDirection.Y, 6
	Tree.List.ScrollBarImageColor3 = Color3.fromRGB(187, 141, 83)

	const Cards, Headers, Sections = PetIndexLayoutHelper.buildZoneCards(Tree.List, Cleanup, function(PetName: string)
		SelectedAtom(PetName)
	end)

	const function CheckDestroyed(): boolean
		return IsDestroyed
	end

	const function UpdateGuide()
		PetIndexPreviewHelper.updateGuideArrow(Gui, Controls, GuideCleanup, Cards, SelectedAtom(), GuideZone, IsCondensedReward)
	end

	const function UpdatePreview()
		PetIndexPreviewHelper.renderPreview(
			Gui, Tree, Controls, Cleanup, GuideCleanup, Cards, DiscoveredAtom(), SelectedAtom(), GuideZone, IsCondensedReward
		)
	end

	PetIndexLayoutHelper.bindResponsiveLayout(Gui, Tree, Controls, Cards, Cleanup, CheckDestroyed, function(IsCondensed: boolean)
		IsCondensedReward = IsCondensed
		UpdatePreview()
	end)

	const function FocusGuide()
		if not Gui.Enabled or LocalPlayer:GetAttribute("IndexTrailGuideCompleted") ~= false or GuideZone then
			UpdateGuide()
			return
		end
		const TargetZone = FirstTrailGuideZone(DiscoveredAtom())
		if TargetZone then
			GuideZone = TargetZone
			SelectedAtom(EggPetPools.pools[TargetZone][1][1])
			Cleanup:Add(task.defer(function()
				Cleanup:RemoveNoClean("GuideScroll")
				if Gui.Enabled and GuideZone == TargetZone then
					Tree.List.CanvasPosition = Vector2.new(0, Sections[TargetZone].Position.Y.Offset)
				end
			end), true, "GuideScroll")
		end
		UpdateGuide()
	end

	const function RenderDiscovery()
		PetIndexPreviewHelper.renderDiscoveryCounts(Tree, Cleanup, Cards, Headers, DiscoveredAtom())
		UpdatePreview()
		FocusGuide()
	end

	const function Refresh()
		if IsDestroyed then
			return
		end
		const Snapshot = {} :: { [string]: boolean }
		const Inventory = LocalPlayer:FindFirstChild("PetInventory")
		if Inventory then
			for PetName: string in pairs(EggPetPools.pets) do
				if Inventory:GetAttribute("Discovered_" .. PetName) == true then
					Snapshot[PetName] = true
				end
			end
		end
		DiscoveredAtom(Snapshot)
	end

	local IsRefreshQueued = false
	const function QueueRefresh()
		if IsDestroyed or IsRefreshQueued then
			return
		end
		IsRefreshQueued = true
		Cleanup:Add(task.defer(function()
			Cleanup:RemoveNoClean("DiscoveryRefresh")
			IsRefreshQueued = false
			Refresh()
		end), true, "DiscoveryRefresh")
	end

	const function BindInventory()
		Cleanup:Remove("DiscoveryRefresh")
		IsRefreshQueued = false
		InventoryCleanup:Cleanup()
		const Inventory = LocalPlayer:FindFirstChild("PetInventory")
		if Inventory then
			InventoryCleanup:Add(Inventory.AttributeChanged:Connect(function(AttrName: string)
				if string.sub(AttrName, 1, 11) == "Discovered_" then
					QueueRefresh()
				end
			end))
		end
		Refresh()
	end

	const function OnChildChanged(Child: Instance)
		if Child.Name == "PetInventory" then
			BindInventory()
		end
	end
	Cleanup:Add(LocalPlayer.ChildAdded:Connect(OnChildChanged))
	Cleanup:Add(LocalPlayer.ChildRemoved:Connect(OnChildChanged))
	Cleanup:Add(Controls.RewardButton.Activated:Connect(function()
		const Zone = Cards[SelectedAtom()].zone
		const Found, Total = EggPetIncomeHelper.zoneProgress(DiscoveredAtom(), Zone)
		if Total > 0 and Found == Total then
			const NextTrail = if LocalPlayer:GetAttribute("EquippedIndexTrail") == Zone then 0 else Zone
			EggsPetsNetwork.packets.PetInventoryAction.send({
				action = "EquipTrail",
				trail = NextTrail,
			})
		end
	end))

	const ReadTrails = PetIndexUnlockHelper.mountUnlockPresenter(
		LocalPlayer, playerGui, Gui, indexButton, Cleanup, CheckDestroyed
	)

	Cleanup:Add(Gui:GetPropertyChangedSignal("Enabled"):Connect(function()
		Cleanup:Remove("GuideScroll")
		GuideZone = nil
		FocusGuide()
		ReadTrails()
	end))

	const function Hide()
		Gui.Enabled = false
	end

	const BackEvent = Cleanup:Add(Instance.new("BindableEvent"), "Destroy") :: BindableEvent
	BackEvent.Name, BackEvent.Parent = "ControllerBack", Gui
	Cleanup:Add(BackEvent.Event:Connect(Hide))
	Cleanup:Add(Tree.Close.Activated:Connect(Hide))
	Cleanup:Add(Charm.subscribe(SelectedAtom, UpdatePreview), true)
	Cleanup:Add(Charm.subscribe(DiscoveredAtom, RenderDiscovery), true)
	Cleanup:Add(LocalPlayer:GetAttributeChangedSignal("EquippedIndexTrail"):Connect(UpdatePreview))
	Cleanup:Add(LocalPlayer:GetAttributeChangedSignal("IndexTrailGuideCompleted"):Connect(FocusGuide))
	Cleanup:Add(UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(UpdatePreview))
	BindInventory()

	const function Destroy()
		if not IsDestroyed then
			IsDestroyed = true
			Cleanup:Destroy()
		end
	end
	Cleanup:Add(Gui.Destroying:Connect(Destroy))

	return {
		destroy = Destroy,
		refresh = Refresh,
		toggle = function()
			if not IsDestroyed then
				Gui.Enabled = not Gui.Enabled
				if Gui.Enabled then
					Refresh()
				end
			end
		end,
	}
end

return PetIndex
