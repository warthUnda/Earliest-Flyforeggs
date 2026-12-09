--!strict
--!native
--!optimize 2

-- Services --
const ContentProvider = game:GetService("ContentProvider") :: ContentProvider
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const SoundService = game:GetService("SoundService") :: SoundService

-- Static References --
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const UiCore = Shared:WaitForChild("Utilities"):WaitForChild("UI"):WaitForChild("Core") :: Folder

-- Libraries --
const PetLabelStyle = require(UiCore:WaitForChild("PetLabelStyle"))
const RusticAssets = require(UiCore:WaitForChild("RusticAssets"))

-- Configs --
const STAT_KEYS = table.freeze({ "Speed", "Altitude", "Duration", "Distance" })
const STAT_UNITS = table.freeze({
	Speed = " studs/s",
	Altitude = " studs",
	Duration = "s",
	Distance = " studs",
})
const LANDING_CUES = table.freeze({
	{ name = "RunLandingSuccess", asset = "136993031050456", volume = 0.35 },
	{ name = "RunLandingBackground", asset = "95419260268767", volume = 0.18 },
})

export type StatRowUi = {
	caption: TextLabel,
	amount: TextLabel,
	empty: ImageLabel,
	clip: Frame,
	full: ImageLabel,
	pulse: UIScale,
}

export type RunResultsUi = {
	Gui: ScreenGui,
	Panel: ImageLabel,
	Scale: UIScale,
	Title: TextLabel,
	Reward: Frame,
	RewardScale: UIScale,
	RewardLayout: UIListLayout,
	Earnings: Frame,
	Footer: TextLabel,
	CashIcon: ImageLabel,
	Total: TextLabel,
	Luck: Frame,
	CloverIcon: ImageLabel,
	LuckGain: TextLabel,
	Rows: { [string]: StatRowUi },
}

-- Tables --
const RunResultsPanelHelper = {
	STAT_KEYS = STAT_KEYS,
	STAT_UNITS = STAT_UNITS,
}

-- Local Functions --
const function CreateTextLabel(Parent: Instance, Name: string, Size: number): TextLabel
	const Text = Instance.new("TextLabel")
	Text.Name, Text.BackgroundTransparency = Name, 1
	Text.Font, Text.TextColor3 = Enum.Font.FredokaOne, Color3.fromRGB(69, 44, 29)
	Text.TextSize, Text.TextScaled = Size, true
	Text.TextXAlignment = Enum.TextXAlignment.Left
	const Limit = Instance.new("UITextSizeConstraint")
	Limit.MinTextSize, Limit.MaxTextSize, Limit.Parent = 12, Size, Text
	Text.Parent = Parent
	return Text
end

const function ResolveRunBarAsset(Key: string): string
	if Key == "Speed" then
		return RusticAssets.RunBarSpeed
	elseif Key == "Altitude" then
		return RusticAssets.RunBarAltitude
	elseif Key == "Duration" then
		return RusticAssets.RunBarDuration
	end
	return RusticAssets.RunBarDistance
end

-- Functions --

-- ============================================================================
-- 1. SOUND PRELOAD & PANEL CONSTRUCTION
-- ============================================================================

--[=[
	Creates and preloads landing SFX Sound instances bound to the given Janitor lifetime.
	@param lifetime Owning Janitor.
	@return Array of landing Sound instances.
]=]
function RunResultsPanelHelper.createLandingSounds(lifetime: any): { Sound }
	const Sounds = {} :: { Sound }
	for _, Cue in ipairs(LANDING_CUES) do
		const SoundNode = Instance.new("Sound")
		SoundNode.Name, SoundNode.SoundId, SoundNode.Volume = Cue.name, "rbxassetid://" .. Cue.asset, Cue.volume
		SoundNode:SetAttribute("AudioCategory", "SFX")
		SoundNode.Parent = SoundService
		lifetime:Add(SoundNode)
		table.insert(Sounds, SoundNode)
	end
	const PreloadThread = task.spawn(function()
		pcall(ContentProvider.PreloadAsync, ContentProvider, Sounds)
	end)
	lifetime:Add(function()
		if coroutine.status(PreloadThread) ~= "dead" then
			task.cancel(PreloadThread)
		end
	end)
	return Sounds
end

--[=[
	Constructs the RunResultsGui ScreenGui and all stat/reward sub-controls.
	@param playerGui Owning PlayerGui.
	@param lifetime Owning Janitor.
	@return RunResultsUi record.
]=]
function RunResultsPanelHelper.createPanelUi(playerGui: PlayerGui, lifetime: any): RunResultsUi
	const Gui = Instance.new("ScreenGui")
	Gui.Name, Gui.ResetOnSpawn, Gui.DisplayOrder = "RunResultsGui", false, 39
	Gui.ScreenInsets, Gui.Enabled, Gui.Parent = Enum.ScreenInsets.CoreUISafeInsets, false, playerGui
	lifetime:Add(Gui)

	const Panel = Instance.new("ImageLabel")
	Panel.Name, Panel.Image, Panel.BackgroundTransparency = "RunPanel", RusticAssets.RunPanel, 1
	Panel.ScaleType, Panel.SliceCenter = Enum.ScaleType.Slice, Rect.new(20, 20, 660, 126)
	Panel.Active = true
	Panel.AnchorPoint, Panel.Position, Panel.Parent = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.25), Gui

	const Scale = Instance.new("UIScale")
	Scale.Parent = Panel

	const Title = CreateTextLabel(Panel, "Title", 26)
	PetLabelStyle.name(Title)
	Title.TextXAlignment = Enum.TextXAlignment.Center

	const Reward = Instance.new("Frame")
	Reward.Name, Reward.BackgroundTransparency = "Reward", 1
	Reward.AnchorPoint, Reward.Parent = Vector2.new(0.5, 0.5), Panel

	const RewardScale = Instance.new("UIScale")
	RewardScale.Parent = Reward

	const RewardLayout = Instance.new("UIListLayout")
	RewardLayout.FillDirection = Enum.FillDirection.Horizontal
	RewardLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	RewardLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	RewardLayout.SortOrder, RewardLayout.Padding, RewardLayout.Parent = Enum.SortOrder.LayoutOrder, UDim.new(0, 8), Reward

	const Earnings = Instance.new("Frame")
	Earnings.Name, Earnings.BackgroundTransparency, Earnings.LayoutOrder = "Earnings", 1, 1
	Earnings.Parent = Reward

	const Footer = CreateTextLabel(Earnings, "TotalLabel", 24)
	PetLabelStyle.name(Footer)
	Footer.Text, Footer.TextScaled = "Total earned:", false

	const CashIcon = Instance.new("ImageLabel")
	CashIcon.Name, CashIcon.Image, CashIcon.BackgroundTransparency = "CashIcon", RusticAssets.Cash, 1
	CashIcon.Size, CashIcon.Parent = UDim2.fromOffset(28, 28), Earnings

	const Total = CreateTextLabel(Earnings, "Total", 25)
	Total.TextScaled = false

	const Luck = Instance.new("Frame")
	Luck.Name, Luck.BackgroundTransparency, Luck.LayoutOrder = "Luck", 1, 2
	Luck.Parent = Reward

	const CloverIcon = Instance.new("ImageLabel")
	CloverIcon.Name, CloverIcon.Image, CloverIcon.BackgroundTransparency = "CloverIcon", RusticAssets.Clover, 1
	CloverIcon.Size, CloverIcon.Position, CloverIcon.Parent = UDim2.fromOffset(28, 28), UDim2.fromOffset(0, 2), Luck

	const LuckGain = CreateTextLabel(Luck, "LuckGain", 25)
	LuckGain.TextScaled = false

	PetLabelStyle.money(Total)
	PetLabelStyle.money(LuckGain)

	const Rows = {} :: { [string]: StatRowUi }
	for _, Key: string in ipairs(STAT_KEYS) do
		const Caption = CreateTextLabel(Panel, Key, 19)
		const Amount = CreateTextLabel(Panel, Key .. "Amount", 20)
		PetLabelStyle.money(Amount)

		const Empty = Instance.new("ImageLabel")
		Empty.Name, Empty.Image, Empty.BackgroundTransparency = Key .. "Bar", RusticAssets.StatBarEmpty, 1
		Empty.AnchorPoint, Empty.Parent = Vector2.new(0.5, 0.5), Panel

		const Pulse = Instance.new("UIScale")
		Pulse.Name, Pulse.Parent = "RecordPulse", Empty

		const Clip = Instance.new("Frame")
		Clip.Name, Clip.BackgroundTransparency, Clip.ClipsDescendants = "FillClip", 1, true
		Clip.Size, Clip.Parent = UDim2.fromScale(0, 1), Empty

		const Full = Instance.new("ImageLabel")
		Full.Name, Full.Image, Full.BackgroundTransparency = "Fill", ResolveRunBarAsset(Key), 1
		Full.Parent = Clip

		Rows[Key] = { caption = Caption, amount = Amount, empty = Empty, clip = Clip, full = Full, pulse = Pulse }
	end

	return {
		Gui = Gui,
		Panel = Panel,
		Scale = Scale,
		Title = Title,
		Reward = Reward,
		RewardScale = RewardScale,
		RewardLayout = RewardLayout,
		Earnings = Earnings,
		Footer = Footer,
		CashIcon = CashIcon,
		Total = Total,
		Luck = Luck,
		CloverIcon = CloverIcon,
		LuckGain = LuckGain,
		Rows = Rows,
	}
end

return RunResultsPanelHelper
