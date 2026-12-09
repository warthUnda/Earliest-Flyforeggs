--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const UiCore = Shared:WaitForChild("Utilities"):WaitForChild("UI"):WaitForChild("Core") :: Folder

-- Libraries --
const RusticAssets = require(UiCore:WaitForChild("RusticAssets"))
const GameUiWidgetsHelper = require(script.Parent:WaitForChild("GameUiWidgetsHelper"))

-- Configs --
const SIDEBAR_PANELS = table.freeze({ "WeaponsGui", "ShopGui" })
const MUTUALLY_EXCLUSIVE_PANELS = table.freeze({ "WeaponsGui", "ShopGui", "GearShopGui" })

-- Tables --
const GameUiSidebarHelper = {}

-- Functions --

-- ============================================================================
-- 1. NAVIGATION SIDEBAR MOUNT
-- ============================================================================

--[=[
	Creates GameUiNavigation and its responsive left Sidebar with Gear and Shop buttons.
	@param playerGui Target PlayerGui container.
	@param lifetime Owning Janitor.
	@param isDestroyed Query returning true after controller teardown.
	@return Created GameUiNavigation ScreenGui.
]=]
function GameUiSidebarHelper.mountNavigationSidebar(
	playerGui: PlayerGui,
	lifetime: any,
	isDestroyed: () -> boolean
): ScreenGui
	const Navigation = Instance.new("ScreenGui")
	Navigation.Name = "GameUiNavigation"
	Navigation.ResetOnSpawn = false
	Navigation.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	Navigation.Parent = playerGui
	lifetime:Add(Navigation)

	const Sidebar = Instance.new("Frame")
	Sidebar.Name = "Sidebar"
	Sidebar.BackgroundTransparency = 1
	Sidebar.AnchorPoint = Vector2.new(0, 0.5)
	Sidebar.Position, Sidebar.Size = UDim2.new(0, 12, 0.5, -47), UDim2.fromOffset(200, 250)
	Sidebar.Parent = Navigation

	const SidebarScale = Instance.new("UIScale")
	SidebarScale.Parent = Sidebar

	const SidebarLayout = Instance.new("UIListLayout")
	SidebarLayout.Padding = UDim.new(0, 8)
	SidebarLayout.SortOrder = Enum.SortOrder.LayoutOrder
	SidebarLayout.Parent = Sidebar

	const function ResizeSidebar()
		const NavSize = Navigation.AbsoluteSize
		if NavSize.X <= 0 or NavSize.Y <= 0 then
			return
		end
		const IsCompact = math.min(NavSize.X, NavSize.Y) < 650
		const IsLandscape = IsCompact and NavSize.X > NavSize.Y
		SidebarLayout.FillDirection = Enum.FillDirection.Vertical
		Sidebar.AnchorPoint = if IsCompact then Vector2.zero else Vector2.new(0, 0.5)
		Sidebar.Position = if IsCompact
			then UDim2.fromOffset(12, if IsLandscape then 8 else 64)
			else UDim2.new(0, 12, 0.5, -47)
		Sidebar.Size = if IsLandscape
			then UDim2.fromOffset(44, 148)
			elseif IsCompact then UDim2.fromOffset(142, 250)
			else UDim2.fromOffset(200, 250)
		SidebarScale.Scale = if IsCompact and not IsLandscape then math.min(0.65, (NavSize.X - 24) / 142) else 1
		Sidebar.Visible = Players.LocalPlayer:GetAttribute("OnboardingComplete") == true

		for _, Child: Instance in ipairs(Sidebar:GetChildren()) do
			if not Child:IsA("ImageButton") then
				continue
			end
			Child.Size = if IsLandscape
				then UDim2.fromOffset(44, 44)
				else UDim2.fromOffset(if IsCompact then 142 else 200, 78)
			const Caption = Child:FindFirstChild("Caption")
			if Caption and Caption:IsA("TextLabel") then
				Caption.Visible, Caption.TextScaled = not IsLandscape, IsCompact
				Caption.Position = UDim2.fromOffset(if IsCompact then 72 else 96, 0)
				Caption.Size = UDim2.new(1, if IsCompact then -80 else -110, 1, 0)
			end
			const Icon = Child:FindFirstChild("Icon")
			if Icon and Icon:IsA("ImageLabel") then
				Icon.Position = if IsLandscape
					then UDim2.fromOffset(7, 7)
					else UDim2.fromOffset(if IsCompact then 12 else 20, if IsCompact then 13 else 9)
				Icon.Size = if IsLandscape
					then UDim2.fromOffset(30, 30)
					else UDim2.fromOffset(if IsCompact then 52 else 60, if IsCompact then 52 else 60)
			end
			const Badge = Child:FindFirstChild("UnreadTrails")
			if Badge and Badge:IsA("TextLabel") then
				Badge.Size = if IsLandscape then UDim2.fromOffset(18, 18) else UDim2.fromOffset(30, 30)
				Badge.TextSize = if IsLandscape then 14 else 22
			end
		end
	end

	lifetime:Add(Navigation:GetPropertyChangedSignal("AbsoluteSize"):Connect(ResizeSidebar))
	lifetime:Add(Players.LocalPlayer:GetAttributeChangedSignal("OnboardingComplete"):Connect(ResizeSidebar))
	lifetime:Add(Sidebar.ChildAdded:Connect(function()
		task.defer(function()
			if not isDestroyed() then
				ResizeSidebar()
			end
		end)
	end))

	const function WatchCamera()
		lifetime:Remove("SidebarCamera")
		const CurrentCamera = Workspace.CurrentCamera
		if CurrentCamera then
			lifetime:Add(
				CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(ResizeSidebar),
				"Disconnect",
				"SidebarCamera"
			)
		end
		ResizeSidebar()
	end

	lifetime:Add(Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(WatchCamera))
	WatchCamera()

	for Index, PanelName: string in ipairs(SIDEBAR_PANELS) do
		const OpenBtn = GameUiWidgetsHelper.createNavigationButton(
			Sidebar,
			PanelName,
			if Index == 1 then "Gear" else "Shop",
			if Index == 2 then RusticAssets.CartIcon else RusticAssets.BoosterIcon
		)
		OpenBtn.Position = UDim2.fromOffset(0, (Index - 1) * 86)
		lifetime:Add(OpenBtn.Activated:Connect(function()
			if Players.LocalPlayer:GetAttribute("OnboardingComplete") ~= true then
				return
			end
			const SelectedNode = playerGui:FindFirstChild(PanelName)
			if not SelectedNode or not SelectedNode:IsA("ScreenGui") then
				return
			end
			const NextEnabled = not SelectedNode.Enabled
			for _, ExclusiveName: string in ipairs(MUTUALLY_EXCLUSIVE_PANELS) do
				const PanelNode = playerGui:FindFirstChild(ExclusiveName)
				if PanelNode and PanelNode:IsA("ScreenGui") then
					PanelNode.Enabled = PanelNode == SelectedNode and NextEnabled
				end
			end
		end))
	end

	return Navigation
end

return GameUiSidebarHelper
