--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const TweenService = game:GetService("TweenService") :: TweenService

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const EconomyCoreFolder = SharedFolder:WaitForChild("Utilities"):WaitForChild("Economy"):WaitForChild("Core") :: Folder

-- Libraries --
const NumberFormat = require(EconomyCoreFolder:WaitForChild("NumberFormat"))

-- Configs --
export type Currency = "coins" | "luck"
export type RewardKind = Currency | "premiumEgg" | "luckBoost"

const EGG_ICON_SIZE = 112

-- Tables --
const RewardHandoffHelper = {
	EGG_ICON_SIZE = EGG_ICON_SIZE,
}

-- Functions --

-- ============================================================================
-- 1. TARGET TRACKER LOOKUP, BADGE CLONING & FADE TWEENS
-- ============================================================================

--[=[
	Locates the live HUD `GuiObject` tracker destination for a reward handoff badge.
	@param playerGui PlayerGui -- Local player's `PlayerGui`.
	@param currencyKind RewardKind -- Target reward badge category.
	@return GuiObject? -- Destination tracker `GuiObject`, or nil if unmounted.
]=]
function RewardHandoffHelper.resolveTargetTracker(playerGui: PlayerGui, currencyKind: RewardKind): GuiObject?
	if currencyKind == "premiumEgg" then
		const InventoryGui = playerGui:FindFirstChild("PetInventoryGui")
		const Toolbar = if InventoryGui then InventoryGui:FindFirstChild("PetBar") else nil
		const Slots = if Toolbar then Toolbar:FindFirstChild("Pets") else nil
		const RainbowSlot = if Slots then Slots:FindFirstChild("RainbowEgg") else nil
		const Icon = if RainbowSlot then RainbowSlot:FindFirstChild("Icon") else nil
		return if Icon and Icon:IsA("GuiObject") then Icon else nil
	end

	const OverviewGui = playerGui:FindFirstChild("StationOverviewGui")
	const TrackerName = if currencyKind == "coins" then "CashTracker" else "LuckTracker"
	const Tracker = if OverviewGui then OverviewGui:FindFirstChild(TrackerName) else nil
	return if Tracker and Tracker:IsA("GuiObject") then Tracker else nil
end

--[=[
	Clones and formats the floating earned reward badge and its attached `UIScale`.
	@param targetTracker GuiObject -- Source HUD tracker template.
	@param currencyKind RewardKind -- Reward badge category.
	@param amount number -- Reward numeric amount.
	@param verticalOffset number -- Initial Y pixel offset from screen center.
	@return (GuiObject, UIScale) -- Configured floating badge clone and scale instance.
]=]
function RewardHandoffHelper.buildFloatingClone(
	targetTracker: GuiObject,
	currencyKind: RewardKind,
	amount: number,
	verticalOffset: number
): (GuiObject, UIScale)
	const IsEgg = currencyKind == "premiumEgg"
	const RewardClone = targetTracker:Clone()
	RewardClone.Name = "Earned"
	RewardClone.AnchorPoint = Vector2.new(0.5, 0.5)
	RewardClone.Visible = true
	RewardClone.Position = UDim2.new(0.5, 0, 0.5, verticalOffset)
	RewardClone.Active = false
	RewardClone.Size = if IsEgg then UDim2.fromOffset(EGG_ICON_SIZE, EGG_ICON_SIZE) else UDim2.fromOffset(0, 58)
	RewardClone.AutomaticSize = if IsEgg then Enum.AutomaticSize.None else Enum.AutomaticSize.X

	const Toast = RewardClone:FindFirstChild("RunGain")
	if Toast then
		Toast:Destroy()
	end

	const Padding = Instance.new("UIPadding")
	Padding.PaddingRight = UDim.new(0, 8)
	Padding.Parent = RewardClone

	const ScaleNode = RewardClone:FindFirstChildOfClass("UIScale") or Instance.new("UIScale")
	ScaleNode.Parent = RewardClone

	if not IsEgg then
		const AmountLabel = RewardClone:FindFirstChild("Amount") :: TextLabel
		const SizeConstraint = AmountLabel:FindFirstChildOfClass("UITextSizeConstraint")
		if SizeConstraint then
			SizeConstraint:Destroy()
		end
		AmountLabel.TextScaled = false
		AmountLabel.TextSize = 38
		AmountLabel.Size = UDim2.new(0, 0, 1, -6)
		AmountLabel.AutomaticSize = Enum.AutomaticSize.X
		AmountLabel.Text = if currencyKind == "coins"
			then "+$" .. NumberFormat(amount, 0, 1)
			elseif currencyKind == "luckBoost" then `2× Luck · {math.ceil(amount / 60)} min`
			else "+" .. NumberFormat(amount / 10, 1, 1) .. " Luck"
	end

	return RewardClone, ScaleNode
end

--[=[
	Starts arrival fade-out tweens across all text, image, and stroke descendants of a floating reward badge.
	@param ownedCleanup any -- Janitor owning the active handoff tweens.
	@param visuals { Instance } -- Badge root and descendant instances.
	@param rate number -- Playback rate multiplier.
]=]
function RewardHandoffHelper.fadeVisuals(ownedCleanup: any, visuals: { Instance }, rate: number)
	const FadeInfo = TweenInfo.new(0.22 / rate)
	for _, Visual: Instance in ipairs(visuals) do
		local Properties: { [string]: number }? = nil
		if Visual:IsA("TextLabel") then
			Properties = { TextTransparency = 1, TextStrokeTransparency = 1 }
		elseif Visual:IsA("ImageLabel") then
			Properties = { ImageTransparency = 1 }
		elseif Visual:IsA("UIStroke") then
			Properties = { Transparency = 1 }
		end
		if Properties then
			const FadeTween = TweenService:Create(Visual, FadeInfo, Properties)
			ownedCleanup:Add(FadeTween, "Cancel")
			FadeTween:Play()
		end
	end
end

return table.freeze(RewardHandoffHelper)
