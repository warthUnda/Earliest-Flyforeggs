--!strict
--!native
--!optimize 2

-- Configs --
const ROW_NAMES = table.freeze({ "MusicRow", "SfxRow", "OtherPetsRow", "OwnPetsRow" })
const SLIDER_REQUIRED = table.freeze({ "Track", "Thumb", "Value" })
const TOGGLE_REQUIRED = table.freeze({ "Toggle", "State" })

const ROW_GRADIENT = ColorSequence.new(Color3.fromRGB(250, 229, 181), Color3.fromRGB(234, 208, 158))
const HANDLE_ON_GRADIENT = ColorSequence.new(Color3.fromRGB(183, 239, 122), Color3.fromRGB(78, 148, 58))
const HANDLE_OFF_GRADIENT = ColorSequence.new(Color3.fromRGB(205, 197, 180), Color3.fromRGB(132, 118, 104))

-- Tables --
const PlayerSettingsRowStyleHelper = {
	HANDLE_ON_GRADIENT = HANDLE_ON_GRADIENT,
	HANDLE_OFF_GRADIENT = HANDLE_OFF_GRADIENT,
}

-- Functions --

-- ============================================================================
-- 1. SETTINGS ROW VALIDATION & CHROME STYLING
-- ============================================================================

--[=[
	Validates that SettingsFrame contains all four audio/pet rows and their required child controls.
	@param panel SettingsFrame GuiObject.
	@return True when complete.
]=]
function PlayerSettingsRowStyleHelper.hasRequiredRows(panel: GuiObject): boolean
	for _, RowName: string in ipairs(ROW_NAMES) do
		const Row = panel:FindFirstChild(RowName)
		if not Row then
			return false
		end
		const IsSlider = RowName == "MusicRow" or RowName == "SfxRow"
		const RequiredChildren = if IsSlider then SLIDER_REQUIRED else TOGGLE_REQUIRED
		for _, ChildName: string in ipairs(RequiredChildren) do
			if not Row:FindFirstChild(ChildName) then
				return false
			end
		end
		if not IsSlider then
			const ToggleObj = Row:FindFirstChild("Toggle")
			if not ToggleObj or not ToggleObj:FindFirstChild("Knob") then
				return false
			end
		end
	end
	return true
end

--[=[
	Applies parchment row gradients, inner highlights, centered anchors, and green knob gradients to SettingsFrame rows.
	@param panel SettingsFrame GuiObject.
	@param owned Screen Janitor.
]=]
function PlayerSettingsRowStyleHelper.styleSettingsRows(panel: GuiObject, owned: any)
	for _, RowName: string in ipairs(ROW_NAMES) do
		const Row = panel:FindFirstChild(RowName) :: GuiObject
		Row.BackgroundColor3, Row.BackgroundTransparency = Color3.new(1, 1, 1), 0

		const Gradient = owned:Add(Instance.new("UIGradient"), "Destroy") :: UIGradient
		Gradient.Color, Gradient.Rotation, Gradient.Parent = ROW_GRADIENT, 90, Row

		const Highlight = owned:Add(Instance.new("Frame"), "Destroy") :: Frame
		Highlight.Name, Highlight.BackgroundTransparency = "InnerHighlight", 1
		Highlight.Position, Highlight.Size = UDim2.fromOffset(3, 3), UDim2.new(1, -6, 1, -6)
		Highlight.BorderSizePixel, Highlight.Parent = 0, Row

		const Corner = Instance.new("UICorner")
		Corner.CornerRadius, Corner.Parent = UDim.new(0, 5), Highlight

		const Stroke = Instance.new("UIStroke")
		Stroke.Color, Stroke.Transparency, Stroke.Thickness, Stroke.Parent =
			Color3.fromRGB(255, 248, 213), 0.35, 1, Highlight

		const ThumbChild = Row:FindFirstChild("Thumb")
		const ToggleChild = Row:FindFirstChild("Toggle")
		const TrackChild = Row:FindFirstChild("Track")
		const Handle = (if ThumbChild then ThumbChild else (ToggleChild :: Instance):FindFirstChild("Knob")) :: GuiObject
		const Control = (if TrackChild then TrackChild else ToggleChild) :: GuiObject

		Control.Position += UDim2.new(
			Control.Size.X.Scale * (0.5 - Control.AnchorPoint.X),
			Control.Size.X.Offset * (0.5 - Control.AnchorPoint.X),
			Control.Size.Y.Scale * (0.5 - Control.AnchorPoint.Y),
			Control.Size.Y.Offset * (0.5 - Control.AnchorPoint.Y)
		)
		Control.AnchorPoint = Vector2.new(0.5, 0.5)
		if Control:IsA("ImageButton") and Control.Name == "Toggle" then
			Control.ScaleType = Enum.ScaleType.Fit
		end

		const HandleGradient = owned:Add(Instance.new("UIGradient"), "Destroy") :: UIGradient
		HandleGradient.Name, HandleGradient.Rotation, HandleGradient.Parent = "HandleGradient", 90, Handle
		HandleGradient.Color = HANDLE_ON_GRADIENT

		Handle.BackgroundColor3 = Color3.new(1, 1, 1)
		const HandleStroke = owned:Add(Instance.new("UIStroke"), "Destroy") :: UIStroke
		HandleStroke.Color, HandleStroke.Thickness, HandleStroke.Parent = Color3.fromRGB(57, 102, 43), 1.5, Handle
	end
end

return PlayerSettingsRowStyleHelper
