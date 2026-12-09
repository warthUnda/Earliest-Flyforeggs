--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const UserInputService = game:GetService("UserInputService") :: UserInputService

-- Static References --
const Packages = ReplicatedStorage:WaitForChild("Packages") :: Folder
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const UiCore = Shared:WaitForChild("Utilities"):WaitForChild("UI"):WaitForChild("Core") :: Folder

-- Libraries --
const Charm = require(Packages:WaitForChild("Charm"))
const RusticAssets = require(UiCore:WaitForChild("RusticAssets"))

-- Configs --
const DAILY_SCROLLER = "DailyRewardsFrame.DailyContainerImage.ScrollFrame.ScrollingFrame"

export type PopupState = {
	message: string,
	confirm: boolean,
}

export type CodeResult = {
	ok: boolean,
	message: string,
}

-- Tables --
const UtilityUiCommonHelper = {
	DAILY_SCROLLER = DAILY_SCROLLER,
}

-- Local Functions --
const function BuildRequiredMap(): { [string]: { string } }
	const RequiredMap: { [string]: { string } } = {
		CodeGui = { "CodeFrame.CodeImage.CodeTextBox", "CodeFrame.CodeImage.OkayButton", "CodeFrame.CloseFrame.CloseButton" },
		DailyRewardsGui = {},
		GenericPopupGui = {
			"GenericPopupFrame.Artwork",
			"GenericPopupFrame.GenericPopupLabel.GenericPopupText",
			"GenericPopupFrame.OKFrame.OKButton",
			"GenericPopupFrame.YesNoFrame.YesButton",
			"GenericPopupFrame.YesNoFrame.NoButton",
		},
		SettingsButtonGui = { "SettingsButtonFrame.SettingsButton" },
		SettingsGui = { "SettingsFrame.Artwork", "SettingsFrame.CodesButton.Caption", "SettingsFrame.DailyRewardsButton.Caption" },
	}
	for _, RowName: string in ipairs({ "MusicRow", "SfxRow", "OtherPetsRow", "OwnPetsRow" }) do
		const RowChildren = if RowName == "MusicRow" or RowName == "SfxRow"
			then { "Title", "Description", "Value", "Track", "Thumb" }
			else { "Title", "State", "Toggle.Knob" }
		for _, ChildPath: string in ipairs(RowChildren) do
			table.insert(RequiredMap.SettingsGui, "SettingsFrame." .. RowName .. "." .. ChildPath)
		end
	end
	for DayIndex = 1, 7 do
		const CardBase = DAILY_SCROLLER .. "." .. (if DayIndex == 1 then "DailyFrame" else `DailyFrame{DayIndex}`) .. ".ImageButton"
		for _, ChildName: string in ipairs({ "TextLabel", "RewardImage", "DimLayer" }) do
			table.insert(RequiredMap.DailyRewardsGui, CardBase .. "." .. ChildName)
		end
	end
	return RequiredMap
end

UtilityUiCommonHelper.REQUIRED = BuildRequiredMap()

-- Functions --

-- ============================================================================
-- 1. TREE LOOKUPS & SHARED WIDGET BINDINGS
-- ============================================================================

--[=[
	Returns the dot-separated path to a daily reward card ImageButton for day 1..7.
	@param day 1-based day index.
	@return Dot-delimited descendant path.
]=]
function UtilityUiCommonHelper.dailyCardPath(day: number): string
	return DAILY_SCROLLER .. "." .. (if day == 1 then "DailyFrame" else `DailyFrame{day}`) .. ".ImageButton"
end

--[=[
	Traverses a dot-delimited child path starting from root.
	@param root Starting Instance or nil.
	@param path Dot-delimited child names.
	@return Resolved descendant Instance or nil.
]=]
function UtilityUiCommonHelper.findPath(root: Instance?, path: string): Instance?
	local Current: Instance? = root
	for Segment in string.gmatch(path, "[^.]+") do
		Current = if Current then Current:FindFirstChild(Segment) else nil
	end
	return Current
end

--[=[
	Attaches or creates a UtilityCloseButton inside parent and connects its Activated signal.
	@param parent Frame hosting the close button.
	@param cleanup Owning Janitor.
	@param callback Close activation callback.
]=]
function UtilityUiCommonHelper.attachCloseButton(parent: Instance, cleanup: any, callback: () -> ())
	const Existing = parent:FindFirstChild("UtilityCloseButton")
	if Existing and Existing:IsA("GuiButton") then
		cleanup:Add(Existing.Activated:Connect(callback))
		return
	end
	const Button = Instance.new("ImageButton")
	Button.Name = "UtilityCloseButton"
	Button.Image, Button.HoverImage, Button.PressedImage = RusticAssets.Close, RusticAssets.CloseHover, RusticAssets.ClosePressed
	Button.BackgroundTransparency, Button.ScaleType = 1, Enum.ScaleType.Fit
	Button.AnchorPoint, Button.Position, Button.Size = Vector2.new(1, 0), UDim2.fromScale(1, 0), UDim2.fromOffset(48, 52)
	Button.ZIndex, Button.Parent = 10, parent
	cleanup:Add(Button, "Destroy")
	cleanup:Add(Button.Activated:Connect(callback))
end

--[=[
	Connects Activated on a dot-path GuiButton descendant if present.
	@param gui Root ScreenGui.
	@param owned Owning Janitor.
	@param path Dot-delimited button path.
	@param callback Activation callback.
]=]
function UtilityUiCommonHelper.bindClick(gui: ScreenGui, owned: any, path: string, callback: () -> ())
	const Target = UtilityUiCommonHelper.findPath(gui, path)
	if Target and Target:IsA("GuiButton") then
		owned:Add(Target.Activated:Connect(callback))
	end
end

-- ============================================================================
-- 2. CODE, POPUP & SETTINGS-BUTTON SCREEN BINDERS
-- ============================================================================

--[=[
	Binds touch hit-sizing and code submission handlers on CodeGui.
	@param gui CodeGui ScreenGui.
	@param owned Screen Janitor.
	@param onClose Close callback.
	@param onEmptyCode Callback invoked when user submits whitespace/empty text.
	@param onSubmitCode Callback dispatching code redemption.
]=]
function UtilityUiCommonHelper.bindCodeScreen(
	gui: ScreenGui,
	owned: any,
	onClose: () -> (),
	onEmptyCode: () -> (),
	onSubmitCode: (code: string, onApplied: (result: CodeResult) -> ()) -> ()
)
	gui.Enabled = false
	const InputNode = UtilityUiCommonHelper.findPath(gui, "CodeFrame.CodeImage.CodeTextBox")
	const SubmitNode = UtilityUiCommonHelper.findPath(gui, "CodeFrame.CodeImage.OkayButton")
	const InputBox: TextBox? = if InputNode and InputNode:IsA("TextBox") then InputNode else nil
	const SubmitButton: GuiObject? = if SubmitNode and SubmitNode:IsA("GuiObject") then SubmitNode else nil
	const CodeFrameNode = gui:FindFirstChild("CodeFrame")

	if InputBox and SubmitButton and CodeFrameNode and CodeFrameNode:IsA("GuiObject") then
		const OriginalLayouts = {
			[InputBox :: GuiObject] = { position = InputBox.Position, size = InputBox.Size },
			[SubmitButton] = { position = SubmitButton.Position, size = SubmitButton.Size },
		}
		const OrderedItems = { SubmitButton, InputBox :: GuiObject }
		const function FitCode()
			const ScaleFactor = CodeFrameNode.AbsoluteSize.X / math.max(1, CodeFrameNode.Size.X.Offset)
			for Item, SavedLayout in pairs(OriginalLayouts) do
				Item.Position, Item.Size = SavedLayout.position, SavedLayout.size
			end
			if UserInputService.TouchEnabled and ScaleFactor > 0 and ScaleFactor < 1 then
				const HitHeight, Gap = math.ceil(44 / ScaleFactor), math.ceil(6 / ScaleFactor)
				local Bottom = CodeFrameNode.Size.Y.Offset - Gap
				for _, Item: GuiObject in ipairs(OrderedItems) do
					const SavedLayout = OriginalLayouts[Item]
					Item.Position = UDim2.new(SavedLayout.position.X.Scale, SavedLayout.position.X.Offset, 0, Bottom - HitHeight)
					Item.Size = UDim2.new(SavedLayout.size.X.Scale, SavedLayout.size.X.Offset, 0, HitHeight)
					Bottom -= HitHeight + Gap
				end
			end
		end
		owned:Add(CodeFrameNode:GetPropertyChangedSignal("AbsoluteSize"):Connect(FitCode))
		owned:Add(UserInputService:GetPropertyChangedSignal("TouchEnabled"):Connect(FitCode))
		FitCode()
	end

	const function Redeem()
		if not InputBox then
			return
		end
		const Submitted = InputBox.Text
		const Trimmed = string.match(Submitted, "^%s*(.-)%s*$") or ""
		if Trimmed == "" then
			onEmptyCode()
			return
		end
		onSubmitCode(Trimmed, function(Result: CodeResult)
			if Result.ok and InputBox.Parent and InputBox.Text == Submitted then
				InputBox.Text = ""
			end
		end)
	end

	UtilityUiCommonHelper.bindClick(gui, owned, "CodeFrame.CodeImage.OkayButton", Redeem)
	UtilityUiCommonHelper.bindClick(gui, owned, "CodeFrame.CloseFrame.CloseButton", onClose)
	if InputBox then
		owned:Add(InputBox.FocusLost:Connect(function(EnterPressed: boolean)
			if EnterPressed then
				Redeem()
			end
		end))
	end
end

--[=[
	Binds notice/confirmation rendering and button touch-sizing on GenericPopupGui.
	@param gui GenericPopupGui ScreenGui.
	@param owned Screen Janitor.
	@param popupAtom Charm atom holding PopupState?.
	@param finishConfirmation Callback resolving confirmation state.
]=]
function UtilityUiCommonHelper.bindGenericPopupScreen(
	gui: ScreenGui,
	owned: any,
	popupAtom: any,
	finishConfirmation: (accepted: boolean) -> ()
)
	gui.Enabled, gui.DisplayOrder = false, 100
	const PopupFrame = gui:FindFirstChild("GenericPopupFrame") :: Frame
	const Artwork = PopupFrame:FindFirstChild("Artwork") :: ImageLabel
	const OkFrame = PopupFrame:FindFirstChild("OKFrame") :: GuiObject
	const YesNoFrame = PopupFrame:FindFirstChild("YesNoFrame") :: GuiObject
	const LabelNode = UtilityUiCommonHelper.findPath(gui, "GenericPopupFrame.GenericPopupLabel.GenericPopupText")

	const function RenderPopup(State: PopupState?)
		if not State then
			return
		end
		if LabelNode and LabelNode:IsA("TextBox") then
			LabelNode.Text, LabelNode.TextEditable, LabelNode.ClearTextOnFocus = State.message, false, false
		elseif LabelNode and LabelNode:IsA("TextLabel") then
			LabelNode.Text = State.message
		end
		Artwork.Image = if State.confirm then RusticAssets.Confirm else RusticAssets.Notice
		OkFrame.Visible, YesNoFrame.Visible, PopupFrame.Visible = not State.confirm, State.confirm, true
	end

	owned:Add(Charm.subscribe(popupAtom, RenderPopup), true)
	RenderPopup(popupAtom())
	UtilityUiCommonHelper.attachCloseButton(PopupFrame, owned, function()
		finishConfirmation(false)
	end)

	const OkButton = OkFrame:FindFirstChild("OKButton") :: GuiObject
	const YesButton = YesNoFrame:FindFirstChild("YesButton") :: GuiObject
	const NoButton = YesNoFrame:FindFirstChild("NoButton") :: GuiObject
	const SavedSizes = { [OkButton] = OkButton.Size, [YesButton] = YesButton.Size, [NoButton] = NoButton.Size }

	const function FitPopupActions()
		const ScaleFactor = PopupFrame.AbsoluteSize.Y / math.max(1, PopupFrame.Size.Y.Offset)
		if ScaleFactor <= 0 then
			return
		end
		const MinHitHeight = math.ceil(44 / ScaleFactor)
		for ButtonObj, OriginalSize: UDim2 in pairs(SavedSizes) do
			ButtonObj.Size = UDim2.new(OriginalSize.X.Scale, OriginalSize.X.Offset, OriginalSize.Y.Scale, math.max(OriginalSize.Y.Offset, MinHitHeight))
		end
	end

	owned:Add(PopupFrame:GetPropertyChangedSignal("AbsoluteSize"):Connect(FitPopupActions))
	owned:Add(function()
		for ButtonObj, OriginalSize: UDim2 in pairs(SavedSizes) do
			ButtonObj.Size = OriginalSize
		end
	end, true)
	FitPopupActions()

	UtilityUiCommonHelper.bindClick(gui, owned, "GenericPopupFrame.OKFrame.OKButton", function()
		finishConfirmation(false)
	end)
	UtilityUiCommonHelper.bindClick(gui, owned, "GenericPopupFrame.YesNoFrame.YesButton", function()
		finishConfirmation(true)
	end)
	UtilityUiCommonHelper.bindClick(gui, owned, "GenericPopupFrame.YesNoFrame.NoButton", function()
		finishConfirmation(false)
	end)
end

--[=[
	Binds safe-inset top-right positioning and artwork overlay on SettingsButtonGui.
	@param gui SettingsButtonGui ScreenGui.
	@param owned Screen Janitor.
	@param onOpenSettings Activation callback opening SettingsGui.
]=]
function UtilityUiCommonHelper.bindSettingsButtonScreen(gui: ScreenGui, owned: any, onOpenSettings: () -> ())
	const ButtonNode = UtilityUiCommonHelper.findPath(gui, "SettingsButtonFrame.SettingsButton")
	if ButtonNode and ButtonNode:IsA("ImageButton") and ButtonNode.Parent and ButtonNode.Parent:IsA("GuiObject") then
		const FrameParent = ButtonNode.Parent
		const OriginalInsets = gui.ScreenInsets
		const FrameAnchor, FramePos, FrameSize = FrameParent.AnchorPoint, FrameParent.Position, FrameParent.Size
		const BtnAnchor, BtnPos, BtnSize = ButtonNode.AnchorPoint, ButtonNode.Position, ButtonNode.Size

		gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
		FrameParent.AnchorPoint, FrameParent.Position, FrameParent.Size = Vector2.new(1, 0), UDim2.new(1, -12, 0, 8), UDim2.fromOffset(70.4, 70.4)
		ButtonNode.AnchorPoint, ButtonNode.Position, ButtonNode.Size = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5), UDim2.fromScale(1, 1)
		ButtonNode.Image, ButtonNode.HoverImage, ButtonNode.PressedImage, ButtonNode.AutoButtonColor = "", "", "", false

		const Art = owned:Add(Instance.new("ImageLabel"), "Destroy") :: ImageLabel
		Art.Name, Art.BackgroundTransparency, Art.Image = "Artwork", 1, RusticAssets.SettingsButton
		Art.AnchorPoint, Art.Position, Art.Size = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5), UDim2.fromOffset(44.8, 44.8)
		Art.ScaleType, Art.ZIndex, Art.Parent = Enum.ScaleType.Fit, ButtonNode.ZIndex + 1, ButtonNode

		owned:Add(function()
			gui.ScreenInsets = OriginalInsets
			FrameParent.AnchorPoint, FrameParent.Position, FrameParent.Size = FrameAnchor, FramePos, FrameSize
			ButtonNode.AnchorPoint, ButtonNode.Position, ButtonNode.Size = BtnAnchor, BtnPos, BtnSize
			ButtonNode.Image, ButtonNode.HoverImage, ButtonNode.PressedImage =
				RusticAssets.SettingsButton, RusticAssets.SettingsButtonHover, RusticAssets.SettingsButtonPressed
		end, true)
	end
	UtilityUiCommonHelper.bindClick(gui, owned, "SettingsButtonFrame.SettingsButton", onOpenSettings)
end

return UtilityUiCommonHelper
