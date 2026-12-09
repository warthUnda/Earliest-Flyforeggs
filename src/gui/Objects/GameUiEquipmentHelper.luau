--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const Packages = ReplicatedStorage:WaitForChild("Packages") :: Folder
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const EconomyCore = Shared:WaitForChild("Utilities"):WaitForChild("Economy"):WaitForChild("Core") :: Folder

-- Libraries --
const Charm = require(Packages:WaitForChild("Charm"))
const Janitor = require(Packages:WaitForChild("Janitor"))
const OnboardingRules = require(EconomyCore:WaitForChild("OnboardingRules"))
const GameUiCommonHelper = require(script.Parent:WaitForChild("GameUiCommonHelper"))
const GameUiEquipmentLayoutHelper = require(script.Parent:WaitForChild("GameUiEquipmentLayoutHelper"))
const GameUiEquipmentCatalogHelper = require(script.Parent:WaitForChild("GameUiEquipmentCatalogHelper"))

-- Configs --
type Category = GameUiCommonHelper.Category
type Equipment = GameUiCommonHelper.Equipment
type Config = GameUiCommonHelper.Config
type CardRecord = GameUiCommonHelper.CardRecord
type EquipmentNodes = GameUiEquipmentLayoutHelper.EquipmentNodes

-- Tables --
const GameUiEquipmentHelper = {}

-- Local Functions --
const function ResolveEquipmentNodes(Screen: ScreenGui): EquipmentNodes?
	const FrameNode = Screen:FindFirstChild("WeaponsFrame")
	const RootNode = GameUiCommonHelper.findAt(Screen, "WeaponsFrame.WeaponsContainerLabel")
	if not FrameNode or not FrameNode:IsA("Frame") or not RootNode or not RootNode:IsA("Frame") then
		return nil
	end

	const ListNode = GameUiCommonHelper.findAt(RootNode, "UnitHolder.ScrollingFrame")
	const Template = if ListNode then ListNode:FindFirstChild("CommonFrame") else nil
	const CloseNode = GameUiCommonHelper.findAt(Screen, "WeaponsFrame.CloseFrame.CloseHitBox")
	const ActionFrameNode = RootNode:FindFirstChild("EquipButtonFrame")
	const PreviewNode = GameUiCommonHelper.findAt(RootNode, "PreviewFrame.ImagePreview")
	const DetailsNode = RootNode:FindFirstChild("PreviewFrameText")
	const TabsNode = RootNode:FindFirstChild("WeaponSelectorFrame")

	if not (ListNode and ListNode:IsA("ScrollingFrame") and Template and CloseNode and CloseNode:IsA("GuiButton")) then
		return nil
	end
	if not (ActionFrameNode and ActionFrameNode:IsA("Frame") and PreviewNode and PreviewNode:IsA("ImageLabel")) then
		return nil
	end
	if not (DetailsNode and DetailsNode:IsA("GuiObject") and TabsNode and TabsNode:IsA("Frame")) then
		return nil
	end

	const TitleNode = DetailsNode:FindFirstChild("WeaponNameLabel")
	const CostNode = DetailsNode:FindFirstChild("WeaponRarityLabel")
	const CountNode = DetailsNode:FindFirstChild("WeaponNumberLabel")
	const GridNode = ListNode:FindFirstChildWhichIsA("UIGridLayout")
	const HolderNode, CloseFrameNode, PreviewFrameNode = ListNode.Parent, CloseNode.Parent, PreviewNode.Parent

	if not (TitleNode and TitleNode:IsA("TextLabel") and CostNode and CostNode:IsA("TextLabel")) then
		return nil
	end
	if not (CountNode and CountNode:IsA("TextLabel") and GridNode and HolderNode and HolderNode:IsA("Frame")) then
		return nil
	end
	if not (CloseFrameNode and CloseFrameNode:IsA("Frame") and PreviewFrameNode and PreviewFrameNode:IsA("GuiObject")) then
		return nil
	end
	if not (GameUiCommonHelper.findAt(Template, "CommonButton.WeaponImageLabel") and Template:FindFirstChild("WeaponNameLabel")) then
		return nil
	end

	return {
		Screen = Screen,
		Frame = FrameNode,
		Root = RootNode,
		Holder = HolderNode,
		List = ListNode,
		Template = Template,
		CloseFrame = CloseFrameNode,
		Close = CloseNode,
		ActionFrame = ActionFrameNode,
		PreviewFrame = PreviewFrameNode,
		Preview = PreviewNode,
		Details = DetailsNode,
		Title = TitleNode,
		Cost = CostNode,
		Count = CountNode,
		Grid = GridNode,
		Tabs = TabsNode,
	}
end

const function BuildSelectedChevronMarker(Scope: any, IsVisible: boolean): Frame
	const Marker = Scope:Add(Instance.new("Frame")) :: Frame
	Marker.Name = "SelectedMarker"
	Marker.Size, Marker.AnchorPoint, Marker.Position = UDim2.fromScale(0.08, 0.4), Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.03)
	Marker.BackgroundTransparency, Marker.BorderSizePixel, Marker.ZIndex = 1, 0, 12

	const MarkerAspect = Instance.new("UIAspectRatioConstraint")
	MarkerAspect.AspectRatio, MarkerAspect.DominantAxis, MarkerAspect.Parent = 1.3, Enum.DominantAxis.Height, Marker

	for Chevron = 1, 2 do
		for Layer = 1, 2 do
			for Side = 1, 2 do
				const Arm = Instance.new("Frame")
				Arm.AnchorPoint = Vector2.new(0.5, 0.5)
				Arm.Position = UDim2.fromScale(if Side == 1 then 0.33 else 0.67, if Chevron == 1 then 0.25 else 0.65)
				Arm.Size = UDim2.fromScale(if Layer == 1 then 0.58 else 0.55, if Layer == 1 then 0.2 else 0.1)
				Arm.Rotation = if Side == 1 then 45 else -45
				Arm.BackgroundColor3 = if Layer == 1 then Color3.fromRGB(59, 38, 28) else Color3.fromRGB(214, 214, 200)
				Arm.BorderSizePixel, Arm.ZIndex, Arm.Parent = 0, Marker.ZIndex + Layer, Marker
			end
		end
	end

	Marker.Visible = IsVisible
	return Marker
end

-- Functions --

-- ============================================================================
-- 1. WEAPONS & GEAR SHOP SCREEN BINDER
-- ============================================================================

--[=[
	Validates and binds WeaponsGui or GearShopGui catalog tabs, selection preview, and purchase/equip actions.
	@param screen Candidate WeaponsGui or GearShopGui ScreenGui.
	@param config GameUi.Config callbacks.
	@param lifetime Root Janitor.
	@param equipmentAtom Charm atom holding { Equipment }.
	@param isGearShop True when binding GearShopGui.
	@param registerShopCategory Callback registering the GearShopGui category setter.
	@return Render callback registered in screens map, or nil if tree incomplete.
]=]
function GameUiEquipmentHelper.bindEquipmentScreen(
	screen: ScreenGui,
	config: Config,
	lifetime: any,
	equipmentAtom: any,
	isGearShop: boolean,
	registerShopCategory: ((Category) -> ()) -> ()
): (() -> ())?
	const Nodes = ResolveEquipmentNodes(screen)
	if not Nodes then
		return nil
	end

	const Scope, CardsJanitor = Janitor.new(), Janitor.new()
	lifetime:Add(Scope, "Destroy", screen)
	Scope:Add(CardsJanitor)

	const Chrome = GameUiEquipmentLayoutHelper.buildChrome(Nodes, Scope, isGearShop)
	const CardRecords = {} :: { [string]: CardRecord }
	const CategoryAtom = Charm.atom("Gliders" :: Category)
	const SelectedEquipmentAtom = Charm.atom(nil :: Equipment?)
	local TutorialChoice: string? = nil

	const function SyncTutorialCategory()
		const Stage = Players.LocalPlayer:GetAttribute("OnboardingStage")
		if isGearShop and (Stage == "BuyGlider" or Stage == "BuyBooster") then
			CategoryAtom(if Stage == "BuyBooster" then "Boosters" else "Gliders")
		end
	end

	if isGearShop then
		registerShopCategory(function(NextCategory: Category)
			CategoryAtom(NextCategory)
		end)
	end
	SyncTutorialCategory()

	const function RenderSelection(Item: Equipment?)
		GameUiEquipmentCatalogHelper.renderSelection(Nodes, Chrome, config, Scope, isGearShop, CardRecords, TutorialChoice, Item)
	end

	Scope:Add(Charm.subscribe(SelectedEquipmentAtom, RenderSelection), true)
	RenderSelection(nil)

	const function RenderCatalog()
		GameUiEquipmentCatalogHelper.renderCatalog(
			Nodes,
			Chrome,
			CardsJanitor,
			isGearShop,
			CardRecords,
			CategoryAtom(),
			equipmentAtom(),
			SelectedEquipmentAtom,
			function(ClickedItem: Equipment)
				TutorialChoice = ClickedItem.id
				if SelectedEquipmentAtom() == ClickedItem then
					RenderSelection(ClickedItem)
				else
					SelectedEquipmentAtom(ClickedItem)
				end
			end
		)
	end

	for _, TabChild: Instance in ipairs(Nodes.Tabs:GetChildren()) do
		if TabChild:IsA("GuiButton") and (TabChild.Name == "Gliders" or TabChild.Name == "Boosters") then
			if TabChild:IsA("ImageButton") then
				TabChild.ScaleType = Enum.ScaleType.Fit
			end
			TabChild.Position += UDim2.new(
				TabChild.Size.X.Scale * (0.5 - TabChild.AnchorPoint.X),
				TabChild.Size.X.Offset * (0.5 - TabChild.AnchorPoint.X),
				TabChild.Size.Y.Scale * (0.5 - TabChild.AnchorPoint.Y),
				TabChild.Size.Y.Offset * (0.5 - TabChild.AnchorPoint.Y)
			)
			TabChild.AnchorPoint = Vector2.new(0.5, 0.5)
			Chrome.RegisterTabDesktopLayout(TabChild)

			const IsTabSelected = TabChild.Name == CategoryAtom()
			const Marker = BuildSelectedChevronMarker(Scope, IsTabSelected)
			Marker.Parent = TabChild
			TabChild:SetAttribute("Selected", IsTabSelected)

			Scope:Add(TabChild.Activated:Connect(function()
				if isGearShop and Players.LocalPlayer:GetAttribute("OnboardingComplete") ~= true then
					return
				end
				CategoryAtom(TabChild.Name :: Category)
			end))
		end
	end

	Scope:Add(screen:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		Chrome.ResizeEquipment(SelectedEquipmentAtom(), CardRecords)
	end))

	const function Hide()
		const RawStage = Players.LocalPlayer:GetAttribute("OnboardingStage")
		const Stage = if type(RawStage) == "string" then RawStage else ""
		if not (isGearShop and OnboardingRules.shopRequired(Stage)) then
			screen.Enabled = false
		end
	end

	const BackEvent = Scope:Add(Instance.new("BindableEvent"), "Destroy") :: BindableEvent
	BackEvent.Name, BackEvent.Parent = "ControllerBack", screen
	Scope:Add(BackEvent.Event:Connect(Hide))
	Scope:Add(Nodes.Close.Activated:Connect(Hide))

	Scope:Add(Chrome.Action.Activated:Connect(function()
		if not Chrome.Action.Active then
			return
		end
		const Item = SelectedEquipmentAtom() :: Equipment?
		if Item and not Item.equipped then
			const Callback = if Item.owned then config.requestEquip else config.requestPurchase
			if Callback then
				Callback(Item.id)
			end
		end
	end))

	Scope:Add(Players.LocalPlayer:GetAttributeChangedSignal("OnboardingStage"):Connect(function()
		TutorialChoice = nil
		SyncTutorialCategory()
		const RawStage = Players.LocalPlayer:GetAttribute("OnboardingStage")
		const Stage = if type(RawStage) == "string" then RawStage else ""
		if isGearShop and not OnboardingRules.shopAllowed(Stage) then
			screen.Enabled = false
		end
		RenderCatalog()
	end))

	Scope:Add(Charm.subscribe(CategoryAtom, RenderCatalog), true)
	Scope:Add(Charm.subscribe(equipmentAtom, RenderCatalog), true)
	RenderCatalog()
	return RenderCatalog
end

return GameUiEquipmentHelper
