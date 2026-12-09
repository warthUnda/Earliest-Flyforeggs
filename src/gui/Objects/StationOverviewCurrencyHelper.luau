--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const TweenService = game:GetService("TweenService") :: TweenService
const UserInputService = game:GetService("UserInputService") :: UserInputService

-- Static References --
const Packages = ReplicatedStorage:WaitForChild("Packages") :: Folder
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const Utilities = Shared:WaitForChild("Utilities") :: Folder
const UiUtilities = Utilities:WaitForChild("UI") :: Folder

-- Libraries --
const Charm = require(Packages:WaitForChild("Charm"))
const NumberFormat = require(Utilities:WaitForChild("Economy"):WaitForChild("Core"):WaitForChild("NumberFormat"))
const RewardHandoff = require(UiUtilities:WaitForChild("Controller"):WaitForChild("RewardHandoff"))
const PetLabelStyle = require(UiUtilities:WaitForChild("Core"):WaitForChild("PetLabelStyle"))
const RusticAssets = require(UiUtilities:WaitForChild("Core"):WaitForChild("RusticAssets"))
const StationOverviewWidgetsHelper = require(script.Parent:WaitForChild("StationOverviewWidgetsHelper"))

-- Configs --
type OverviewUi = StationOverviewWidgetsHelper.OverviewUi

export type CurrencyController = {
	RefreshCash: () -> (),
	RefreshLuck: () -> (),
	ResizeCurrency: (guiSize: Vector2, isCompact: boolean, hasActiveTab: boolean) -> (),
}

-- Tables --
const StationOverviewCurrencyHelper = {}

-- Functions --

-- ============================================================================
-- 1. CASH & LUCK BOTTOM-LEFT HUD TRACKERS
-- ============================================================================

--[=[
	Mounts CashTracker and LuckTracker inside StationOverviewGui and binds them to RewardHandoff streams.
	@param ui OverviewUi references.
	@param cleanup Owning Janitor.
	@return CurrencyController handle.
]=]
function StationOverviewCurrencyHelper.mountCurrencyTrackers(ui: OverviewUi, cleanup: any): CurrencyController
	const CashFrame = Instance.new("Frame")
	CashFrame.Name = "CashTracker"
	CashFrame.AnchorPoint = Vector2.new(0, 1)
	CashFrame.Position = UDim2.new(0, 18, 1, -20)
	CashFrame.Size = UDim2.fromOffset(220, 58)
	CashFrame.BackgroundTransparency = 1
	CashFrame.BorderSizePixel = 0
	CashFrame.Parent = ui.Gui

	const CashIcon = Instance.new("ImageLabel")
	CashIcon.Name = "Icon"
	CashIcon.Image = RusticAssets.Cash or ""
	CashIcon.Position = UDim2.fromOffset(8, 6)
	CashIcon.Size = UDim2.fromOffset(44, 44)
	CashIcon.BackgroundTransparency = 1
	CashIcon.ScaleType = Enum.ScaleType.Fit
	CashIcon.Parent = CashFrame

	const CashScale = Instance.new("UIScale")
	CashScale.Scale = 1
	CashScale.Parent = CashFrame

	const CashText = StationOverviewWidgetsHelper.createText(
		CashFrame,
		"Amount",
		"...",
		UDim2.fromOffset(58, 3),
		UDim2.new(1, -65, 1, -6),
		nil
	)
	CashText.TextScaled = true
	PetLabelStyle.money(CashText)

	const CashTextConstraint = Instance.new("UITextSizeConstraint")
	CashTextConstraint.MaxTextSize = 38
	CashTextConstraint.MinTextSize = 12
	CashTextConstraint.Parent = CashText

	const CashNumber = Instance.new("NumberValue")
	CashNumber.Name = "CashAmount"
	CashNumber.Value = 0
	CashNumber.Parent = ui.Gui

	const CashStateAtom = Charm.atom(nil :: number?)
	local LastCash: number? = nil

	cleanup:Add(CashNumber.Changed:Connect(function(NextVal: number)
		if CashStateAtom() ~= nil then
			CashText.Text = "$" .. NumberFormat(NextVal)
		end
	end))

	const function RenderCash(Coins: number?)
		if Coins == nil then
			cleanup:Remove("CashTween")
			CashText.Text = "..."
			return
		end
		if LastCash == nil then
			CashNumber.Value = Coins
			CashText.Text = "$" .. NumberFormat(Coins)
		elseif Coins ~= LastCash or CashNumber.Value ~= Coins then
			StationOverviewWidgetsHelper.playTween(
				CashNumber,
				0.55,
				Enum.EasingStyle.Quint,
				Enum.EasingDirection.Out,
				{ Value = Coins },
				cleanup,
				"CashTween"
			)
		end
		LastCash = Coins
	end

	cleanup:Add(Charm.subscribe(CashStateAtom, RenderCash), true)
	RenderCash(CashStateAtom())

	const function RefreshCash()
		CashStateAtom(RewardHandoff.value("coins"))
	end

	const LuckFrame = Instance.new("Frame")
	LuckFrame.Name = "LuckTracker"
	LuckFrame.AnchorPoint = Vector2.new(0, 1)
	LuckFrame.Position = UDim2.new(0, 18, 1, -90)
	LuckFrame.Size = UDim2.fromOffset(220, 58)
	LuckFrame.BackgroundTransparency = 1
	LuckFrame.BorderSizePixel = 0
	LuckFrame.Visible = false
	LuckFrame.Parent = ui.Gui

	const LuckIcon = Instance.new("ImageLabel")
	LuckIcon.Name = "Clover"
	LuckIcon.Image = RusticAssets.Clover
	LuckIcon.Position = UDim2.fromOffset(8, 6)
	LuckIcon.Size = UDim2.fromOffset(44, 44)
	LuckIcon.BackgroundTransparency = 1
	LuckIcon.ScaleType = Enum.ScaleType.Fit
	LuckIcon.Parent = LuckFrame

	const LuckText = StationOverviewWidgetsHelper.createText(
		LuckFrame,
		"Amount",
		"...",
		UDim2.fromOffset(58, 3),
		UDim2.new(1, -65, 1, -6),
		nil
	)
	LuckText.TextScaled = true
	PetLabelStyle.money(LuckText)

	const LuckTextConstraint = Instance.new("UITextSizeConstraint")
	LuckTextConstraint.MaxTextSize = 38
	LuckTextConstraint.MinTextSize = 12
	LuckTextConstraint.Parent = LuckText

	const LuckScale = Instance.new("UIScale")
	LuckScale.Scale = 1
	LuckScale.Parent = LuckFrame

	local CurrencyScale = 1
	const LuckStateAtom = Charm.atom(nil :: number?)
	local LastLuck: number? = nil

	const LuckNumber = Instance.new("NumberValue")
	LuckNumber.Name = "LuckAmount"
	LuckNumber.Value = 0
	LuckNumber.Parent = ui.Gui

	cleanup:Add(LuckNumber.Changed:Connect(function(NextVal: number)
		LuckText.Text = NumberFormat(NextVal / 10, 1, 1) .. "×"
	end))

	cleanup:Add(
		Charm.subscribe(LuckStateAtom, function(LuckValue: number?)
			LuckFrame.Visible = LuckValue ~= nil and CashFrame.Visible
			if LuckValue then
				if LastLuck == nil then
					LuckNumber.Value = LuckValue
					LuckText.Text = NumberFormat(LuckValue / 10, 1, 1) .. "×"
				else
					StationOverviewWidgetsHelper.playTween(
						LuckNumber,
						0.55,
						Enum.EasingStyle.Quint,
						Enum.EasingDirection.Out,
						{ Value = LuckValue },
						cleanup,
						"LuckTween"
					)
				end
				if LastLuck and LuckValue > LastLuck then
					cleanup:Remove("LuckPulse")
					LuckScale.Scale = CurrencyScale
					const PulseTween = TweenService:Create(
						LuckScale,
						TweenInfo.new(0.35, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, 0, true),
						{ Scale = CurrencyScale * 1.06 }
					)
					cleanup:Add(PulseTween, "Cancel", "LuckPulse")
					PulseTween:Play()
				end
			end
			LastLuck = LuckValue
		end),
		true
	)

	const function RefreshLuck()
		LuckStateAtom(RewardHandoff.value("luck"))
	end

	cleanup:Add(RewardHandoff.changed:Connect(function()
		RefreshCash()
		RefreshLuck()
	end))
	cleanup:Add(RewardHandoff.delivered:Connect(function(Currency: string)
		if Currency == "coins" then
			RefreshCash()
		else
			RefreshLuck()
		end
	end))

	const CurrencyIcons = { CashIcon, LuckIcon }
	const CurrencyLabels = { CashText, LuckText }

	const function ResizeCurrency(GuiSize: Vector2, IsCompact: boolean, HasActiveTab: boolean)
		CurrencyScale = 1
		cleanup:Remove("LuckPulse")
		CashScale.Scale = CurrencyScale
		LuckScale.Scale = CurrencyScale

		const IsCompactCurrency = IsCompact or UserInputService.TouchEnabled
		const Width = if IsCompactCurrency then math.min(220, GuiSize.X - 110) else 220
		const Height = if IsCompactCurrency then 36 else 58
		CashFrame.Size = UDim2.fromOffset(Width, Height)
		LuckFrame.Size = UDim2.fromOffset(Width, Height)

		const IconPixels = if IsCompactCurrency then 36 else 44
		for _, IconNode: ImageLabel in ipairs(CurrencyIcons) do
			IconNode.Position = UDim2.fromOffset(8, if IsCompactCurrency then 0 else 6)
			IconNode.Size = UDim2.fromOffset(IconPixels, IconPixels)
		end
		for _, LabelNode: TextLabel in ipairs(CurrencyLabels) do
			LabelNode.Position = UDim2.fromOffset(58, if IsCompactCurrency then 1 else 3)
			LabelNode.Size = UDim2.new(1, -65, 1, if IsCompactCurrency then -2 else -6)
		end

		CashFrame.AnchorPoint = Vector2.new(0, 1)
		LuckFrame.AnchorPoint = Vector2.new(0, 1)
		CashFrame.Position = if IsCompactCurrency
			then UDim2.new(0, 12, 1, 0)
			else UDim2.new(0, 18, 1, if GuiSize.X < 1240 then -118 else -20)
		LuckFrame.Position = if IsCompactCurrency
			then (if GuiSize.X >= 472 then UDim2.new(0, 240, 1, 0) else UDim2.new(0, 12, 1, -40))
			else UDim2.new(0, 18, 1, CashFrame.Position.Y.Offset - 70)

		CashFrame.Visible = not (IsCompactCurrency and HasActiveTab)
		LuckFrame.Visible = LuckStateAtom() ~= nil and CashFrame.Visible
	end

	return {
		RefreshCash = RefreshCash,
		RefreshLuck = RefreshLuck,
		ResizeCurrency = ResizeCurrency,
	}
end

return StationOverviewCurrencyHelper
