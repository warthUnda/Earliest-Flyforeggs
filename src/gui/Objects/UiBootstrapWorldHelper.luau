--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const Packages = ReplicatedStorage:WaitForChild("Packages") :: Folder
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const EconomyCore = Shared:WaitForChild("Utilities"):WaitForChild("Economy"):WaitForChild("Core") :: Folder

-- Libraries --
const Janitor = require(Packages:WaitForChild("Janitor"))
const OnboardingRules = require(EconomyCore:WaitForChild("OnboardingRules"))

-- Tables --
const UiBootstrapWorldHelper = {}

-- Local Functions --
const function ReadOnboardingStage(TargetPlayer: Player): string
	const RawStage = TargetPlayer:GetAttribute("OnboardingStage")
	return if type(RawStage) == "string" then RawStage else ""
end

const function WatchShopStand(Shop: Instance, Owner: any)
	if Owner:Get(Shop) then
		return
	end
	const Scope = Janitor.new()
	Owner:Add(Scope, "Destroy", Shop)

	const function BindPrompt(Candidate: Instance)
		if
			not Candidate:IsA("ProximityPrompt")
			or (Candidate.Name ~= "GearShopPrompt" and Candidate.Name ~= "SellPetsPrompt")
			or Scope:Get(Candidate)
		then
			return
		end
		const Owned = Janitor.new()
		Scope:Add(Owned, "Destroy", Candidate)

		const function RefreshPrompt()
			const LocalPlayer = Players.LocalPlayer
			const Stage = ReadOnboardingStage(LocalPlayer)
			Candidate.Enabled = Candidate:GetAttribute("OwnerUserId") == LocalPlayer.UserId
				and LocalPlayer:GetAttribute("UiAtStation") == true
				and LocalPlayer:GetAttribute("PlayerDataReady") == true
				and OnboardingRules.shopAllowed(Stage)
				and (Candidate.Name ~= "SellPetsPrompt" or Stage == "Complete")
		end

		Owned:Add(Candidate:GetAttributeChangedSignal("OwnerUserId"):Connect(RefreshPrompt))
		Owned:Add(Candidate:GetPropertyChangedSignal("Enabled"):Connect(RefreshPrompt))
		Owned:Add(Players.LocalPlayer:GetAttributeChangedSignal("UiAtStation"):Connect(RefreshPrompt))
		Owned:Add(Players.LocalPlayer:GetAttributeChangedSignal("PlayerDataReady"):Connect(RefreshPrompt))
		Owned:Add(Players.LocalPlayer:GetAttributeChangedSignal("OnboardingStage"):Connect(RefreshPrompt))
		Owned:Add(Candidate.Destroying:Connect(function()
			Scope:Remove(Candidate)
		end))
		RefreshPrompt()
	end

	Scope:Add(Shop.DescendantAdded:Connect(BindPrompt))
	Scope:Add(Shop.DescendantRemoving:Connect(function(Removed: Instance)
		Scope:Remove(Removed)
	end))
	Scope:Add(Shop.Destroying:Connect(function()
		Owner:Remove(Shop)
	end))
	for _, Descendant: Instance in ipairs(Shop:GetDescendants()) do
		BindPrompt(Descendant)
	end
end

-- Functions --

-- ============================================================================
-- 1. STATION SHOP PROMPTS & UNREAD INDEX BADGE
-- ============================================================================

--[=[
	Watches workspace PlayerPlate* ShopStand prompts so only the station owner can trigger GearShop or SellPets prompts.
	@param cleanup Owning Janitor.
]=]
function UiBootstrapWorldHelper.watchStationPrompts(cleanup: any)
	const function WatchPlate(Plate: Instance)
		if not string.match(Plate.Name, "^PlayerPlate%d+$") or cleanup:Get(Plate) then
			return
		end
		const Scope = Janitor.new()
		cleanup:Add(Scope, "Destroy", Plate)

		const function OnChildAdded(Child: Instance)
			if Child.Name == "ShopStand" then
				WatchShopStand(Child, Scope)
			end
		end

		Scope:Add(Plate.ChildAdded:Connect(OnChildAdded))
		Scope:Add(Plate.ChildRemoved:Connect(function(Removed: Instance)
			Scope:Remove(Removed)
		end))

		const ExistingShop = Plate:FindFirstChild("ShopStand")
		if ExistingShop then
			WatchShopStand(ExistingShop, Scope)
		end
	end

	cleanup:Add(Workspace.ChildAdded:Connect(WatchPlate))
	cleanup:Add(Workspace.ChildRemoved:Connect(function(RemovedPlate: Instance)
		cleanup:Remove(RemovedPlate)
	end))
	for _, ChildPlate: Instance in ipairs(Workspace:GetChildren()) do
		WatchPlate(ChildPlate)
	end
end

--[=[
	Attaches and synchronizes the red UnreadTrails notification badge on the sidebar Pet Index button.
	@param indexButton Sidebar Pet Index GuiButton.
	@param cleanup Owning Janitor.
]=]
function UiBootstrapWorldHelper.attachUnreadIndexBadge(indexButton: GuiButton, cleanup: any)
	const IndexBadge = Instance.new("TextLabel")
	IndexBadge.Name = "UnreadTrails"
	IndexBadge.AnchorPoint, IndexBadge.Position = Vector2.new(0.5, 0.5), UDim2.new(1, -3, 0, 3)
	IndexBadge.Size = UDim2.fromOffset(30, 30)
	IndexBadge.BackgroundColor3, IndexBadge.BorderSizePixel = Color3.fromRGB(225, 42, 48), 0
	IndexBadge.TextColor3, IndexBadge.Font, IndexBadge.TextSize = Color3.new(1, 1, 1), Enum.Font.FredokaOne, 22
	IndexBadge.Active, IndexBadge.Selectable, IndexBadge.ZIndex = false, false, indexButton.ZIndex + 3
	IndexBadge.Parent = indexButton
	cleanup:Add(IndexBadge)

	const BadgeCorner = Instance.new("UICorner")
	BadgeCorner.CornerRadius, BadgeCorner.Parent = UDim.new(1, 0), IndexBadge

	const BadgeStroke = Instance.new("UIStroke")
	BadgeStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	BadgeStroke.Color, BadgeStroke.Thickness, BadgeStroke.Parent = Color3.new(1, 1, 1), 2, IndexBadge

	const function UpdateIndexBadge()
		const Mask = Players.LocalPlayer:GetAttribute("UnreadIndexTrails")
		local UnreadCount = 0
		if type(Mask) == "number" then
			for ZoneBit = 0, 3 do
				if bit32.band(Mask, bit32.lshift(1, ZoneBit)) ~= 0 then
					UnreadCount += 1
				end
			end
		end
		IndexBadge.Text, IndexBadge.Visible = tostring(UnreadCount), UnreadCount > 0
		indexButton:SetAttribute("UnreadTrailCount", UnreadCount)
	end

	cleanup:Add(Players.LocalPlayer:GetAttributeChangedSignal("UnreadIndexTrails"):Connect(UpdateIndexBadge))
	UpdateIndexBadge()
end

return UiBootstrapWorldHelper
