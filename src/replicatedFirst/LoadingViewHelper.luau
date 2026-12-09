--!strict
--!native
--!optimize 2

-- Configs --
export type LoadingElements = {
	Gui: ScreenGui,
	Canvas: Frame,
	Scale: UIScale,
	Glider: ImageLabel,
	ProgressText: TextLabel,
	Fill: Frame,
	Pulse: Frame,
}

-- Tables --
const LoadingViewHelper = {}

-- Functions --
-- ============================================================================
-- 1. LOADING SCREEN VIEW CONSTRUCTION
-- ============================================================================

const function CreateRoundedFrame(Parent: Instance, Color: Color3, Size: UDim2, Position: UDim2): Frame
	const FrameObj = Instance.new("Frame")
	FrameObj.Size = Size
	FrameObj.Position = Position
	FrameObj.BackgroundColor3 = Color
	FrameObj.BorderSizePixel = 0
	const Corner = Instance.new("UICorner")
	Corner.CornerRadius = UDim.new(0.5, 0)
	Corner.Parent = FrameObj
	FrameObj.Parent = Parent
	return FrameObj
end

const function CreateCloud(Canvas: Frame, ScaleX: number, ScaleY: number, Factor: number)
	const Group = Instance.new("Frame")
	Group.AnchorPoint = Vector2.new(0.5, 0.5)
	Group.Position = UDim2.fromScale(ScaleX, ScaleY)
	Group.Size = UDim2.fromOffset(260 * Factor, 100 * Factor)
	Group.BackgroundTransparency = 1
	Group.Parent = Canvas
	const PuffBounds = {
		{ 0, 0.4, 1, 0.6 },
		{ 0.15, 0, 0.38, 1 },
		{ 0.45, 0.16, 0.34, 0.84 },
	}
	for _, Bounds: { number } in ipairs(PuffBounds) do
		const Puff = CreateRoundedFrame(
			Group,
			Color3.new(1, 1, 1),
			UDim2.fromScale(Bounds[3], Bounds[4]),
			UDim2.fromScale(Bounds[1], Bounds[2])
		)
		Puff.BackgroundTransparency = 0.88
	end
end

const function CreateLabel(Parent: Instance, Text: string, OffsetY: number, TextSize: number): TextLabel
	const Result = Instance.new("TextLabel")
	Result.AnchorPoint = Vector2.new(0.5, 0.5)
	Result.Position = UDim2.new(0.5, 0, 0, OffsetY)
	Result.Size = UDim2.new(0.95, 0, 0, TextSize * 2)
	Result.BackgroundTransparency = 1
	Result.TextColor3 = Color3.fromRGB(246, 249, 241)
	Result.Text = Text
	Result.Font = Enum.Font.GothamBold
	Result.TextSize = TextSize
	Result.Parent = Parent
	return Result
end

--[=[
	Builds the procedural `FlightLoading` ScreenGui hierarchy for `ReplicatedFirst`.
	@return LoadingElements -- References to animated loading screen elements.
]=]
function LoadingViewHelper.Build(): LoadingElements
	const Gui = Instance.new("ScreenGui")
	Gui.Name = "FlightLoading"
	Gui.ResetOnSpawn = false
	Gui.IgnoreGuiInset = true
	Gui.DisplayOrder = 1000

	const Canvas = Instance.new("Frame")
	Canvas.Name = "Sky"
	Canvas.Size = UDim2.fromScale(1, 1)
	Canvas.BackgroundColor3 = Color3.new(1, 1, 1)
	Canvas.BorderSizePixel = 0
	Canvas.Active = true
	Canvas.ClipsDescendants = true
	Canvas.Parent = Gui

	const SkyGradient = Instance.new("UIGradient")
	SkyGradient.Rotation = 90
	SkyGradient.Color = ColorSequence.new(Color3.fromRGB(30, 82, 115), Color3.fromRGB(101, 184, 187))
	SkyGradient.Parent = Canvas

	CreateCloud(Canvas, -0.02, 0.24, 1.8)
	CreateCloud(Canvas, 1.03, 0.42, 2.3)
	CreateCloud(Canvas, 0.1, 1, 3.2)
	CreateCloud(Canvas, 0.8, 1.06, 4)

	const Content = Instance.new("Frame")
	Content.Name = "Content"
	Content.AnchorPoint = Vector2.new(0.5, 0.5)
	Content.Position = UDim2.fromScale(0.5, 0.5)
	Content.Size = UDim2.fromOffset(560, 376)
	Content.BackgroundTransparency = 1
	Content.Parent = Canvas

	const Scale = Instance.new("UIScale")
	Scale.Parent = Content

	const Sun = CreateRoundedFrame(Content, Color3.fromRGB(255, 226, 156), UDim2.fromOffset(148, 148), UDim2.fromOffset(280, 80))
	Sun.Name = "Sun"
	Sun.AnchorPoint = Vector2.new(0.5, 0.5)
	Sun.BackgroundTransparency = 0.16

	const Halo = Instance.new("UIStroke")
	Halo.Color = Color3.fromRGB(255, 238, 191)
	Halo.Thickness = 12
	Halo.Transparency = 0.85
	Halo.Parent = Sun

	const Glider = Instance.new("ImageLabel")
	Glider.Name = "Glider"
	Glider.Image = "rbxassetid://88271203960523"
	Glider.ImageRectOffset = Vector2.new(6, 77)
	Glider.ImageRectSize = Vector2.new(246, 101)
	Glider.AnchorPoint = Vector2.new(0.5, 0.5)
	Glider.Position = UDim2.fromOffset(280, 88)
	Glider.Size = UDim2.fromOffset(320, 132)
	Glider.BackgroundTransparency = 1
	Glider.Rotation = -8
	Glider.ScaleType = Enum.ScaleType.Fit
	Glider.Parent = Content

	const Shadow = CreateLabel(Content, "GLIDE FOR EGGS", 212, 52)
	Shadow.Name = "TitleShadow"
	Shadow.Font = Enum.Font.FredokaOne
	Shadow.TextColor3 = Color3.fromRGB(20, 61, 78)

	const Title = CreateLabel(Content, "GLIDE FOR EGGS", 207, 52)
	Title.Name = "Title"
	Title.Font = Enum.Font.FredokaOne
	Title.TextStrokeColor3 = Color3.fromRGB(26, 69, 88)
	Title.TextStrokeTransparency = 0

	const GoldGradient = Instance.new("UIGradient")
	GoldGradient.Rotation = 90
	GoldGradient.Color = ColorSequence.new(Color3.fromRGB(255, 245, 194), Color3.fromRGB(255, 192, 77))
	GoldGradient.Parent = Title

	const Tagline = CreateLabel(Content, "Fly farther. Find your next favorite pet.", 254, 18)
	Tagline.Name = "Tagline"
	Tagline.TextTransparency = 0.12

	const ProgressText = CreateLabel(Content, "Preparing for takeoff...", 307, 18)
	ProgressText.Name = "Status"

	const Track = CreateRoundedFrame(Content, Color3.fromRGB(24, 71, 91), UDim2.fromOffset(420, 16), UDim2.fromOffset(280, 340))
	Track.Name = "ProgressTrack"
	Track.AnchorPoint = Vector2.new(0.5, 0.5)
	Track.ClipsDescendants = true

	const Border = Instance.new("UIStroke")
	Border.Color = Color3.fromRGB(218, 242, 228)
	Border.Transparency = 0.65
	Border.Thickness = 1.5
	Border.Parent = Track

	const Fill = CreateRoundedFrame(Track, Color3.fromRGB(255, 204, 96), UDim2.fromScale(0, 1), UDim2.fromScale(0, 0))
	Fill.Name = "Fill"
	const Shine = GoldGradient:Clone()
	Shine.Parent = Fill

	const Pulse = CreateRoundedFrame(Track, Color3.fromRGB(255, 221, 134), UDim2.fromScale(0.2, 1), UDim2.fromScale(-0.2, 0))
	Pulse.Name = "Indeterminate"

	return {
		Gui = Gui,
		Canvas = Canvas,
		Scale = Scale,
		Glider = Glider,
		ProgressText = ProgressText,
		Fill = Fill,
		Pulse = Pulse,
	}
end

return table.freeze(LoadingViewHelper)
