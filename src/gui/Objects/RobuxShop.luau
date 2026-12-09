--!strict
--!native
--!optimize 2

-- Services --
const HttpService = game:GetService("HttpService") :: HttpService
const Lighting = game:GetService("Lighting") :: Lighting
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const Packages = ReplicatedStorage:WaitForChild("Packages") :: Folder
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const Utilities = Shared:WaitForChild("Utilities") :: Folder

-- Libraries --
const Janitor = require(Packages:WaitForChild("Janitor"))
const GliderNetwork = require(Utilities:WaitForChild("Network"):WaitForChild("Controller"):WaitForChild("GliderNetwork"))
const UiAssets = require(script.Parent:WaitForChild("UiAssets"))
const RobuxShopWidgetsHelper = require(script.Parent:WaitForChild("RobuxShopWidgetsHelper"))
const RobuxShopModalsHelper = require(script.Parent:WaitForChild("RobuxShopModalsHelper"))
const RobuxShopCatalogHelper = require(script.Parent:WaitForChild("RobuxShopCatalogHelper"))

-- Configs --
type Offer = RobuxShopWidgetsHelper.Offer
type OfferRow = RobuxShopWidgetsHelper.OfferRow

const TREE_PATHS = table.freeze({
	frame = { "ShopFrame" },
	list = { "ShopFrame", "BannerList" },
	close = { "ShopFrame", "CloseFrame", "CloseButton" },
})
const WATCHED_PLAYER_ATTRIBUTES = table.freeze({ "PlayerDataReady", "PaidRandomAllowed", "CanGiftPaidItems", "OwnsGrowth", "OwnsMoney", "OwnsLuckGain" })
const DISMISSED_SCREENS_ON_OPEN = table.freeze({ "WeaponsGui", "GearShopGui", "DailyRewardsGui", "SettingsGui", "PetIndexGui", "CodeGui" })

-- Tables --
const RobuxShop = {}

-- Local Functions --
const function ReadCredits(TargetPlayer: Player): { [string]: any }
	const RawJson = TargetPlayer:GetAttribute("GiftCreditsJSON")
	const Encoded = if type(RawJson) == "string" then RawJson else "{}"
	const Ok, Decoded = pcall(HttpService.JSONDecode, HttpService, Encoded)
	return if Ok and type(Decoded) == "table" then Decoded else {}
end

const function IsOfferAllowed(TargetPlayer: Player, OfferItem: Offer): boolean
	return (OfferItem.kind ~= "Eggs" and OfferItem.key ~= "LuckGain") or TargetPlayer:GetAttribute("PaidRandomAllowed") == true
end

const function FindGiftCreditId(TargetPlayer: Player, OfferItem: Offer): string?
	for CreditId: string, CreditEntry: any in pairs(ReadCredits(TargetPlayer)) do
		if type(CreditEntry) == "table" and CreditEntry.offer == OfferItem.key and not CreditEntry.dispatched and (CreditEntry.targetId or 0) == 0 then
			return CreditId
		end
	end
	return nil
end

-- Functions --
-- ============================================================================
-- 1. ROBUX SHOP CONTROLLER MOUNT
-- ============================================================================

--[=[
	Mounts the ShopGui Robux monetization catalog, gifting flow, and odds disclosure modals.
	@param playerGui Target PlayerGui container.
	@return Teardown callback.
]=]
function RobuxShop.mount(playerGui: PlayerGui): () -> ()
	const LocalPlayer = Players.LocalPlayer
	const Screen, Tree = UiAssets.waitForTree(playerGui, "ShopGui", TREE_PATHS :: any)
	const ShopFrame, BannerList, CloseButton = Tree.frame :: Frame, Tree.list :: ScrollingFrame, Tree.close :: GuiButton

	const Scope, RecipientsScope = Janitor.new(), Janitor.new()
	Scope:Add(RecipientsScope)
	RobuxShopWidgetsHelper.bindShopWindowLayout(Screen, ShopFrame, BannerList, CloseButton, Scope)

	const Blur = Scope:Add(Instance.new("BlurEffect")) :: BlurEffect
	Blur.Name, Blur.Size, Blur.Enabled, Blur.Parent = "ShopBlur", 18, false, Lighting

	local IsDestroyed, IsBusy = false, false
	local SelectedOfferRow: OfferRow?, PendingGiftRow: OfferRow? = nil, nil
	local KnownCredits = ReadCredits(LocalPlayer)

	const function CheckDestroyed(): boolean
		return IsDestroyed
	end

	const ToastHandle = RobuxShopModalsHelper.createToast(Screen, Scope)
	const OddsHandle = RobuxShopModalsHelper.buildOddsModal(Screen, LocalPlayer, Scope, CheckDestroyed)

	local Refresh: () -> () = function() end
	local GiftHandle: RobuxShopModalsHelper.GiftPickerHandle

	const function TriggerRefresh()
		Refresh()
	end

	const function ClosePicker()
		SelectedOfferRow, GiftHandle.Overlay.Visible = nil, false
		Refresh()
	end

	const function IsGiftReady(Row: OfferRow?): boolean
		return Row ~= nil
			and not IsBusy
			and LocalPlayer:GetAttribute("PlayerDataReady") == true
			and LocalPlayer:GetAttribute("CanGiftPaidItems") == true
			and IsOfferAllowed(LocalPlayer, Row.offer)
			and (Row.offer.giftProductId > 0 or FindGiftCreditId(LocalPlayer, Row.offer) ~= nil)
	end

	const function DispatchRequest(Callback: () -> GliderNetwork.ActionResponse)
		if IsBusy or IsDestroyed then
			return
		end
		IsBusy = true
		Refresh()
		task.spawn(function()
			const Ok, Result = pcall(Callback)
			if IsDestroyed then
				return
			end
			IsBusy = false
			if not Ok or not Result or not Result.ok then
				ToastHandle.ShowMessage(if Ok and Result then Result.message else "Unable to connect. Please try again.")
			end
			Refresh()
		end)
	end

	const function SelectRecipient(OtherPlayer: Player)
		const Row = SelectedOfferRow
		if not Row or IsBusy or OtherPlayer == LocalPlayer then
			return
		end
		if OtherPlayer.Parent ~= Players then
			ToastHandle.ShowMessage("This player has left the server.")
			return
		end
		if LocalPlayer:GetAttribute("PlayerDataReady") ~= true then
			ToastHandle.ShowMessage("Your data is still loading.")
			return
		end
		if not IsOfferAllowed(LocalPlayer, Row.offer) or LocalPlayer:GetAttribute("CanGiftPaidItems") ~= true then
			ToastHandle.ShowMessage("Gifting this item is unavailable for your account.")
			return
		end

		const CreditId = FindGiftCreditId(LocalPlayer, Row.offer)
		ClosePicker()
		if CreditId then
			DispatchRequest(function(): GliderNetwork.ActionResponse
				return GliderNetwork.queries.SendGift.invoke({
					creditId = CreditId,
					targetId = OtherPlayer.UserId,
				})
			end)
		elseif Row.offer.giftProductId <= 0 then
			ToastHandle.ShowMessage("This gift is coming soon. Product IDs are pending.")
		else
			PendingGiftRow = Row
			DispatchRequest(function(): GliderNetwork.ActionResponse
				return GliderNetwork.queries.PurchaseGift.invoke({
					key = Row.offer.key,
					targetId = OtherPlayer.UserId,
				})
			end)
		end
	end

	GiftHandle = RobuxShopModalsHelper.buildGiftPickerModal(
		Screen, LocalPlayer, Scope, RecipientsScope, CheckDestroyed, ClosePicker, SelectRecipient, TriggerRefresh
	)

	const CatalogUi = RobuxShopCatalogHelper.buildCatalog(
		BannerList, Scope, CheckDestroyed, OddsHandle.ShowDetails,
		function(OfferKey: string)
			DispatchRequest(function(): GliderNetwork.ActionResponse
				return GliderNetwork.queries.PurchaseOffer.invoke({
					key = OfferKey,
					gift = false,
				})
			end)
		end,
		function(Row: OfferRow)
			SelectedOfferRow, GiftHandle.Overlay.Visible = Row, true
			Refresh()
		end,
		TriggerRefresh
	)

	Refresh = function()
		RobuxShopCatalogHelper.refreshOfferRows(
			CatalogUi.Rows, LocalPlayer, IsBusy, IsOfferAllowed, GiftHandle.RecipientList, IsGiftReady(SelectedOfferRow), SelectedOfferRow, GiftHandle.ModalTitle
		)
	end

	Scope:Add(LocalPlayer:GetAttributeChangedSignal("GiftCreditsJSON"):Connect(function()
		const LatestCredits = ReadCredits(LocalPlayer)
		local WasReceived = false
		if PendingGiftRow then
			for CreditId: string, CreditEntry: any in pairs(LatestCredits) do
				const Previous = KnownCredits[CreditId]
				const WasUsed = type(Previous) ~= "table" or Previous.dispatched or (Previous.targetId or 0) > 0
				if type(CreditEntry) == "table" and CreditEntry.offer == PendingGiftRow.offer.key and not CreditEntry.dispatched and (CreditEntry.targetId or 0) == 0 and WasUsed then
					WasReceived = true
					break
				end
			end
		end
		KnownCredits = LatestCredits
		if WasReceived then
			SelectedOfferRow, PendingGiftRow = PendingGiftRow, nil
			Screen.Enabled, GiftHandle.Overlay.Visible = true, true
			GiftHandle.RebuildPlayers()
			ToastHandle.ShowMessage("Purchase received. Choose who receives your gift.")
		end
		Refresh()
	end))

	const function OnScreenOpenedChanged()
		Blur.Enabled = Screen.Enabled
		if not Screen.Enabled then
			OddsHandle.CloseDetails()
			ClosePicker()
			ToastHandle.Toast.Visible = false
			return
		end
		for _, OtherName: string in ipairs(DISMISSED_SCREENS_ON_OPEN) do
			const OtherGui = playerGui:FindFirstChild(OtherName)
			if OtherGui and OtherGui:IsA("ScreenGui") then
				OtherGui.Enabled = false
			end
		end
	end

	Scope:Add(Screen:GetPropertyChangedSignal("Enabled"):Connect(OnScreenOpenedChanged))
	for _, AttributeName: string in ipairs(WATCHED_PLAYER_ATTRIBUTES) do
		Scope:Add(LocalPlayer:GetAttributeChangedSignal(AttributeName):Connect(Refresh))
	end

	Scope:Add(Players.PlayerAdded:Connect(GiftHandle.RebuildPlayers))
	Scope:Add(Players.PlayerRemoving:Connect(function()
		task.defer(function()
			if not IsDestroyed then
				GiftHandle.RebuildPlayers()
			end
		end)
	end))
	GiftHandle.RebuildPlayers()

	const function Hide()
		Screen.Enabled = false
	end

	const BackEvent = Scope:Add(Instance.new("BindableEvent"), "Destroy") :: BindableEvent
	BackEvent.Name, BackEvent.Parent = "ControllerBack", Screen
	Scope:Add(BackEvent.Event:Connect(function()
		if OddsHandle.Details.Visible then
			OddsHandle.CloseDetails()
		elseif GiftHandle.Overlay.Visible then
			ClosePicker()
		else
			Hide()
		end
	end))
	Scope:Add(CloseButton.Activated:Connect(Hide))

	const function ResizeAll()
		RobuxShopCatalogHelper.resizeCatalog(ShopFrame, BannerList, CatalogUi)
	end
	Scope:Add(BannerList:GetPropertyChangedSignal("AbsoluteSize"):Connect(ResizeAll))
	const ScaleNode = ShopFrame:FindFirstChildOfClass("UIScale")
	if ScaleNode then
		Scope:Add(ScaleNode:GetPropertyChangedSignal("Scale"):Connect(ResizeAll))
	end

	ResizeAll()
	Refresh()
	OnScreenOpenedChanged()

	const function Destroy()
		if not IsDestroyed then
			IsDestroyed = true
			Scope:Destroy()
		end
	end
	Scope:Add(Screen.Destroying:Connect(Destroy))
	Scope:Add(Screen.AncestryChanged:Connect(function()
		if Screen.Parent ~= playerGui then
			Destroy()
		end
	end))

	return Destroy
end

return RobuxShop
