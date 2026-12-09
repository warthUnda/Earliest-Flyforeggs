--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const TextService = game:GetService("TextService") :: TextService
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const EggsPetsCore = Shared:WaitForChild("Utilities"):WaitForChild("EggsPets") :: Folder

-- Libraries --
const EggOddsDisclosure = require(EggsPetsCore:WaitForChild("info"):WaitForChild("EggOddsDisclosure"))
const EggPetRollHelper = require(EggsPetsCore.Rewards.EggPetRollHelper)
const RobuxShopWidgetsHelper = require(script.Parent:WaitForChild("RobuxShopWidgetsHelper"))
const RobuxShopGiftModalHelper = require(script.Parent:WaitForChild("RobuxShopGiftModalHelper"))

-- Configs --
const ODDS_ATTRIBUTES = table.freeze({ "Luck", "LuckBoostUntil", "PlayerDataReady" })

export type ToastHandle = {
	Toast: TextLabel,
	ShowMessage: (text: string) -> (),
}

export type OddsModalHandle = {
	Details: TextButton,
	ShowDetails: (kind: "Premium" | "Luck") -> (),
	CloseDetails: () -> (),
}

export type GiftPickerHandle = RobuxShopGiftModalHelper.GiftPickerHandle

-- Tables --
const RobuxShopModalsHelper = {
	buildGiftPickerModal = RobuxShopGiftModalHelper.buildGiftPickerModal,
}

-- Functions --

-- ============================================================================
-- 1. TOAST & ODDS DISCLOSURE MODALS
-- ============================================================================

--[=[
	Creates the transient ShopMessage toast label inside ShopGui.
	@param screen ShopGui ScreenGui.
	@param scope Owning Janitor.
	@return ToastHandle with Toast label and ShowMessage helper.
]=]
function RobuxShopModalsHelper.createToast(screen: ScreenGui, scope: any): ToastHandle
	const Toast = scope:Add(Instance.new("TextLabel")) :: TextLabel
	Toast.Name, Toast.Visible, Toast.TextWrapped, Toast.TextSize = "ShopMessage", false, true, 18
	Toast.Font, Toast.TextColor3, Toast.BackgroundColor3 =
		Enum.Font.FredokaOne, Color3.new(1, 1, 1), Color3.fromRGB(65, 40, 30)
	Toast.AnchorPoint, Toast.Position, Toast.Size =
		Vector2.new(0.5, 1), UDim2.fromScale(0.5, 0.98), UDim2.new(0.88, 0, 0, 64)
	Toast.ZIndex, Toast.Parent = 70, screen

	const function ShowMessage(TextValue: string)
		Toast.Text, Toast.Visible = TextValue, true
		scope:Remove("ToastDelay")
		scope:Add(
			task.delay(6, function()
				Toast.Visible = false
			end),
			true,
			"ToastDelay"
		)
	end

	return { Toast = Toast, ShowMessage = ShowMessage }
end

--[=[
	Constructs the OddsDetails modal window for Rainbow Egg and Luck hatch disclosures.
	@param screen ShopGui ScreenGui.
	@param player LocalPlayer.
	@param scope Owning Janitor.
	@param isDestroyed Query returning true after controller teardown.
	@return OddsModalHandle.
]=]
function RobuxShopModalsHelper.buildOddsModal(
	screen: ScreenGui,
	player: Player,
	scope: any,
	isDestroyed: () -> boolean
): OddsModalHandle
	const Details = scope:Add(Instance.new("TextButton")) :: TextButton
	Details.Name, Details.Text, Details.Modal, Details.Visible = "OddsDetails", "", true, false
	Details.BackgroundColor3, Details.BackgroundTransparency = Color3.new(), 0.25
	Details.Size, Details.ZIndex, Details.Parent = UDim2.fromScale(1, 1), 80, screen

	const Window = Instance.new("Frame")
	Window.Name, Window.ZIndex = "Window", Details.ZIndex + 1
	Window.AnchorPoint, Window.Position, Window.Size =
		Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5), UDim2.fromScale(0.92, 0.88)
	Window.Parent = Details
	RobuxShopWidgetsHelper.decorateFrame(Window, Color3.fromRGB(103, 72, 48), Color3.fromRGB(81, 55, 37))

	const Limit = Instance.new("UISizeConstraint")
	Limit.MaxSize, Limit.Parent = Vector2.new(850, 700), Window

	const Heading = RobuxShopWidgetsHelper.createLabel(
		Window,
		"Odds details",
		UDim2.fromOffset(16, 8),
		UDim2.new(1, -96, 0, 48),
		26
	)
	const CloseButton = RobuxShopWidgetsHelper.createButton(
		Window,
		"Close",
		"X",
		Color3.fromRGB(244, 111, 77),
		Color3.fromRGB(206, 70, 47)
	)
	CloseButton.Position, CloseButton.Size = UDim2.new(1, -36, 0, 32), UDim2.fromOffset(48, 48)

	const Scroll = Instance.new("ScrollingFrame")
	Scroll.Name, Scroll.BackgroundTransparency, Scroll.BorderSizePixel = "Scroll", 1, 0
	Scroll.Position, Scroll.Size = UDim2.fromOffset(16, 66), UDim2.new(1, -32, 1, -82)
	Scroll.AutomaticCanvasSize, Scroll.CanvasSize = Enum.AutomaticSize.None, UDim2.new()
	Scroll.ScrollBarThickness, Scroll.ZIndex, Scroll.Parent = 6, Window.ZIndex + 1, Window

	const DetailsText = RobuxShopWidgetsHelper.createLabel(
		Scroll,
		"",
		UDim2.new(),
		UDim2.new(1, -12, 0, 0),
		18
	)
	DetailsText.Name, DetailsText.TextScaled, DetailsText.TextSize = "Outcomes", false, 18
	DetailsText.AutomaticSize = Enum.AutomaticSize.None
	DetailsText.TextXAlignment, DetailsText.TextYAlignment = Enum.TextXAlignment.Left, Enum.TextYAlignment.Top

	const function SizeDetails()
		const UsableWidth = math.max(1, Scroll.AbsoluteSize.X - 12)
		const MeasuredHeight = math.ceil(
			TextService:GetTextSize(
				DetailsText.Text,
				DetailsText.TextSize,
				DetailsText.Font,
				Vector2.new(UsableWidth, math.huge)
			).Y
		) + 8
		DetailsText.Size = UDim2.new(1, -12, 0, MeasuredHeight)
		Scroll.CanvasSize = UDim2.fromOffset(0, MeasuredHeight)
	end

	scope:Add(Scroll:GetPropertyChangedSignal("AbsoluteSize"):Connect(SizeDetails))
	scope:Add(DetailsText:GetPropertyChangedSignal("Text"):Connect(SizeDetails))

	local DetailsKind: "Premium" | "Luck" = "Premium"
	local UpdateDetails: () -> ()
	UpdateDetails = function()
		scope:Remove("OddsBoostExpiry")
		if isDestroyed() or not Details.Visible then
			return
		end
		if DetailsKind == "Premium" then
			Heading.Text, DetailsText.Text = "Rainbow Egg odds", EggOddsDisclosure.premium()
		else
			Heading.Text = "Luck and current hatch odds"
			const SavedLuck = player:GetAttribute("Luck")
			if player:GetAttribute("PlayerDataReady") ~= true or type(SavedLuck) ~= "number" then
				DetailsText.Text = "Your current odds are loading. Please wait for your saved Luck."
				return
			end
			const Now = Workspace:GetServerTimeNow()
			const RawBoostUntil = player:GetAttribute("LuckBoostUntil")
			const BoostUntil = if type(RawBoostUntil) == "number" then RawBoostUntil else 0
			DetailsText.Text = EggOddsDisclosure.hatch(EggPetRollHelper.hatchLuck(SavedLuck, BoostUntil, Now))
			if BoostUntil > Now then
				scope:Add(
					task.delay(BoostUntil - Now, function()
						scope:RemoveNoClean("OddsBoostExpiry")
						UpdateDetails()
					end),
					true,
					"OddsBoostExpiry"
				)
			end
		end
	end

	const function CloseDetails()
		Details.Visible = false
		scope:Remove("OddsBoostExpiry")
	end

	const function ShowDetails(Kind: "Premium" | "Luck")
		DetailsKind, Details.Visible = Kind, true
		Scroll.CanvasPosition = Vector2.zero
		UpdateDetails()
		SizeDetails()
	end

	scope:Add(CloseButton.Activated:Connect(CloseDetails))
	for _, AttributeName: string in ipairs(ODDS_ATTRIBUTES) do
		scope:Add(player:GetAttributeChangedSignal(AttributeName):Connect(UpdateDetails))
	end

	return {
		Details = Details,
		ShowDetails = ShowDetails,
		CloseDetails = CloseDetails,
	}
end

return RobuxShopModalsHelper
