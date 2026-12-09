--!strict
--!native
--!optimize 2

-- Services --
const UserInputService = game:GetService("UserInputService") :: UserInputService

-- Libraries --
const UtilityUiCommonHelper = require(script.Parent:WaitForChild("UtilityUiCommonHelper"))

-- Configs --
const ACTION_BUTTON_NAMES = table.freeze({ "CodesButton", "DailyRewardsButton" })
const ROW_NAMES = table.freeze({ "MusicRow", "SfxRow", "OtherPetsRow", "OwnPetsRow" })
const SLIDER_ROWS = table.freeze({ "MusicRow", "SfxRow" })
const GOLD_GRADIENT = ColorSequence.new(Color3.fromRGB(255, 221, 130), Color3.fromRGB(244, 177, 61))

type TabletTrackVisual = {
	art: Frame,
	limit: UISizeConstraint,
	height: number,
}

-- Tables --
const UtilityUiSettingsHelper = {}

-- Local Functions --
const function StyleActionButtons(Panel: Frame, Owned: any)
	for _, ButtonName: string in ipairs(ACTION_BUTTON_NAMES) do
		const Candidate = Panel:FindFirstChild(ButtonName)
		if not Candidate or not Candidate:IsA("ImageButton") then
			continue
		end
		Candidate.Position += UDim2.new(
			Candidate.Size.X.Scale * (0.5 - Candidate.AnchorPoint.X),
			Candidate.Size.X.Offset * (0.5 - Candidate.AnchorPoint.X),
			Candidate.Size.Y.Scale * (0.5 - Candidate.AnchorPoint.Y),
			Candidate.Size.Y.Offset * (0.5 - Candidate.AnchorPoint.Y)
		)
		Candidate.AnchorPoint, Candidate.ScaleType = Vector2.new(0.5, 0.5), Enum.ScaleType.Fit
		Candidate.Image, Candidate.HoverImage, Candidate.PressedImage = "", "", ""
		Candidate.BackgroundColor3, Candidate.BackgroundTransparency, Candidate.BorderSizePixel = Color3.new(1, 1, 1), 0, 0

		const Gradient = Owned:Add(Instance.new("UIGradient"), "Destroy") :: UIGradient
		Gradient.Color, Gradient.Rotation, Gradient.Parent = GOLD_GRADIENT, 90, Candidate

		const Corner = Owned:Add(Instance.new("UICorner"), "Destroy") :: UICorner
		Corner.CornerRadius, Corner.Parent = UDim.new(0, 6), Candidate

		const Stroke = Owned:Add(Instance.new("UIStroke"), "Destroy") :: UIStroke
		Stroke.Color, Stroke.Thickness, Stroke.Parent = Color3.fromRGB(105, 70, 39), 2, Candidate

		const Bevel = Owned:Add(Instance.new("Frame"), "Destroy") :: Frame
		Bevel.Name, Bevel.BackgroundColor3 = "Bevel", Color3.fromRGB(184, 119, 42)
		Bevel.Position, Bevel.Size = UDim2.new(0, 5, 1, -5), UDim2.new(1, -10, 0, 3)
		Bevel.BorderSizePixel, Bevel.ZIndex, Bevel.Parent = 0, Candidate.ZIndex + 1, Candidate

		const Highlight = Owned:Add(Instance.new("Frame"), "Destroy") :: Frame
		Highlight.Name, Highlight.BackgroundTransparency = "InnerHighlight", 1
		Highlight.Position, Highlight.Size = UDim2.fromOffset(3, 3), UDim2.new(1, -6, 1, -6)
		Highlight.ZIndex, Highlight.Parent = Candidate.ZIndex + 1, Candidate

		const HighlightCorner = Instance.new("UICorner")
		HighlightCorner.CornerRadius, HighlightCorner.Parent = UDim.new(0, 4), Highlight

		const HighlightStroke = Instance.new("UIStroke")
		HighlightStroke.Color, HighlightStroke.Thickness, HighlightStroke.Transparency, HighlightStroke.Parent =
			Color3.fromRGB(255, 246, 196), 1, 0.3, Highlight

		const Caption = Candidate:FindFirstChild("Caption")
		if Caption and Caption:IsA("GuiObject") then
			Caption.AnchorPoint, Caption.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
			Caption.Size, Caption.ZIndex = UDim2.new(1, -12, 1, -8), Candidate.ZIndex + 2
		end
	end
end

-- Functions --

-- ============================================================================
-- 1. SETTINGS SCREEN RESPONSIVE LAYOUT & ACTION BUTTONS
-- ============================================================================

--[=[
	Binds Codes/DailyRewards navigation buttons, gold button chrome, and compact/tablet reflow on SettingsGui.
	@param gui SettingsGui ScreenGui.
	@param owned Screen Janitor.
	@param onOpenCode Callback closing settings and opening CodeGui.
	@param onOpenDaily Callback closing settings and opening DailyRewardsGui.
	@param onClose Callback closing SettingsGui.
]=]
function UtilityUiSettingsHelper.bindSettingsScreen(
	gui: ScreenGui,
	owned: any,
	onOpenCode: () -> (),
	onOpenDaily: () -> (),
	onClose: () -> ()
)
	UtilityUiCommonHelper.bindClick(gui, owned, "SettingsFrame.CodesButton", onOpenCode)
	UtilityUiCommonHelper.bindClick(gui, owned, "SettingsFrame.DailyRewardsButton", onOpenDaily)

	const PanelNode = gui:FindFirstChild("SettingsFrame")
	if not PanelNode or not PanelNode:IsA("Frame") then
		return
	end

	StyleActionButtons(PanelNode, owned)
	UtilityUiCommonHelper.attachCloseButton(PanelNode, owned, onClose)

	const DesktopSaved = {} :: { [Instance]: { [string]: any } }
	for _, RowName: string in ipairs(ROW_NAMES) do
		const Row = PanelNode:FindFirstChild(RowName) :: GuiObject
		const Control = (Row:FindFirstChild("Track") or Row:FindFirstChild("Toggle")) :: GuiObject
		const CenterOffset = UDim2.new(
			Control.Size.X.Scale * (0.5 - Control.AnchorPoint.X),
			Control.Size.X.Offset * (0.5 - Control.AnchorPoint.X),
			Control.Size.Y.Scale * (0.5 - Control.AnchorPoint.Y),
			Control.Size.Y.Offset * (0.5 - Control.AnchorPoint.Y)
		)
		DesktopSaved[Control] = { AnchorPoint = Vector2.new(0.5, 0.5), Position = Control.Position + CenterOffset }
	end

	const function ApplyLayout(Item: Instance, Properties: { [string]: any })
		local Saved = DesktopSaved[Item]
		if not Saved then
			Saved = {}
			DesktopSaved[Item] = Saved
		end
		const DynamicItem = Item :: any
		for PropertyName: string, Value: any in pairs(Properties) do
			if Saved[PropertyName] == nil then
				Saved[PropertyName] = DynamicItem[PropertyName]
			end
			DynamicItem[PropertyName] = Value
		end
	end

	const function RestoreLayout()
		for Item, Properties: { [string]: any } in pairs(DesktopSaved) do
			const DynamicItem = Item :: any
			for PropertyName: string, Value: any in pairs(Properties) do
				DynamicItem[PropertyName] = Value
			end
		end
		table.clear(DesktopSaved)
	end

	const TabletTracks = {} :: { [string]: TabletTrackVisual }
	for _, RowName: string in ipairs(SLIDER_ROWS) do
		const Row = PanelNode:FindFirstChild(RowName) :: GuiObject
		const Track = Row:FindFirstChild("Track") :: GuiObject
		const Art = owned:Add(Instance.new("Frame"), "Destroy") :: Frame
		Art.Name = "TabletTrackArt"
		Art.BackgroundColor3, Art.BackgroundTransparency = Track.BackgroundColor3, Track.BackgroundTransparency
		Art.BorderSizePixel, Art.ZIndex = 0, Track.ZIndex
		Art.AnchorPoint, Art.Position = Vector2.new(0, 0.5), UDim2.fromScale(0, 0.5)
		Art.Size, Art.Visible, Art.Parent = UDim2.new(1, 0, 0, Track.Size.Y.Offset), false, Track
		const ExistingCorner = Track:FindFirstChildWhichIsA("UICorner")
		if ExistingCorner then
			ExistingCorner:Clone().Parent = Art
		end
		const Limit = owned:Add(Instance.new("UISizeConstraint"), "Destroy") :: UISizeConstraint
		const Fill = Track:FindFirstChild("Fill")
		if Fill then
			Limit.Parent = Fill
		end
		TabletTracks[RowName] = { art = Art, limit = Limit, height = Track.Size.Y.Offset }
	end

	const function FitSettings()
		const Available = gui.AbsoluteSize
		if Available.X <= 0 or Available.Y <= 0 then
			return
		end
		RestoreLayout()
		for _, TrackVisual: TabletTrackVisual in pairs(TabletTracks) do
			TrackVisual.art.Visible, TrackVisual.limit.MaxSize = false, Vector2.new(1e6, 1e6)
		end

		if Available.X >= 720 and Available.Y >= 600 then
			const ScaleFactor = PanelNode.AbsoluteSize.X / math.max(1, PanelNode.Size.X.Offset)
			if ScaleFactor > 0 and UserInputService.TouchEnabled then
				for RowName: string, Visual: TabletTrackVisual in pairs(TabletTracks) do
					const Row = PanelNode:FindFirstChild(RowName) :: GuiObject
					const Track, Thumb = Row:FindFirstChild("Track") :: GuiObject, Row:FindFirstChild("Thumb") :: GuiObject
					const HitHeight = math.ceil(44 / ScaleFactor)
					Visual.art.Visible, Visual.limit.MaxSize = true, Vector2.new(1e6, Visual.height)
					const TrackCenter = Track.Position + UDim2.new(
						Track.Size.X.Scale * (0.5 - Track.AnchorPoint.X),
						Track.Size.X.Offset * (0.5 - Track.AnchorPoint.X),
						Track.Size.Y.Scale * (0.5 - Track.AnchorPoint.Y),
						Track.Size.Y.Offset * (0.5 - Track.AnchorPoint.Y)
					)
					ApplyLayout(Track, {
						AnchorPoint = Vector2.new(0.5, 0.5),
						Position = TrackCenter,
						Size = UDim2.new(Track.Size.X.Scale, Track.Size.X.Offset, 0, HitHeight),
						BackgroundTransparency = 1,
					})
					const Fill = Track:FindFirstChild("Fill")
					if Fill then
						ApplyLayout(Fill, { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.fromScale(0, 0.5), ZIndex = Track.ZIndex + 1 })
					end
					ApplyLayout(Thumb, { Size = UDim2.fromOffset(math.max(HitHeight, Thumb.Size.X.Offset), math.max(HitHeight, Thumb.Size.Y.Offset)) })
				end
			end
			return
		end

		const Width, Height = math.min(622, Available.X * 0.9), math.min(575, Available.Y * 0.88)
		const Columns = if Width >= 500 and Height < 460 then 2 else 1
		const RowWidth = (Width - 24 - (Columns - 1) * 8) / Columns
		const RowHeight = (Height - 110 - (4 / Columns - 1) * 8) / (4 / Columns)

		ApplyLayout(PanelNode, { Size = UDim2.fromOffset(Width, Height) })
		const Artwork = PanelNode:FindFirstChild("Artwork")
		if Artwork then
			ApplyLayout(Artwork, { Size = UDim2.fromScale(1, 1) })
		end
		const UtilityClose = PanelNode:FindFirstChild("UtilityCloseButton")
		if UtilityClose then
			ApplyLayout(UtilityClose, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(1, -28, 0, 28), Size = UDim2.fromOffset(44, 44) })
		end

		for Index, RowName: string in ipairs(ROW_NAMES) do
			const Row = PanelNode:FindFirstChild(RowName) :: GuiObject
			const RowPos = UDim2.fromOffset(12 + ((Index - 1) % Columns) * (RowWidth + 8), 50 + math.floor((Index - 1) / Columns) * (RowHeight + 8))
			ApplyLayout(Row, { Position = RowPos, Size = UDim2.fromOffset(RowWidth, RowHeight) })
			const Track = Row:FindFirstChild("Track")
			if Track then
				ApplyLayout(Row:FindFirstChild("Title") :: Instance, { Position = UDim2.fromOffset(10, 0), Size = UDim2.new(1, -70, 0, 18), TextSize = 16 })
				ApplyLayout(Row:FindFirstChild("Description") :: Instance, { Visible = false })
				ApplyLayout(Row:FindFirstChild("Value") :: Instance, { Position = UDim2.new(1, -60, 0, 0), Size = UDim2.fromOffset(52, 18), TextSize = 16 })
				ApplyLayout(Track, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 1, -24), Size = UDim2.new(1, -24, 0, 44) })
				ApplyLayout(Row:FindFirstChild("Thumb") :: Instance, { Size = UDim2.fromOffset(44, 44) })
			else
				ApplyLayout(Row:FindFirstChild("Title") :: Instance, { Position = UDim2.fromOffset(10, 4), Size = UDim2.new(1, -110, 1, -8), TextSize = 18 })
				ApplyLayout(Row:FindFirstChild("State") :: Instance, { Visible = false })
				ApplyLayout(Row:FindFirstChild("Toggle") :: Instance, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(1, -54, 0.5, 0), Size = UDim2.fromOffset(88, 48) })
			end
		end

		for Index, ButtonName: string in ipairs(ACTION_BUTTON_NAMES) do
			const ActionBtn = PanelNode:FindFirstChild(ButtonName) :: GuiObject
			ApplyLayout(ActionBtn, { Position = UDim2.new((Index - 0.5) / 2, 0, 1, -28), Size = UDim2.fromOffset((Width - 36) / 2, 44) })
			const Caption = ActionBtn:FindFirstChild("Caption")
			if Caption then
				ApplyLayout(Caption, { TextSize = 18, TextWrapped = false })
			end
		end
	end

	owned:Add(gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(FitSettings))
	owned:Add(PanelNode:GetPropertyChangedSignal("AbsoluteSize"):Connect(FitSettings))
	owned:Add(UserInputService:GetPropertyChangedSignal("TouchEnabled"):Connect(FitSettings))
	owned:Add(RestoreLayout, true)
	FitSettings()
end

return UtilityUiSettingsHelper
