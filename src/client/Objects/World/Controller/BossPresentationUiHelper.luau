--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const TweenService = game:GetService("TweenService") :: TweenService

-- Libraries --
const NumberFormat = require(ReplicatedStorage.Shared.Utilities.Economy.Core.NumberFormat)

-- Configs --
export type Binding = {
	model: Model,
	bossId: number,
	janitor: any,
	healthGui: SurfaceGui?,
	healthFill: Frame?,
	healthText: TextLabel?,
	flash: Frame?,
	surfaceEnabled: { [SurfaceGui]: boolean },
}

const OUTCOME_COLORS: { [string]: Color3 } = {
	blocked = Color3.fromRGB(255, 183, 77),
	defeated = Color3.fromRGB(111, 255, 153),
	gate = Color3.fromRGB(255, 105, 105),
}

-- Local Functions --
const function CreateLabel(Parent: Instance, Name: string, Size: UDim2, Position: UDim2): TextLabel
	const Result = Instance.new("TextLabel")
	Result.Name = Name
	Result.Size = Size
	Result.Position = Position
	Result.BackgroundTransparency = 1
	Result.Font = Enum.Font.GothamBold
	Result.TextColor3 = Color3.new(1, 1, 1)
	Result.TextScaled = true
	Result.TextStrokeTransparency = 0.35
	Result.Parent = Parent
	return Result
end

const function CreateRoundedFrame(
	Parent: Instance,
	Name: string,
	Size: UDim2,
	Position: UDim2,
	CornerRadius: number?
): Frame
	const Result = Instance.new("Frame")
	Result.Name = Name
	Result.Size = Size
	Result.Position = Position
	Result.BorderSizePixel = 0
	Result.Parent = Parent
	const Corner = Instance.new("UICorner")
	Corner.CornerRadius = UDim.new(0, CornerRadius or 14)
	Corner.Parent = Result
	return Result
end

-- Tables --
const BossPresentationUiHelper = {}

-- Functions --
-- ============================================================================
-- 1. BOSS HEALTH SURFACE GUI & IMPACT TOAST PRESENTATION
-- ============================================================================

--[=[
	Reads a numeric attribute from an Instance with a fallback default.
	@param Target Instance -- Source instance.
	@param Name string -- Attribute name.
	@param Fallback number -- Default value when absent or non-numeric.
	@return number -- Resolved number value.
]=]
function BossPresentationUiHelper.NumberAttribute(Target: Instance, Name: string, Fallback: number): number
	const Value = Target:GetAttribute(Name)
	return if typeof(Value) == "number" then Value else Fallback
end

--[=[
	Creates the BossImpactGui ScreenGui and impact toast TextLabel for a spawned character.
	@param GuiParent PlayerGui -- Local player's PlayerGui container.
	@return ScreenGui -- Created impact ScreenGui.
	@return TextLabel -- Created impact banner TextLabel.
]=]
function BossPresentationUiHelper.CreateImpactGui(GuiParent: PlayerGui): (ScreenGui, TextLabel)
	const Gui = Instance.new("ScreenGui")
	Gui.Name = "BossImpactGui"
	Gui.ResetOnSpawn = false
	Gui.IgnoreGuiInset = true
	Gui.Parent = GuiParent

	const Text = CreateLabel(Gui, "Impact", UDim2.fromScale(0.5, 0.08), UDim2.fromScale(0.25, 0.14))
	Text.BackgroundColor3 = Color3.fromRGB(20, 22, 28)
	Text.BackgroundTransparency = 0.2
	Text.Text = ""
	Text.Visible = false
	const Corner = Instance.new("UICorner")
	Corner.CornerRadius = UDim.new(0, 10)
	Corner.Parent = Text
	return Gui, Text
end

--[=[
	Displays an impact outcome banner on the character's impact label for 0.65 seconds.
	@param Text TextLabel? -- Active character impact label.
	@param BossId number -- Hit boss numeric identifier.
	@param Outcome string -- Hit outcome ("defeated", "gate", "blocked", etc.).
	@param Damage number -- Applied boss damage amount.
	@param NextGeneration () -> number -- Callback incrementing and returning the impact generation token.
	@param CurrentGeneration () -> number -- Callback returning the latest impact generation token.
]=]
function BossPresentationUiHelper.ShowImpact(
	Text: TextLabel?,
	BossId: number,
	Outcome: string,
	Damage: number,
	NextGeneration: () -> number,
	CurrentGeneration: () -> number
)
	if not Text then
		return
	end
	const Generation = NextGeneration()
	Text.TextColor3 = OUTCOME_COLORS[Outcome] or Color3.new(1, 1, 1)
	if Outcome == "defeated" then
		Text.Text = "Boss defeated!"
	elseif Outcome == "gate" then
		Text.Text = `Defeat Boss{BossId} to continue`
	elseif Damage > 0 then
		Text.Text = "-" .. NumberFormat(Damage) .. " HP"
	else
		Text.Text = "Impact"
	end
	Text.Visible = true
	task.delay(0.65, function()
		if Generation == CurrentGeneration() and Text.Parent then
			Text.Visible = false
		end
	end)
end

--[=[
	Builds and mounts the BossHealthGui SurfaceGui onto a boss gate Panel2 part.
	@param TargetBinding Binding -- Active boss binding record.
	@param Panel BasePart -- Gate Panel2 BasePart.
	@return SurfaceGui -- Mounted BossHealthGui SurfaceGui.
]=]
function BossPresentationUiHelper.CreateHealthGui(TargetBinding: Binding, Panel: BasePart): SurfaceGui
	const Existing = Panel:FindFirstChild("BossHealthGui")
	if Existing then
		Existing:Destroy()
	end

	const Gui = Instance.new("SurfaceGui")
	Gui.Name = "BossHealthGui"
	Gui.Face = Enum.NormalId.Right
	Gui.Adornee = Panel
	Gui.AlwaysOnTop = false
	Gui.ZOffset = 2
	Gui.LightInfluence = 0
	Gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	Gui.CanvasSize = Vector2.new(math.round(Panel.Size.Z), math.round(Panel.Size.Y))

	TargetBinding.healthGui = Gui
	TargetBinding.janitor:Add(Gui, "Destroy", "HealthGui")

	const PanelFrame = Instance.new("Frame")
	PanelFrame.Name = "Panel"
	PanelFrame.AnchorPoint = Vector2.new(0.5, 0.5)
	PanelFrame.Position = UDim2.fromScale(0.5, 0.54)
	PanelFrame.Size = UDim2.new(0, math.min(math.round(Panel.Size.Z * 0.72), 450), 0.12, 0)
	PanelFrame.BackgroundTransparency = 1
	PanelFrame.Parent = Gui

	const Title = CreateLabel(PanelFrame, "Title", UDim2.fromScale(1, 0.38), UDim2.fromScale(0, 0))
	Title.Text = `Boss {TargetBinding.bossId}`
	Title.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
	Title.TextStrokeTransparency = 0.2

	const Bar = CreateRoundedFrame(PanelFrame, "HealthBar", UDim2.fromScale(1, 0.44), UDim2.fromScale(0, 0.50), 16)
	Bar.BackgroundColor3 = Color3.fromRGB(20, 22, 28)
	Bar.BackgroundTransparency = 0.35
	Bar.ClipsDescendants = true

	const BarStroke = Instance.new("UIStroke")
	BarStroke.Name = "Stroke"
	BarStroke.Color = Color3.fromRGB(0, 0, 0)
	BarStroke.Transparency = 0.3
	BarStroke.Thickness = 4
	BarStroke.Parent = Bar

	const Fill = CreateRoundedFrame(Bar, "Fill", UDim2.fromScale(1, 1), UDim2.fromScale(0, 0), 16)
	Fill.BackgroundColor3 = Color3.new(1, 1, 1)

	const Gradient = Instance.new("UIGradient")
	Gradient.Name = "HealthGradient"
	Gradient.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 60, 80)),
		ColorSequenceKeypoint.new(0.55, Color3.fromRGB(255, 105, 75)),
		ColorSequenceKeypoint.new(1.0, Color3.fromRGB(255, 175, 70)),
	})
	Gradient.Parent = Fill
	TargetBinding.healthFill = Fill

	const HealthLabel = CreateLabel(Bar, "Health", UDim2.fromScale(0.9, 0.75), UDim2.fromScale(0.05, 0.125))
	HealthLabel.ZIndex = 4
	HealthLabel.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
	HealthLabel.TextStrokeTransparency = 0.2
	TargetBinding.healthText = HealthLabel

	const Flash = Instance.new("Frame")
	Flash.Name = "HitFlash"
	Flash.Size = UDim2.fromScale(1, 1)
	Flash.BackgroundColor3 = Color3.new(1, 1, 1)
	Flash.BackgroundTransparency = 1
	Flash.BorderSizePixel = 0
	Flash.ZIndex = 5
	Flash.Parent = Bar
	const FlashCorner = Instance.new("UICorner")
	FlashCorner.CornerRadius = UDim.new(0, 16)
	FlashCorner.Parent = Flash
	TargetBinding.flash = Flash

	Gui.Parent = Panel
	return Gui
end

--[=[
	Plays a quick hit-flash overlay tween on a boss health bar.
	@param TargetBinding Binding? -- Active boss binding record.
	@param Outcome string -- Hit outcome key for flash tinting.
]=]
function BossPresentationUiHelper.FlashBoss(TargetBinding: Binding?, Outcome: string)
	if not TargetBinding or not TargetBinding.flash then
		return
	end
	const Flash = TargetBinding.flash
	Flash.BackgroundColor3 = OUTCOME_COLORS[Outcome] or Color3.new(1, 1, 1)
	Flash.BackgroundTransparency = 0.15
	const FlashTween = TweenService:Create(
		Flash,
		TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ BackgroundTransparency = 1 }
	)
	TargetBinding.janitor:Add(FlashTween, "Cancel", "ImpactTween")
	FlashTween:Play()
end

return BossPresentationUiHelper
