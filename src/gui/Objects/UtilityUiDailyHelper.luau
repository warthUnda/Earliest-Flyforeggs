--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const Packages = ReplicatedStorage:WaitForChild("Packages") :: Folder
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const Utilities = Shared:WaitForChild("Utilities") :: Folder

-- Libraries --
const Charm = require(Packages:WaitForChild("Charm"))
const SystemsConfigs = require(Shared:WaitForChild("SystemsConfigs"))
const DailyRewardRules = require(Utilities:WaitForChild("Economy"):WaitForChild("Core"):WaitForChild("DailyRewardRules"))
const RusticAssets = require(Utilities:WaitForChild("UI"):WaitForChild("Core"):WaitForChild("RusticAssets"))
const UtilityUiCommonHelper = require(script.Parent:WaitForChild("UtilityUiCommonHelper"))

-- Configs --
const PREMIUM_ICON = SystemsConfigs.Monetization.premiumIcon
const CROSS_ANGLES = table.freeze({ -45, 45 })
const CARD_LABEL_SPECS = table.freeze({
	{ Name = "RewardText", PosY = 0.64, Height = 0.17 },
	{ Name = "ClaimStatus", PosY = 0.83, Height = 0.10 },
})

-- Tables --
const UtilityUiDailyHelper = {}

-- Local Functions --
const function ResolveRewardIcon(IconKey: string, IsLocked: boolean): string
	const SourceTable = (if IsLocked then RusticAssets.DailyLocked else RusticAssets) :: { [string]: any }
	const Resolved = SourceTable[IconKey]
	return if type(Resolved) == "string" then Resolved else ""
end

-- Functions --

-- ============================================================================
-- 1. DAILY REWARD CARD RENDERING & SCREEN BINDING
-- ============================================================================

--[=[
	Updates all 7 daily reward cards inside DailyRewardsGui for the current progress and pending claim state.
	@param dailyGui Bound DailyRewardsGui ScreenGui or nil.
	@param state Current DailyRewardRules.Progress or nil.
	@param isDailyPending True while a daily claim RPC is in flight.
	@param hasClaimCallback True when a claimDailyReward handler is configured.
]=]
function UtilityUiDailyHelper.renderDaily(
	dailyGui: ScreenGui?,
	state: DailyRewardRules.Progress?,
	isDailyPending: boolean,
	hasClaimCallback: boolean
)
	if not dailyGui then
		return
	end

	const Available = state ~= nil and DailyRewardRules.claimable(state, Workspace:GetServerTimeNow())
	const CurrentDay = if state then DailyRewardRules.day(state) else 1
	const TotalRewards = #DailyRewardRules.Rewards
	local ClaimedCount = if state then state.claimed % TotalRewards else 0
	if state and state.claimed > 0 and ClaimedCount == 0 and not Available then
		ClaimedCount = TotalRewards
	end

	for DayIndex, RewardDef in ipairs(DailyRewardRules.Rewards) do
		const CardNode = UtilityUiCommonHelper.findPath(dailyGui, UtilityUiCommonHelper.dailyCardPath(DayIndex))
		if not CardNode or not CardNode:IsA("ImageButton") then
			continue
		end

		const TextLabelNode = CardNode:FindFirstChild("TextLabel") :: TextLabel
		const RewardTextNode = CardNode:FindFirstChild("RewardText") :: TextLabel
		const ClaimStatusNode = CardNode:FindFirstChild("ClaimStatus") :: TextLabel
		const RewardImageNode = CardNode:FindFirstChild("RewardImage") :: ImageButton
		const DimLayerNode = CardNode:FindFirstChild("DimLayer") :: GuiObject
		const ClaimedCrossNode = CardNode:FindFirstChild("ClaimedCross") :: GuiObject
		const InnerHighlightNode = CardNode:FindFirstChild("InnerHighlight") :: GuiObject
		const HighlightStroke = InnerHighlightNode:FindFirstChildOfClass("UIStroke")

		const IsCurrent = state ~= nil and CurrentDay == DayIndex and hasClaimCallback
		const IsCardActive = IsCurrent and Available and not isDailyPending
		CardNode.Active, CardNode.Selectable, CardNode.AutoButtonColor = IsCardActive, IsCardActive, false
		TextLabelNode.Text, RewardTextNode.Text = `Day {DayIndex}`, RewardDef.text

		const IsCollected = state ~= nil and DayIndex <= ClaimedCount
		const IsLocked = not (IsCurrent and Available) and not IsCollected
		const ColorArt = CardNode:GetAttribute("DailyColorArtwork")
		CardNode.Image = if IsLocked
			then RusticAssets.DailyLocked.Card
			else (if type(ColorArt) == "string" then ColorArt else CardNode.Image)
		CardNode.HoverImage, CardNode.PressedImage = "", ""
		ClaimedCrossNode.Visible = IsCollected
		TextLabelNode.TextColor3 = if IsLocked then Color3.fromRGB(180, 180, 180) else Color3.fromRGB(86, 55, 35)
		RewardTextNode.TextColor3 = if IsLocked then Color3.fromRGB(180, 180, 180) else Color3.fromRGB(255, 249, 221)

		ClaimStatusNode.Text = if not state
			then "Loading..."
			elseif DayIndex <= ClaimedCount then "Claimed"
			elseif IsCurrent and isDailyPending then "Claiming..."
			elseif IsCardActive then "Claim!"
			elseif IsCurrent then "Tomorrow"
			else "Locked"

		RewardImageNode.Visible = true
		RewardImageNode.Image = if RewardDef.kind == "premiumEgg"
			then PREMIUM_ICON
			else ResolveRewardIcon(RewardDef.icon, IsLocked)
		RewardImageNode.Active, RewardImageNode.Selectable, RewardImageNode.AutoButtonColor =
			IsCardActive, IsCardActive, false

		DimLayerNode.Visible = not IsCardActive
		ClaimStatusNode.BackgroundColor3 = if IsCardActive
			then Color3.fromRGB(90, 151, 57)
			else Color3.fromRGB(77, 65, 51)
		ClaimStatusNode.BackgroundTransparency = if IsCardActive then 0 else 0.15

		if HighlightStroke then
			HighlightStroke.Color = if IsCardActive
				then Color3.fromRGB(224, 255, 176)
				else Color3.fromRGB(255, 244, 213)
			HighlightStroke.Transparency = if IsCardActive then 0.1 else 0.65
		end
	end
end

--[=[
	Initializes card decorations, horizontal scrolling layout, and claim button handlers on DailyRewardsGui.
	@param gui DailyRewardsGui ScreenGui.
	@param owned Screen Janitor.
	@param dailyStateAtom Charm atom holding DailyRewardRules.Progress?.
	@param pendingDailyAtom Charm atom holding daily claim pending flag.
	@param renderCallback Callback invoking renderDaily.
	@param onClose Callback closing DailyRewardsGui.
	@param onClaim Callback requesting claim for day 1..7.
]=]
function UtilityUiDailyHelper.bindDailyScreen(
	gui: ScreenGui,
	owned: any,
	dailyStateAtom: any,
	pendingDailyAtom: any,
	renderCallback: () -> (),
	onClose: () -> (),
	onClaim: (day: number) -> ()
)
	const Scroller = UtilityUiCommonHelper.findPath(gui, UtilityUiCommonHelper.DAILY_SCROLLER) :: ScrollingFrame
	if Scroller.Parent and Scroller.Parent:IsA("GuiObject") then
		Scroller.Parent.ClipsDescendants = true
	end
	Scroller.ScrollingDirection, Scroller.AutomaticCanvasSize = Enum.ScrollingDirection.X, Enum.AutomaticSize.X
	Scroller.CanvasSize = UDim2.fromScale(0, 0)

	local ListLayout = Scroller:FindFirstChildWhichIsA("UIListLayout")
	if not ListLayout then
		const NewLayout = Instance.new("UIListLayout")
		NewLayout.Parent = Scroller
		owned:Add(NewLayout, "Destroy")
		ListLayout = NewLayout
	end
	ListLayout.FillDirection, ListLayout.SortOrder, ListLayout.Padding =
		Enum.FillDirection.Horizontal, Enum.SortOrder.LayoutOrder, UDim.new(0, 10)

	local Padding = Scroller:FindFirstChildWhichIsA("UIPadding")
	if not Padding then
		const NewPadding = owned:Add(Instance.new("UIPadding"), "Destroy") :: UIPadding
		NewPadding.Parent = Scroller
		Padding = NewPadding
	end
	Padding.PaddingLeft, Padding.PaddingRight = UDim.new(0, 6), UDim.new(0, 6)
	Padding.PaddingTop, Padding.PaddingBottom = UDim.new(0, 6), UDim.new(0, 6)

	const function FitDailyCards()
		local ScaleAccumulator = 1
		local Ancestor: Instance? = Scroller
		while Ancestor and Ancestor ~= gui do
			for _, Child: Instance in ipairs(Ancestor:GetChildren()) do
				if Child:IsA("UIScale") then
					ScaleAccumulator *= Child.Scale
				end
			end
			Ancestor = Ancestor.Parent
		end
		const Edge = math.max(
			0,
			Scroller.AbsoluteSize.Y / math.max(ScaleAccumulator, 0.001) - Scroller.ScrollBarThickness - 16
		)
		for DayIndex = 1, 7 do
			const CardButton = UtilityUiCommonHelper.findPath(gui, UtilityUiCommonHelper.dailyCardPath(DayIndex))
			const DailyFrame = if CardButton then CardButton.Parent else nil
			if DailyFrame and DailyFrame:IsA("GuiObject") then
				DailyFrame.LayoutOrder, DailyFrame.Size = DayIndex, UDim2.fromOffset(Edge, Edge)
			end
		end
	end

	owned:Add(Scroller:GetPropertyChangedSignal("AbsoluteSize"):Connect(FitDailyCards))
	owned:Add(Scroller:GetPropertyChangedSignal("ScrollBarThickness"):Connect(FitDailyCards))
	FitDailyCards()

	const DailyFrameRoot = gui:FindFirstChild("DailyRewardsFrame")
	if DailyFrameRoot then
		UtilityUiCommonHelper.attachCloseButton(DailyFrameRoot, owned, onClose)
	end

	for DayIndex = 1, 7 do
		const CardPath = UtilityUiCommonHelper.dailyCardPath(DayIndex)
		const Card = UtilityUiCommonHelper.findPath(gui, CardPath) :: ImageButton
		const TextLabelNode = Card:FindFirstChild("TextLabel") :: TextLabel
		const RewardImageNode = Card:FindFirstChild("RewardImage") :: ImageButton
		const DimLayerNode = Card:FindFirstChild("DimLayer") :: Frame

		Card.AnchorPoint, Card.Position, Card.ScaleType = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5), Enum.ScaleType.Fit
		Card:SetAttribute("HoverTargetParent", false)
		RewardImageNode:SetAttribute("HoverTargetParent", true)
		RewardImageNode.AnchorPoint = Vector2.new(0.5, 0.5)
		if not Card:GetAttribute("DailyColorArtwork") then
			Card:SetAttribute("DailyColorArtwork", Card.Image)
		end

		TextLabelNode.Position, TextLabelNode.Size = UDim2.fromScale(0.08, 0.06), UDim2.fromScale(0.84, 0.14)
		TextLabelNode.TextScaled, TextLabelNode.ZIndex = true, 5
		RewardImageNode.Position, RewardImageNode.Size = UDim2.fromScale(0.5, 0.42), UDim2.fromScale(0.56, 0.40)
		RewardImageNode.ScaleType, RewardImageNode.ZIndex = Enum.ScaleType.Fit, 3
		DimLayerNode.BackgroundColor3, DimLayerNode.BackgroundTransparency = Color3.new(0, 0, 0), 0.4

		const DimCorner = owned:Add(Instance.new("UICorner"), "Destroy") :: UICorner
		DimCorner.CornerRadius, DimCorner.Parent = UDim.new(0.055, 0), DimLayerNode

		const Highlight = owned:Add(Instance.new("Frame"), "Destroy") :: Frame
		Highlight.Name, Highlight.BackgroundTransparency = "InnerHighlight", 1
		Highlight.Position, Highlight.Size = UDim2.fromScale(0.035, 0.035), UDim2.fromScale(0.93, 0.93)
		Highlight.ZIndex, Highlight.Parent = 4, Card

		const HighlightCorner = Instance.new("UICorner")
		HighlightCorner.CornerRadius, HighlightCorner.Parent = UDim.new(0.045, 0), Highlight
		const HighlightStroke = Instance.new("UIStroke")
		HighlightStroke.Thickness, HighlightStroke.Parent = 1.5, Highlight

		local CreatedClaimStatus: TextLabel? = nil
		for _, Spec in ipairs(CARD_LABEL_SPECS) do
			const Label = owned:Add(Instance.new("TextLabel"), "Destroy") :: TextLabel
			Label.Name, Label.BackgroundTransparency, Label.TextScaled = Spec.Name, 1, true
			Label.Position, Label.Size = UDim2.fromScale(0.09, Spec.PosY), UDim2.fromScale(0.82, Spec.Height)
			Label.FontFace, Label.TextColor3 = TextLabelNode.FontFace, Color3.fromRGB(255, 249, 221)
			Label.TextStrokeColor3, Label.TextStrokeTransparency = Color3.fromRGB(56, 33, 18), 0
			Label.ZIndex, Label.Parent = 5, Card
			if Spec.Name == "ClaimStatus" then
				CreatedClaimStatus = Label
			end
		end

		const ClaimStatus = (CreatedClaimStatus or Card:FindFirstChild("ClaimStatus")) :: TextLabel
		ClaimStatus.Position, ClaimStatus.Size = UDim2.fromScale(0.12, 0.82), UDim2.fromScale(0.76, 0.12)

		if string.find(DailyRewardRules.Rewards[DayIndex].kind, "Boost") then
			const Badge = owned:Add(ClaimStatus:Clone(), "Destroy") :: TextLabel
			Badge.Name, Badge.Text, Badge.BackgroundTransparency = "Multiplier", "2×", 1
			Badge.Position, Badge.Size, Badge.Parent = UDim2.fromScale(0.57, 0.42), UDim2.fromScale(0.28, 0.19), Card
		end

		const StatusCorner = Instance.new("UICorner")
		StatusCorner.CornerRadius, StatusCorner.Parent = UDim.new(0.25, 0), ClaimStatus

		const Cross = owned:Add(Instance.new("Frame"), "Destroy") :: Frame
		Cross.Name, Cross.BackgroundTransparency = "ClaimedCross", 1
		Cross.AnchorPoint, Cross.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.48)
		Cross.Size, Cross.ZIndex, Cross.Parent = UDim2.fromScale(0.88, 0.88), 7, Card

		for _, Angle: number in ipairs(CROSS_ANGLES) do
			const Bar = Instance.new("Frame")
			Bar.AnchorPoint, Bar.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
			Bar.Size, Bar.Rotation, Bar.BorderSizePixel = UDim2.fromScale(1, 0.11), Angle, 0
			Bar.BackgroundColor3, Bar.ZIndex, Bar.Parent = Color3.fromRGB(241, 57, 50), 7, Cross
			const BarCorner = Instance.new("UICorner")
			BarCorner.CornerRadius, BarCorner.Parent = UDim.new(0.5, 0), Bar
			const BarStroke = Instance.new("UIStroke")
			BarStroke.Color, BarStroke.Thickness, BarStroke.Parent = Color3.fromRGB(75, 17, 14), 2.5, Bar
		end

		const function ClaimThisDay()
			onClaim(DayIndex)
		end
		UtilityUiCommonHelper.bindClick(gui, owned, CardPath, ClaimThisDay)
		UtilityUiCommonHelper.bindClick(gui, owned, CardPath .. ".RewardImage", ClaimThisDay)
	end

	owned:Add(Charm.subscribe(dailyStateAtom, renderCallback), true)
	owned:Add(Charm.subscribe(pendingDailyAtom, renderCallback), true)
	renderCallback()
end

return UtilityUiDailyHelper
