--!strict
--!native
--!optimize 2

-- Services --
const HttpService = game:GetService("HttpService") :: HttpService
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService
const TweenService = game:GetService("TweenService") :: TweenService
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const PackagesFolder = ReplicatedStorage:WaitForChild("Packages") :: Folder
const CoreFolder = script.Parent.Parent:WaitForChild("Core") :: Folder
const LocalPlayer = Players.LocalPlayer

-- Libraries --
const Janitor = require(PackagesFolder:WaitForChild("Janitor"))
const Ripple = require(PackagesFolder:WaitForChild("Ripple"))
const RewardHandoffHelper = require(CoreFolder:WaitForChild("RewardHandoffHelper"))

-- Configs --
export type Currency = RewardHandoffHelper.Currency
export type RewardKind = RewardHandoffHelper.RewardKind

const WALLET_KEYS = table.freeze({ "coins", "luck", "rewardCoins", "rewardLuck" })
const HANDOFF_DISPLAY_ORDER = 1100
const EGG_ICON_SIZE = RewardHandoffHelper.EGG_ICON_SIZE

-- Variables --
local WalletState: { [string]: number }? = nil

-- Tables --
const Released = { coins = 0, luck = 0 }
const ReleasedRuns = { coins = 0, luck = 0 }
const ChangedBindable = Instance.new("BindableEvent")
const DeliveredBindable = Instance.new("BindableEvent")

const RewardHandoff = {
	changed = ChangedBindable.Event,
	delivered = DeliveredBindable.Event,
}

-- Local Functions --
const function ReceiveWalletAttribute()
	if not LocalPlayer then
		return
	end
	const Encoded = LocalPlayer:GetAttribute("UiWallet")
	if type(Encoded) ~= "string" then
		WalletState = nil
		Released.coins = 0
		Released.luck = 0
		ReleasedRuns.coins = 0
		ReleasedRuns.luck = 0
		ChangedBindable:Fire()
		return
	end

	const Ok: boolean, Decoded: any = pcall(HttpService.JSONDecode, HttpService, Encoded)
	if not Ok or type(Decoded) ~= "table" then
		return
	end
	for _, Key: string in ipairs(WALLET_KEYS) do
		const Metric = Decoded[Key]
		if type(Metric) ~= "number" or not (Metric >= 0 and Metric < math.huge) then
			return
		end
	end
	WalletState = Decoded :: { [string]: number }
	ChangedBindable:Fire()
end

-- Functions --

-- ============================================================================
-- 1. WALLET SYNCHRONIZATION & FLYING REWARD HANDOFF
-- ============================================================================

if LocalPlayer then
	LocalPlayer:GetAttributeChangedSignal("UiWallet"):Connect(ReceiveWalletAttribute)
	ReceiveWalletAttribute()
	if WalletState then
		Released.coins = WalletState.rewardCoins
		Released.luck = WalletState.rewardLuck
		const InitialRunId = WalletState.lastRunId or 0
		ReleasedRuns.coins = InitialRunId
		ReleasedRuns.luck = InitialRunId
	end
end

--[=[
	Computes displayed HUD balance for `currency`, withholding unreleased reward increments until their fly-in animation lands.
	@param currency Currency -- `"coins"` or `"luck"`.
	@return number? -- Displayed wallet balance, or nil before player data is ready.
]=]
function RewardHandoff.value(currency: Currency): number?
	if not LocalPlayer or LocalPlayer:GetAttribute("PlayerDataReady") ~= true or not WalletState then
		return nil
	end
	const RewardKey = if currency == "coins" then "rewardCoins" else "rewardLuck"
	const Awarded = WalletState[RewardKey]
	return math.max(0, WalletState[currency] - math.max(0, Awarded - Released[currency]))
end

--[=[
	Releases withheld reward credit into the HUD counter and fires `delivered`.
	@param currency Currency -- `"coins"` or `"luck"`.
	@param amount number -- Reward delta to release.
	@param runId number? -- Optional monotonic run ID guard preventing duplicate run settlements.
]=]
function RewardHandoff.release(currency: Currency, amount: number, runId: number?)
	if runId then
		if runId <= ReleasedRuns[currency] then
			return
		end
		ReleasedRuns[currency] = runId
	end
	Released[currency] += amount
	DeliveredBindable:Fire(currency)
end

--[=[
	Plays a spring-bounced floating HUD badge that flies into the target HUD tracker and invokes `arrive` upon overlap or teardown.
	@param currency RewardKind -- Reward badge kind.
	@param amount number -- Displayed reward amount.
	@param owner any -- Parent Janitor managing animation lifetime.
	@param arrive () -> () -- Callback invoked exactly once when credit arrives or tears down.
	@param offset number? -- Optional initial vertical pixel offset from screen center.
	@param speed number? -- Optional playback speed multiplier.
]=]
function RewardHandoff.play(
	currency: RewardKind,
	amount: number,
	owner: any,
	arrive: () -> (),
	offset: number?,
	speed: number?
)
	if not LocalPlayer then
		arrive()
		return
	end

	const Rate = speed or 1
	const VerticalOffset = offset or 0
	const Owned = Janitor.new()
	owner:Add(Owned, "Destroy", Owned)
	Owned:Add(function()
		owner:RemoveNoClean(Owned)
	end, true)

	local HasArrived = false
	Owned:Add(function()
		if not HasArrived then
			HasArrived = true
			arrive()
		end
	end, true)

	const PlayerGui = LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui
	const TargetTracker = RewardHandoffHelper.resolveTargetTracker(PlayerGui, currency)
	if not TargetTracker then
		Owned:Destroy()
		return
	end

	const IsEgg = currency == "premiumEgg"
	const OverlayGui = Instance.new("ScreenGui")
	OverlayGui.Name = "RewardHandoff"
	OverlayGui.ResetOnSpawn = false
	OverlayGui.DisplayOrder = HANDOFF_DISPLAY_ORDER
	const SourceScreenGui = TargetTracker:FindFirstAncestorWhichIsA("ScreenGui") :: ScreenGui
	OverlayGui.ScreenInsets = SourceScreenGui.ScreenInsets
	Owned:Add(OverlayGui)

	const RewardClone: GuiObject, ScaleNode: UIScale =
		RewardHandoffHelper.buildFloatingClone(TargetTracker, currency, amount, VerticalOffset)
	RewardClone.Parent = OverlayGui
	OverlayGui:SetAttribute("Currency", currency)
	OverlayGui:SetAttribute("Amount", amount)

	const TargetScaleObject = TargetTracker:FindFirstChildOfClass("UIScale")
	const Camera = Workspace.CurrentCamera
	const ViewportWidth = if Camera then Camera.ViewportSize.X else 600
	local RestingScale = if IsEgg
		then math.min(1.4, ViewportWidth / 300)
		else math.min(2.5, ViewportWidth / (TargetTracker.Size.X.Offset + 30))
	ScaleNode.Scale = RestingScale * 0.78
	OverlayGui.Parent = PlayerGui

	const BounceSpring = Ripple.createSpring(ScaleNode.Scale, { dampingRatio = 0.45, frequency = 4 * Rate })
	Owned:Add(BounceSpring, "destroy", "Bounce")
	Owned:Add(
		BounceSpring:onChange(function(SpringValue: number)
			const UnscaledWidth = RewardClone.AbsoluteSize.X / math.max(0.01, ScaleNode.Scale)
			const UnscaledHeight = RewardClone.AbsoluteSize.Y / math.max(0.01, ScaleNode.Scale)
			const AvailableHeight = math.max(1, OverlayGui.AbsoluteSize.Y - 32 - math.abs(VerticalOffset) * 2)
			ScaleNode.Scale = math.min(
				SpringValue,
				math.max(1, OverlayGui.AbsoluteSize.X - 32) / math.max(1, UnscaledWidth),
				AvailableHeight / math.max(1, UnscaledHeight)
			)
		end),
		true,
		"BounceChanged"
	)
	BounceSpring:setGoal(RestingScale)
	BounceSpring:start()

	const Visuals = RewardClone:GetDescendants()
	table.insert(Visuals, RewardClone)

	const function CompleteArrival()
		Owned:Remove("Travel")
		OverlayGui:SetAttribute("Arrived", true)
		HasArrived = true
		arrive()
		RewardHandoffHelper.fadeVisuals(Owned, Visuals, Rate)
		Owned:Add(
			task.delay(0.24 / Rate, function()
				Owned:RemoveNoClean("Finish")
				Owned:Destroy()
			end),
			true,
			"Finish"
		)
	end

	Owned:Add(
		task.delay(0.8 / Rate, function()
			Owned:RemoveNoClean("Pause")
			Owned:Remove("BounceChanged")
			Owned:Remove("Bounce")
			RestingScale = ScaleNode.Scale
			const StartedAt = os.clock()
			const OriginPos = RewardClone.Position
			Owned:Add(
				RunService.RenderStepped:Connect(function()
					if not TargetTracker.Parent then
						Owned:Destroy()
						return
					end
					const Progress = math.min(1, ((os.clock() - StartedAt) * Rate) / 1.05)
					const Eased = TweenService:GetValue(Progress, Enum.EasingStyle.Quint, Enum.EasingDirection.InOut)
					const TargetScale = if IsEgg
						then TargetTracker.AbsoluteSize.X / EGG_ICON_SIZE
						elseif TargetScaleObject then TargetScaleObject.Scale
						else 1
					const ScaledWidth = (RewardClone.AbsoluteSize.X / math.max(0.01, ScaleNode.Scale)) * TargetScale
					const DestX = TargetTracker.AbsolutePosition.X
						- OverlayGui.AbsolutePosition.X
						+ (if IsEgg then TargetTracker.AbsoluteSize.X else ScaledWidth) / 2
					const DestY = TargetTracker.AbsolutePosition.Y
						- OverlayGui.AbsolutePosition.Y
						+ TargetTracker.AbsoluteSize.Y / 2

					RewardClone.Position = OriginPos:Lerp(UDim2.fromOffset(DestX, DestY), Eased)
					ScaleNode.Scale = RestingScale + (TargetScale - RestingScale) * Eased

					const PosA = RewardClone.AbsolutePosition
					const PosB = TargetTracker.AbsolutePosition
					const SizeA = RewardClone.AbsoluteSize
					const SizeB = TargetTracker.AbsoluteSize
					const IsOverlapping = PosA.X < PosB.X + SizeB.X
						and PosA.X + SizeA.X > PosB.X
						and PosA.Y < PosB.Y + SizeB.Y
						and PosA.Y + SizeA.Y > PosB.Y
					if IsOverlapping or Progress == 1 then
						CompleteArrival()
					end
				end),
				"Disconnect",
				"Travel"
			)
		end),
		true,
		"Pause"
	)
end

return table.freeze(RewardHandoff)
