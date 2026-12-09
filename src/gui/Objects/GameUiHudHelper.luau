--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const TweenService = game:GetService("TweenService") :: TweenService
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const Packages = ReplicatedStorage:WaitForChild("Packages") :: Folder
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const UiCore = Shared:WaitForChild("Utilities"):WaitForChild("UI"):WaitForChild("Core") :: Folder

-- Libraries --
const Charm = require(Packages:WaitForChild("Charm"))
const Janitor = require(Packages:WaitForChild("Janitor"))
const SystemsConfigs = require(Shared:WaitForChild("SystemsConfigs"))
const RusticAssets = require(UiCore:WaitForChild("RusticAssets"))
const UiMath = require(UiCore:WaitForChild("UiMath"))
const GameUiCommonHelper = require(script.Parent:WaitForChild("GameUiCommonHelper"))

-- Configs --
type Boost = GameUiCommonHelper.Boost

const BOSSES_ENABLED = SystemsConfigs.CourseLayout.BossesEnabled
const BOOST_SLOTS = table.freeze({ "Xp", "Gem", "Skip" })
const FILL_TWEEN_INFO = TweenInfo.new(1.5, Enum.EasingStyle.Cubic, Enum.EasingDirection.Out)
const DROP_TWEEN_INFO = TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
const RIPPLE_TWEEN_INFO = TweenInfo.new(0.4, Enum.EasingStyle.Elastic, Enum.EasingDirection.Out)

-- Tables --
const GameUiHudHelper = {}

-- Functions --

-- ============================================================================
-- 1. DISTANCE PROGRESS BAR & BOOST HUD BINDINGS
-- ============================================================================

--[=[
	Binds DistanceBarGui progress fill, landing animation, and FinishFlag drop ripple.
	@param screen DistanceBarGui ScreenGui.
	@param playerGui Owning PlayerGui.
	@param lifetime Root Janitor.
	@param distanceAtom Charm atom holding { fraction: number?, phase: string? }.
	@param isDestroyed Query returning true after controller teardown.
	@return Render callback registered in screens map, or nil if tree incomplete.
]=]
function GameUiHudHelper.bindDistanceBar(
	screen: ScreenGui,
	playerGui: PlayerGui,
	lifetime: any,
	distanceAtom: any,
	isDestroyed: () -> boolean
): (() -> ())?
	const FrameNode = GameUiCommonHelper.findAt(screen, "XpBarFrame")
	const FillNode = GameUiCommonHelper.findAt(screen, "XpBarFrame.XpBarFill")
	if not FrameNode or not FrameNode:IsA("Frame") or not FillNode or not FillNode:IsA("ImageLabel") then
		return nil
	end

	-- The image has transparent top padding, so this puts its visible edge near 15%.
	FrameNode.Position = UDim2.fromScale(0.5, 0.1)

	const Scope = Janitor.new()
	lifetime:Add(Scope, "Destroy", screen)

	const FullSize = FillNode.Size
	Scope:Add(function()
		FillNode.Size = FullSize
	end, true)

	const ProgressValue = Scope:Add(Instance.new("NumberValue")) :: NumberValue
	ProgressValue.Value = 0

	const DistanceLabel = Scope:Add(GameUiCommonHelper.createText(FrameNode, "DistanceLabel", "Distance unavailable")) :: TextLabel
	DistanceLabel.AnchorPoint, DistanceLabel.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
	DistanceLabel.TextStrokeColor3, DistanceLabel.TextStrokeTransparency = Color3.fromRGB(23, 42, 82), 0

	const LabelScale = Instance.new("UIScale")
	LabelScale.Name, LabelScale.Scale, LabelScale.Parent = "TextScale", 0.75, DistanceLabel

	const Marker = Scope:Add(Instance.new("ImageLabel")) :: ImageLabel
	Marker.Name, Marker.Image = "FinishFlag", RusticAssets.FinishFlag
	Marker.BackgroundTransparency, Marker.Visible = 1, false
	Marker.Size, Marker.AnchorPoint = UDim2.fromScale(1, 1.25), Vector2.new(8 / 48, 94 / 96)
	Marker.ZIndex, Marker.Parent = DistanceLabel.ZIndex - 1, FrameNode

	const MarkerAspect = Instance.new("UIAspectRatioConstraint")
	MarkerAspect.AspectRatio, MarkerAspect.DominantAxis, MarkerAspect.Parent = 0.5, Enum.DominantAxis.Height, Marker

	const MarkerScale = Instance.new("UIScale")
	MarkerScale.Name, MarkerScale.Parent = "RippleScale", Marker

	local TargetFraction: number? = nil
	local HasLanded = false

	const function HideMarker()
		Scope:Remove("distanceCompleted")
		Scope:Remove("flagTween")
		Scope:Remove("flagRipple")
		MarkerScale.Scale, Marker.Visible = 1, false
	end

	const function RenderProgress(Value: number)
		FillNode.Size = UDim2.new(FullSize.X.Scale * Value, FullSize.X.Offset * Value, FullSize.Y.Scale, FullSize.Y.Offset)
		const FormatPattern = if BOSSES_ENABLED then "%d%% to next boss" else "%d%% of course"
		DistanceLabel.Text = if TargetFraction ~= nil
			then string.format(FormatPattern, math.floor(Value * 100 + 0.5))
			else "Distance unavailable"
	end

	Scope:Add(ProgressValue:GetPropertyChangedSignal("Value"):Connect(function()
		RenderProgress(ProgressValue.Value)
	end))

	const LegacyIcon = FrameNode:FindFirstChild("ImageLabel")
	if LegacyIcon and LegacyIcon:IsA("ImageLabel") then
		LegacyIcon.Visible = false
	end
	RenderProgress(0)

	const function RenderScreen()
		const CurrentDistance = distanceAtom()
		const IsLanded = CurrentDistance.phase == "landed"
		screen.Enabled = IsLanded
		if not IsLanded then
			if HasLanded then
				HideMarker()
				Scope:Remove("distanceTween")
				TargetFraction, ProgressValue.Value, HasLanded = nil, 0, false
				RenderProgress(0)
			end
			return
		end

		if not HasLanded then
			HasLanded, TargetFraction, ProgressValue.Value = true, nil, 0
			RenderProgress(0)
		end
		if CurrentDistance.fraction == TargetFraction then
			return
		end

		TargetFraction = CurrentDistance.fraction
		HideMarker()
		Scope:Remove("distanceTween")
		RenderProgress(ProgressValue.Value)

		const FillTween = TweenService:Create(ProgressValue, FILL_TWEEN_INFO, { Value = CurrentDistance.fraction or 0 })
		Scope:Add(FillTween, "Cancel", "distanceTween")
		Scope:Add(
			FillTween.Completed:Connect(function(PlaybackState: Enum.PlaybackState)
				const LatestDistance = distanceAtom()
				if
					PlaybackState ~= Enum.PlaybackState.Completed
					or isDestroyed()
					or not HasLanded
					or LatestDistance.fraction == nil
					or screen.Parent ~= playerGui
				then
					return
				end

				const Endpoint = UDim2.new(
					FillNode.Position.X.Scale + FillNode.Size.X.Scale * (1 - FillNode.AnchorPoint.X),
					FillNode.Position.X.Offset + FillNode.Size.X.Offset * (1 - FillNode.AnchorPoint.X),
					FillNode.Position.Y.Scale + FillNode.Size.Y.Scale * (1 - FillNode.AnchorPoint.Y),
					FillNode.Position.Y.Offset + FillNode.Size.Y.Offset * (1 - FillNode.AnchorPoint.Y)
				)
				Marker.ImageTransparency, MarkerScale.Scale = 1, 0.82
				Marker.Position, Marker.Visible = Endpoint - UDim2.fromOffset(0, 12), true

				const DropTween = TweenService:Create(Marker, DROP_TWEEN_INFO, { Position = Endpoint, ImageTransparency = 0 })
				Scope:Add(DropTween, "Cancel", "flagTween")
				DropTween:Play()

				const RippleTween = TweenService:Create(MarkerScale, RIPPLE_TWEEN_INFO, { Scale = 1 })
				Scope:Add(RippleTween, "Cancel", "flagRipple")
				RippleTween:Play()
			end),
			"Disconnect",
			"distanceCompleted"
		)
		FillTween:Play()
	end

	Scope:Add(Charm.subscribe(distanceAtom, RenderScreen), true)
	RenderScreen()
	return RenderScreen
end

--[=[
	Binds BoostGui countdown timers, 2x multiplier badges, and purchase click targets.
	@param screen BoostGui ScreenGui.
	@param boosts Configured Boost specifications array.
	@param lifetime Root Janitor.
	@param expiriesAtom Charm atom holding { [string]: number } server expiry timestamps.
	@return Render callback registered in screens map, or nil if tree incomplete.
]=]
function GameUiHudHelper.bindBoostHud(
	screen: ScreenGui,
	boosts: { Boost },
	lifetime: any,
	expiriesAtom: any
): (() -> ())?
	const FrameNode = screen:FindFirstChild("BoostFrame")
	if not FrameNode or not FrameNode:IsA("Frame") then
		return nil
	end
	for _, SlotName: string in ipairs(BOOST_SLOTS) do
		if not GameUiCommonHelper.findAt(FrameNode, SlotName .. "BoostLabel." .. SlotName .. "BoostNumber") then
			return nil
		end
	end

	const Scope = Janitor.new()
	lifetime:Add(Scope, "Destroy", screen)

	for _, SlotName: string in ipairs(BOOST_SLOTS) do
		const SlotLabel = FrameNode:FindFirstChild(SlotName .. "BoostLabel")
		if SlotLabel and SlotLabel:IsA("ImageLabel") then
			SlotLabel.Visible = false
		end
	end

	for _, BoostSpec: Boost in ipairs(boosts) do
		const Icon = FrameNode:FindFirstChild(BoostSpec.slot .. "BoostLabel") :: ImageLabel
		if BoostSpec.image then
			Icon.Image, Icon.ScaleType = BoostSpec.image, Enum.ScaleType.Fit
		end

		const Badge = Scope:Add(Instance.new("TextLabel"), "Destroy") :: TextLabel
		Badge.Name, Badge.Text, Badge.BackgroundTransparency = "Multiplier", "2×", 1
		Badge.Position, Badge.Size = UDim2.fromScale(0.48, 0.43), UDim2.fromScale(0.55, 0.4)
		Badge.FontFace = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.ExtraBold)
		Badge.TextScaled, Badge.TextColor3, Badge.TextStrokeTransparency = true, Color3.new(1, 1, 1), 0
		Badge.ZIndex, Badge.Parent = Icon.ZIndex + 1, Icon

		if BoostSpec.productId then
			const ProductId = BoostSpec.productId
			const PurchaseBtn = Scope:Add(GameUiCommonHelper.createButton(Icon, "PurchaseBoost", "", false))
			PurchaseBtn.BackgroundTransparency, PurchaseBtn.Size, PurchaseBtn.Name = 1, UDim2.fromScale(1, 1), BoostSpec.name
			Scope:Add(PurchaseBtn.Activated:Connect(function()
				GameUiCommonHelper.promptProduct(ProductId)
			end))
		end
	end

	local TimerThread: thread? = nil
	const function CancelTimer()
		if TimerThread then
			task.cancel(TimerThread)
			TimerThread = nil
		end
	end
	Scope:Add(CancelTimer, true)

	local RenderBoosts: () -> ()
	RenderBoosts = function()
		CancelTimer()
		const Now = Workspace:GetServerTimeNow()
		local NextUpdateDelay: number? = nil
		const CurrentExpiries = expiriesAtom() :: { [string]: number }

		for _, BoostSpec: Boost in ipairs(boosts) do
			const Icon = FrameNode:FindFirstChild(BoostSpec.slot .. "BoostLabel") :: ImageLabel
			const Minutes, NextDelay = UiMath.boostMinutes(CurrentExpiries[BoostSpec.id], Now)
			Icon.Visible = Minutes > 0 or BoostSpec.productId ~= nil
			const TimerLabel = Icon:FindFirstChild(BoostSpec.slot .. "BoostNumber") :: TextLabel
			TimerLabel.Text = if Minutes > 0 then tostring(Minutes) .. "m" else "Buy"
			if NextDelay then
				NextUpdateDelay = math.min(NextUpdateDelay or math.huge, NextDelay)
			end
		end

		if NextUpdateDelay then
			TimerThread = task.delay(NextUpdateDelay, function()
				TimerThread = nil
				RenderBoosts()
			end)
		end
	end

	screen.Enabled = true
	Scope:Add(Charm.subscribe(expiriesAtom, RenderBoosts), true)
	RenderBoosts()
	return RenderBoosts
end

return GameUiHudHelper
