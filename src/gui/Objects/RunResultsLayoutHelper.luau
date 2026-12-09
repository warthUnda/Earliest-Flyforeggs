--!strict
--!native
--!optimize 2

-- Services --
const HttpService = game:GetService("HttpService") :: HttpService
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const TextService = game:GetService("TextService") :: TextService
const TweenService = game:GetService("TweenService") :: TweenService
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const Utilities = Shared:WaitForChild("Utilities") :: Folder

-- Libraries --
const NumberFormat = require(Utilities:WaitForChild("Economy"):WaitForChild("Core"):WaitForChild("NumberFormat"))
const RunSettlement = require(Utilities:WaitForChild("Flight"):WaitForChild("Core"):WaitForChild("RunSettlement"))
const RewardHandoff = require(Utilities:WaitForChild("UI"):WaitForChild("Controller"):WaitForChild("RewardHandoff"))
const RunResultsPanelHelper = require(script.Parent:WaitForChild("RunResultsPanelHelper"))

-- Configs --
type RunResultsUi = RunResultsPanelHelper.RunResultsUi

export type PendingReward = {
	coins: number,
	luck: number,
	runId: number,
}

const STAT_KEYS = RunResultsPanelHelper.STAT_KEYS
const STAT_UNITS = RunResultsPanelHelper.STAT_UNITS

-- Tables --
const RunResultsLayoutHelper = {}

-- Functions --

-- ============================================================================
-- 1. RESPONSIVE LAYOUT, RENDERING & PAYLOAD PARSING
-- ============================================================================

--[=[
	Computes and applies responsive layout dimensions for the RunResultsGui panel.
	@param ui RunResultsUi record.
	@param lifetime Owning Janitor.
	@param currentScale Last computed viewport scale fallback.
	@return Updated viewportScale factor.
]=]
function RunResultsLayoutHelper.layoutPanel(ui: RunResultsUi, lifetime: any, currentScale: number): number
	if lifetime:Get("Exit") then
		return currentScale
	end
	lifetime:Remove("EntrancePosition")
	lifetime:Remove("Entrance")

	const Viewport = ui.Gui.AbsoluteSize
	if not Workspace.CurrentCamera or Viewport.X <= 24 or Viewport.Y <= 24 then
		return currentScale
	end

	const IsCompact = math.min(Viewport.X, Viewport.Y) < 650
	const ContentScale = if IsCompact then 0.65 else 1
	const Width = math.min(680, (Viewport.X - 24) / ContentScale)
	const IsNarrow = if IsCompact then Viewport.X < 360 else Width < 540
	const HeaderHeight = if ui.Title.Visible then 30 else 0
	const Height = (if IsNarrow then 342 else 186) + HeaderHeight
	const ViewportScale = math.min(ContentScale, math.max(0.1, Viewport.Y - 24) / Height)

	ui.Scale.Scale = ViewportScale
	ui.Panel.Size = UDim2.fromOffset(Width, Height)
	ui.Panel.Position = UDim2.fromOffset(
		Viewport.X * 0.5,
		math.clamp(Viewport.Y * 0.25, Height * ViewportScale / 2 + 12, Viewport.Y - Height * ViewportScale / 2 - 12)
	)
	ui.Title.Position, ui.Title.Size = UDim2.fromOffset(28, 9), UDim2.fromOffset(Width - 56, 30)

	const CaptionWidth = TextService:GetTextSize(ui.Footer.Text, 24, ui.Footer.Font, Vector2.new(math.huge, 32)).X
	const TotalWidth = TextService:GetTextSize(ui.Total.Text, 25, ui.Total.Font, Vector2.new(math.huge, 32)).X + 4
	const LuckWidth = TextService:GetTextSize(ui.LuckGain.Text, 25, ui.LuckGain.Font, Vector2.new(math.huge, 32)).X + 4

	ui.Footer.Size = UDim2.fromOffset(CaptionWidth, 32)
	ui.CashIcon.Position = UDim2.fromOffset(CaptionWidth + 8, 2)
	ui.Total.Position, ui.Total.Size = UDim2.fromOffset(CaptionWidth + 44, 0), UDim2.fromOffset(TotalWidth, 32)
	ui.LuckGain.Position, ui.LuckGain.Size = UDim2.fromOffset(36, 0), UDim2.fromOffset(LuckWidth, 32)

	const EarningsWidth, GainWidth = CaptionWidth + 44 + TotalWidth, 36 + LuckWidth
	ui.Earnings.Size, ui.Luck.Size = UDim2.fromOffset(EarningsWidth, 32), UDim2.fromOffset(GainWidth, 32)
	ui.RewardLayout.FillDirection = if IsNarrow then Enum.FillDirection.Vertical else Enum.FillDirection.Horizontal

	const RewardWidth = if IsNarrow then math.max(EarningsWidth, GainWidth) else EarningsWidth + 8 + GainWidth
	const RewardHeight = if IsNarrow then 72 else 32
	ui.RewardScale.Scale = math.min(1, (Width - 56) / RewardWidth)
	ui.Reward.Position = UDim2.new(0.5, 0, 1, -18 - RewardHeight / 2)
	ui.Reward.Size = UDim2.fromOffset(RewardWidth, RewardHeight)

	const ColumnWidth = if IsNarrow then Width - 56 else (Width - 84) / 2
	for Index, Key: string in ipairs(STAT_KEYS) do
		const Row = ui.Rows[Key]
		const PosX = 28 + (if IsNarrow then 0 else ((Index - 1) % 2) * (ColumnWidth + 28))
		const PosY = 18 + HeaderHeight + (if IsNarrow then Index - 1 else math.floor((Index - 1) / 2)) * 60
		const BarWidth, BarInset = ColumnWidth * 0.625, ColumnWidth * 0.09
		const AmountX = BarInset + BarWidth * 1.175 + 10

		Row.caption.Position, Row.caption.Size = UDim2.fromOffset(PosX, PosY), UDim2.fromOffset(ColumnWidth, 23)
		Row.empty.Position = UDim2.fromOffset(PosX + BarInset + BarWidth / 2, PosY + 39.5)
		Row.empty.Size, Row.full.Size = UDim2.fromOffset(BarWidth, 24), UDim2.fromOffset(BarWidth, 24)
		Row.amount.Position = UDim2.fromOffset(PosX + AmountX, PosY + 26)
		Row.amount.Size = UDim2.fromOffset(ColumnWidth - AmountX + 18, 26)
	end

	return ViewportScale
end

--[=[
	Populates the RunResultsGui rows, record pulses, and entrance tweens for a settled run.
	@param ui RunResultsUi record.
	@param current Validated RunSettlement.Result payload.
	@param lifetime Owning Janitor.
	@param currentScale Current viewportScale factor.
	@return Updated viewportScale factor.
]=]
function RunResultsLayoutHelper.populateResult(
	ui: RunResultsUi,
	current: RunSettlement.Result,
	lifetime: any,
	currentScale: number
): number
	ui.Title.Text, ui.Title.Visible = "Best Run!", current.newBests.Distance
	ui.Total.Text = "$" .. NumberFormat(current.total, 0, 0)
	ui.LuckGain.Text = "+" .. NumberFormat(current.luckGain / 10, 1, 1)

	const StatsTable = current.stats :: { [string]: number }
	const BestsTable = current.bests :: { [string]: number }
	const AmountsTable = current.amounts :: { [string]: number }
	const UnitsTable = STAT_UNITS :: { [string]: string }

	for _, Key: string in ipairs(STAT_KEYS) do
		const Row = ui.Rows[Key]
		const Value, Best = StatsTable[Key], BestsTable[Key]
		Row.caption.Text = (if Key == "Speed" then "Max Speed" else Key)
			.. ":  "
			.. NumberFormat(math.round(Value))
			.. UnitsTable[Key]
		Row.amount.Text = "$" .. NumberFormat(AmountsTable[Key], 0, 0)
		Row.clip.Size = UDim2.fromScale(if Best > 0 then math.clamp(Value / Best, 0, 1) else 0, 1)
		Row.full.ImageColor3 = Color3.new(1, 1, 1)
		lifetime:Remove(Key .. "Pulse")
		Row.pulse.Scale = 1
		if Best > 0 and Value >= Best then
			const PulseTween = TweenService:Create(
				Row.pulse,
				TweenInfo.new(1.25, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
				{ Scale = 1.35 }
			)
			lifetime:Add(PulseTween, "Cancel", Key .. "Pulse")
			PulseTween:Play()
		end
	end

	const NextScale = RunResultsLayoutHelper.layoutPanel(ui, lifetime, currentScale)
	ui.Gui.Enabled = true

	const RestingPosition = ui.Panel.Position
	if Workspace.CurrentCamera then
		ui.Panel.Position = UDim2.fromOffset(ui.Gui.AbsoluteSize.X * 0.5, ui.Gui.AbsoluteSize.Y + ui.Panel.Size.Y.Offset / 2)
		const RiseTween = TweenService:Create(
			ui.Panel,
			TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
			{ Position = RestingPosition }
		)
		lifetime:Add(RiseTween, "Cancel", "EntrancePosition")
		RiseTween:Play()
	end

	ui.Scale.Scale = 0.86 * NextScale
	const ScaleTween = TweenService:Create(
		ui.Scale,
		TweenInfo.new(0.5, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
		{ Scale = NextScale }
	)
	lifetime:Add(ScaleTween, "Cancel", "Entrance")
	ScaleTween:Play()
	return NextScale
end

--[=[
	Plays coin and luck handoff animations and slides the RunResultsGui panel offscreen on station return.
	@param ui RunResultsUi record.
	@param lifetime Owning Janitor.
	@param travel Handoff travel Janitor.
	@param gain PendingReward being released, or nil.
	@param onHide Final hide callback after exit tween completes.
]=]
function RunResultsLayoutHelper.playExitAndHandoff(
	ui: RunResultsUi,
	lifetime: any,
	travel: any,
	gain: PendingReward?,
	onHide: () -> ()
)
	lifetime:Remove("Entrance")
	lifetime:Remove("EntrancePosition")
	if not Workspace.CurrentCamera then
		onHide()
		return
	end

	if gain then
		const function AnimateCurrency(Currency: "coins" | "luck", Earned: number)
			if Earned > 0 then
				RewardHandoff.play(Currency, Earned, travel, function()
					RewardHandoff.release(Currency, Earned, gain.runId)
				end, if Currency == "coins" then -42 else 42)
			end
		end
		AnimateCurrency("coins", gain.coins)
		AnimateCurrency("luck", gain.luck)
	end

	const ExitTween = TweenService:Create(
		ui.Panel,
		TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
		{ Position = UDim2.fromOffset(ui.Gui.AbsoluteSize.X / 2, ui.Gui.AbsoluteSize.Y + ui.Panel.Size.Y.Offset) }
	)
	lifetime:Add(ExitTween, "Cancel", "Exit")
	lifetime:Add(
		ExitTween.Completed:Connect(function(PlaybackState: Enum.PlaybackState)
			if PlaybackState == Enum.PlaybackState.Completed then
				onHide()
			end
		end),
		"Disconnect",
		"ExitComplete"
	)
	ExitTween:Play()
end

--[=[
	Decodes and validates an encoded UiRunResult JSON string into a RunSettlement.Result.
	@param encoded Raw JSON attribute string.
	@return Validated RunSettlement.Result or nil.
]=]
function RunResultsLayoutHelper.parseRunResult(encoded: string): RunSettlement.Result?
	const Ok, Decoded = pcall(HttpService.JSONDecode, HttpService, encoded)
	if
		not Ok
		or type(Decoded) ~= "table"
		or not RunSettlement.validStats(Decoded.stats)
		or not RunSettlement.validStats(Decoded.bests)
		or not RunSettlement.validStats(Decoded.amounts)
	then
		return nil
	end
	if
		type(Decoded.runId) ~= "number"
		or not (Decoded.runId > 0 and Decoded.runId < math.huge and Decoded.runId % 1 == 0)
		or type(Decoded.total) ~= "number"
		or not (Decoded.total >= 0 and Decoded.total < math.huge)
		or type(Decoded.luckGain) ~= "number"
		or not (Decoded.luckGain >= 0 and Decoded.luckGain < math.huge)
		or type(Decoded.newBests) ~= "table"
	then
		return nil
	end
	for _, Key: string in ipairs(STAT_KEYS) do
		if type(Decoded.newBests[Key]) ~= "boolean" then
			return nil
		end
	end
	return Decoded :: RunSettlement.Result
end

return RunResultsLayoutHelper
