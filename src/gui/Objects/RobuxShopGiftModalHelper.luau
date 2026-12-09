--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players

-- Libraries --
const RobuxShopWidgetsHelper = require(script.Parent:WaitForChild("RobuxShopWidgetsHelper"))

-- Configs --
const SHOP_ART = RobuxShopWidgetsHelper.SHOP_ART

export type GiftPickerHandle = {
	Overlay: TextButton,
	ModalTitle: TextLabel,
	RecipientList: ScrollingFrame,
	RebuildPlayers: () -> (),
	ResizeRecipients: () -> (),
}

-- Tables --
const RobuxShopGiftModalHelper = {}

-- Functions --

-- ============================================================================
-- 1. GIFT RECIPIENT PICKER MODAL
-- ============================================================================

--[=[
	Constructs the GiftPicker modal overlay and server player recipient list.
	@param screen ShopGui ScreenGui.
	@param player LocalPlayer.
	@param scope Root Janitor.
	@param recipients Sub-Janitor owning dynamically rebuilt player rows.
	@param isDestroyed Query returning true after controller teardown.
	@param onCancel Callback closing the gift picker.
	@param onSelectRecipient Callback invoked with chosen recipient Player.
	@param onRefresh Callback refreshing offer and recipient select button states.
	@return GiftPickerHandle.
]=]
function RobuxShopGiftModalHelper.buildGiftPickerModal(
	screen: ScreenGui,
	player: Player,
	scope: any,
	recipients: any,
	isDestroyed: () -> boolean,
	onCancel: () -> (),
	onSelectRecipient: (other: Player) -> (),
	onRefresh: () -> ()
): GiftPickerHandle
	const Overlay = scope:Add(Instance.new("TextButton")) :: TextButton
	Overlay.Name, Overlay.Text, Overlay.Modal, Overlay.Visible = "GiftPicker", "", true, false
	Overlay.BackgroundColor3, Overlay.BackgroundTransparency = Color3.new(), 0.25
	Overlay.Size, Overlay.ZIndex, Overlay.Parent = UDim2.fromScale(1, 1), 50, screen

	const Modal = Instance.new("Frame")
	Modal.Name, Modal.BackgroundTransparency, Modal.ZIndex = "Window", 1, Overlay.ZIndex + 1
	Modal.AnchorPoint, Modal.Position, Modal.Size = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5), UDim2.fromScale(0.9, 0.88)
	Modal.Parent = Overlay

	const ModalLimit = Instance.new("UISizeConstraint")
	ModalLimit.MaxSize, ModalLimit.Parent = Vector2.new(800, 640), Modal

	const ModalSkin = RobuxShopWidgetsHelper.createImage(Modal, "FigmaWindow", SHOP_ART.window, UDim2.new(), UDim2.fromScale(1, 1))
	ModalSkin.ScaleType, ModalSkin.SliceCenter = Enum.ScaleType.Slice, Rect.new(80, 128, 720, 560)

	const HeaderGift = RobuxShopWidgetsHelper.createImage(Modal, "HeaderGift", SHOP_ART.gift, UDim2.new(0.08, 0, 0, 24), UDim2.fromOffset(53, 53))
	const Heading = RobuxShopWidgetsHelper.createLabel(Modal, "Gift Player", UDim2.new(0.17, 0, 0, 16), UDim2.new(0.64, -8, 0, 65), 45)
	Heading.Name = "Heading"

	const ModalTitle = RobuxShopWidgetsHelper.createLabel(Modal, "Choose who receives your gift", UDim2.fromOffset(40, 103), UDim2.new(1, -80, 0, 28), 20)
	ModalTitle.Name, ModalTitle.TextColor3, ModalTitle.TextStrokeTransparency = "Offer", Color3.fromRGB(107, 74, 50), 1

	const CancelButton = RobuxShopWidgetsHelper.createButton(
		Modal, "Cancel", "X", Color3.fromRGB(244, 111, 77), Color3.fromRGB(206, 70, 47)
	)
	CancelButton.Position, CancelButton.Size = UDim2.new(1, -59, 0, 51), UDim2.fromOffset(54, 54)
	scope:Add(CancelButton.Activated:Connect(onCancel))

	const RecipientList = Instance.new("ScrollingFrame")
	RecipientList.Name, RecipientList.BackgroundTransparency, RecipientList.BorderSizePixel = "Players", 1, 0
	RecipientList.Position, RecipientList.Size = UDim2.fromOffset(34, 143), UDim2.new(1, -68, 1, -166)
	RecipientList.AutomaticCanvasSize, RecipientList.CanvasSize = Enum.AutomaticSize.Y, UDim2.new()
	RecipientList.ScrollBarThickness, RecipientList.ZIndex, RecipientList.Parent = 5, Modal.ZIndex + 1, Modal

	const RecipientLayout = Instance.new("UIListLayout")
	RecipientLayout.Padding, RecipientLayout.Parent = UDim.new(0, 12), RecipientList

	const EmptyRecipients = RobuxShopWidgetsHelper.createLabel(
		Modal, "No other players in this server", UDim2.new(0, 40, 0.5, 20), UDim2.new(1, -80, 0, 72), 27
	)
	EmptyRecipients.Name = "EmptyRecipients"
	EmptyRecipients.TextColor3, EmptyRecipients.TextStrokeTransparency = Color3.fromRGB(107, 74, 50), 1

	const EmptyIcon = RobuxShopWidgetsHelper.createImage(
		EmptyRecipients, "GiftArt", SHOP_ART.gift, UDim2.new(0.5, -44, 0, -100), UDim2.fromOffset(88, 88)
	)
	EmptyIcon.ImageColor3, EmptyIcon.ImageTransparency = Color3.fromRGB(153, 132, 94), 0.3

	const EmptyHint = RobuxShopWidgetsHelper.createLabel(
		EmptyRecipients, "Invite a friend to send a gift", UDim2.fromOffset(0, 72), UDim2.fromScale(1, 0.45), 19
	)
	EmptyHint.TextColor3, EmptyHint.TextStrokeTransparency = Color3.fromRGB(135, 99, 71), 1

	const function ResizeRecipients()
		const IsSmall, IsShort = RecipientList.AbsoluteSize.X < 440, Modal.AbsoluteSize.Y < 420
		HeaderGift.Position = UDim2.fromOffset(if IsSmall or IsShort then 24 else 77, if IsShort then 12 else 24)
		const GiftSize = if IsShort or IsSmall then 40 else 53
		HeaderGift.Size = UDim2.fromOffset(GiftSize, GiftSize)
		Heading.Position = UDim2.fromOffset(if IsSmall or IsShort then 76 else 145, if IsShort then 6 else 16)
		Heading.Size = UDim2.new(1, if IsSmall or IsShort then -150 else -235, 0, if IsShort then 48 else 65)
		ModalTitle.Position = UDim2.fromOffset(if IsShort then 24 else 40, if IsShort then 60 else 103)
		ModalTitle.Size = UDim2.new(1, if IsShort then -48 else -80, 0, 28)
		CancelButton.Position = UDim2.new(1, if IsShort then -36 else -59, 0, if IsShort then 32 else 51)
		CancelButton.Size = UDim2.fromOffset(if IsShort then 48 else 54, if IsShort then 48 else 54)
		RecipientList.Position = UDim2.fromOffset(if IsShort then 18 else 34, if IsShort then 96 else 143)
		RecipientList.Size = UDim2.new(1, if IsShort then -36 else -68, 1, if IsShort then -112 else -166)
		EmptyRecipients.Position = if IsShort then UDim2.new(0, 24, 0.5, -12) else UDim2.new(0, 40, 0.5, 20)
		EmptyRecipients.Size = UDim2.new(1, if IsShort then -48 else -80, 0, if IsShort then 36 else 72)
		EmptyIcon.Visible = not IsShort
		EmptyHint.Position = UDim2.fromOffset(0, if IsShort then 36 else 72)

		const IsStacked = IsSmall and not IsShort
		const RowHeight = if IsStacked then 138 elseif IsShort then 88 else 106
		const AvatarSize = if IsShort then 56 elseif IsSmall then 64 else 82
		const SelectWidth = if IsShort then 110 elseif IsSmall then 90 else 171

		for _, Child: Instance in ipairs(RecipientList:GetChildren()) do
			if not Child:IsA("Frame") then
				continue
			end
			Child.Size = UDim2.new(1, -8, 0, RowHeight)
			const Avatar = Child:FindFirstChild("Avatar")
			if Avatar and Avatar:IsA("GuiObject") then
				Avatar.Position = UDim2.fromOffset(12, if IsStacked then 14 else (RowHeight - AvatarSize) / 2)
				const FinalAvatar = if IsStacked then 52 else AvatarSize
				Avatar.Size = UDim2.fromOffset(FinalAvatar, FinalAvatar)
			end
			for _, FieldName: string in ipairs({ "DisplayName", "Username" }) do
				const NameNode = Child:FindFirstChild(FieldName)
				if NameNode and NameNode:IsA("GuiObject") then
					NameNode.Position = UDim2.fromOffset(if IsStacked then 78 else AvatarSize + 26, if FieldName == "DisplayName" then 14 else 50)
					const WidthDelta = if IsStacked then -90 else -AvatarSize - SelectWidth - 56
					NameNode.Size = UDim2.new(1, WidthDelta, 0, if FieldName == "DisplayName" then 32 else 26)
				end
			end
			const SelectBtn = Child:FindFirstChild("Select")
			if SelectBtn and SelectBtn:IsA("GuiObject") then
				SelectBtn.Position = if IsStacked
					then UDim2.new(0.5, 0, 0, 106)
					else UDim2.new(1, -SelectWidth / 2 - 16, 0, RowHeight / 2)
				SelectBtn.Size = if IsStacked
					then UDim2.new(1, -24, 0, 44)
					else UDim2.fromOffset(SelectWidth, if IsShort then 44 else 56)
			end
		end
	end

	scope:Add(RecipientList:GetPropertyChangedSignal("AbsoluteSize"):Connect(ResizeRecipients))
	scope:Add(Modal:GetPropertyChangedSignal("AbsoluteSize"):Connect(ResizeRecipients))

	const function RebuildPlayers()
		recipients:Cleanup()
		local OtherCount = 0
		for _, OtherPlayer: Player in ipairs(Players:GetPlayers()) do
			if OtherPlayer == player then
				continue
			end
			OtherCount += 1
			const RowFrame = recipients:Add(Instance.new("Frame")) :: Frame
			RowFrame.Name, RowFrame.Size = tostring(OtherPlayer.UserId), UDim2.new(1, -8, 0, 106)
			RowFrame.ZIndex, RowFrame.BackgroundTransparency, RowFrame.Parent = RecipientList.ZIndex + 1, 1, RecipientList

			const Skin = RobuxShopWidgetsHelper.createImage(RowFrame, "FigmaRow", SHOP_ART.row, UDim2.new(), UDim2.fromScale(1, 1))
			Skin.ScaleType, Skin.SliceCenter = Enum.ScaleType.Slice, Rect.new(25, 25, 707, 81)

			const Avatar = RobuxShopWidgetsHelper.createImage(RowFrame, "Avatar", "", UDim2.fromOffset(6, 6), UDim2.fromOffset(64, 64))
			Avatar:SetAttribute("TransientArtwork", true)
			Avatar.ZIndex += 1

			const DisplayLabel = RobuxShopWidgetsHelper.createLabel(RowFrame, OtherPlayer.DisplayName, UDim2.new(), UDim2.new(), 29)
			DisplayLabel.Name, DisplayLabel.TextXAlignment = "DisplayName", Enum.TextXAlignment.Left
			DisplayLabel.TextStrokeTransparency, DisplayLabel.TextColor3 = 1, Color3.fromRGB(98, 66, 46)

			const UserLabel = RobuxShopWidgetsHelper.createLabel(RowFrame, `@{OtherPlayer.Name}`, UDim2.new(), UDim2.new(), 20)
			UserLabel.Name, UserLabel.TextXAlignment = "Username", Enum.TextXAlignment.Left
			UserLabel.TextStrokeTransparency, UserLabel.TextColor3 = 1, Color3.fromRGB(98, 66, 46)

			const SelectButton = RobuxShopWidgetsHelper.createButton(
				RowFrame, "Select", "Select", Color3.fromRGB(153, 228, 105), Color3.fromRGB(84, 177, 61)
			)
			SelectButton.Position, SelectButton.Size, SelectButton.Active = UDim2.new(1, -51, 0, 38), UDim2.fromOffset(86, 44), false

			recipients:Add(SelectButton.Activated:Connect(function()
				if SelectButton.Active then
					onSelectRecipient(OtherPlayer)
				end
			end))

			recipients:Add(task.defer(function()
				const Ok, Thumbnail = pcall(
					Players.GetUserThumbnailAsync, Players, OtherPlayer.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size100x100
				)
				if not isDestroyed() and Avatar.Parent and Ok then
					Avatar.Image = Thumbnail
				end
			end), true)
		end

		EmptyRecipients.Visible = OtherCount == 0
		ResizeRecipients()
		onRefresh()
	end

	return {
		Overlay = Overlay,
		ModalTitle = ModalTitle,
		RecipientList = RecipientList,
		RebuildPlayers = RebuildPlayers,
		ResizeRecipients = ResizeRecipients,
	}
end

return RobuxShopGiftModalHelper
