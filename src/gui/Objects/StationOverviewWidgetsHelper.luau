--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const TweenService = game:GetService("TweenService") :: TweenService

-- Static References --
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const UiCore = Shared:WaitForChild("Utilities"):WaitForChild("UI"):WaitForChild("Core") :: Folder

-- Libraries --
const RusticAssets = require(UiCore:WaitForChild("RusticAssets"))
const StationOverviewDrawerHelper = require(script.Parent:WaitForChild("StationOverviewDrawerHelper"))

-- Configs --
const WOOD_COLOR = Color3.fromRGB(133, 74, 45)
const INK_COLOR = Color3.fromRGB(74, 42, 33)
const PAPER_COLOR = Color3.fromRGB(245, 227, 182)
const TEAL_COLOR = Color3.fromRGB(49, 141, 131)
const GOLD_COLOR = Color3.fromRGB(229, 170, 65)

const ZONE_NAMES = table.freeze({ "Grasslands", "Desert", "Mountains", "Ocean" })
const RARITY_COLORS: { [string]: Color3 } = table.freeze({
	Common = Color3.fromRGB(111, 139, 91),
	Rare = TEAL_COLOR,
	Epic = Color3.fromRGB(139, 99, 161),
	Legendary = GOLD_COLOR,
	Mythic = Color3.fromRGB(219, 104, 76),
})

export type ActionButton = StationOverviewDrawerHelper.ActionButton
export type OverviewRow = StationOverviewDrawerHelper.OverviewRow
export type OverviewUi = StationOverviewDrawerHelper.OverviewUi

-- Tables --
const StationOverviewWidgetsHelper = {
	WOOD_COLOR = WOOD_COLOR,
	INK_COLOR = INK_COLOR,
	PAPER_COLOR = PAPER_COLOR,
	TEAL_COLOR = TEAL_COLOR,
	GOLD_COLOR = GOLD_COLOR,
	ZONE_NAMES = ZONE_NAMES,
	RARITY_COLORS = RARITY_COLORS,
}

-- Functions --
-- ============================================================================
-- 1. PRIMITIVES & DRAWER DELEGATION
-- ============================================================================

--[=[
	Creates a FredokaOne left-aligned TextLabel inside parent.
]=]
function StationOverviewWidgetsHelper.createText(
	parent: Instance, name: string, value: string, position: UDim2, size: UDim2, color: Color3?
): TextLabel
	const Label = Instance.new("TextLabel")
	Label.Name, Label.Text, Label.Position, Label.Size = name, value, position, size
	Label.BackgroundTransparency, Label.Font, Label.TextSize = 1, Enum.Font.FredokaOne, 22
	Label.TextColor3 = color or INK_COLOR
	Label.TextXAlignment, Label.TextTruncate = Enum.TextXAlignment.Left, Enum.TextTruncate.AtEnd
	Label.TextStrokeColor3, Label.TextStrokeTransparency = INK_COLOR, 0.85
	Label.Parent = parent
	return Label
end

--[=[
	Applies a 12px UICorner and border UIStroke to a GuiObject.
]=]
function StationOverviewWidgetsHelper.applyBorder(target: GuiObject, color: Color3, thickness: number)
	const Corner = Instance.new("UICorner")
	Corner.CornerRadius, Corner.Parent = UDim.new(0, 12), target

	const Stroke = Instance.new("UIStroke")
	Stroke.Color, Stroke.Thickness, Stroke.ApplyStrokeMode = color, thickness, Enum.ApplyStrokeMode.Border
	Stroke.Parent = target
end

--[=[
	Creates an overview drawer action ImageButton (GrowAll, EquipBest, Unequip, or generic Action).
]=]
function StationOverviewWidgetsHelper.createAction(
	parent: Instance, name: string, captionText: string, position: UDim2, size: UDim2
): ActionButton
	const IsDrawerAction = name == "GrowAll" or name == "EquipBest" or name == "Unequip"
	const Button = Instance.new("ImageButton")
	Button.Name = name
	Button.Image = if name == "GrowAll" or name == "EquipBest"
		then RusticAssets.GrowAll
		elseif name == "Unequip" then RusticAssets.UnequipAction
		else RusticAssets.Action
	Button.HoverImage = if IsDrawerAction then "" else RusticAssets.ActionHover
	Button.PressedImage = if IsDrawerAction then "" else RusticAssets.ActionPressed
	Button.ScaleType, Button.BackgroundTransparency = Enum.ScaleType.Fit, 1
	Button.Position, Button.Size, Button.Active, Button.Selectable = position, size, true, true
	Button.Parent = parent

	const Title = StationOverviewWidgetsHelper.createText(
		Button, "Label", captionText, UDim2.fromScale(0.08, 0.08), UDim2.fromScale(0.84, 0.78), PAPER_COLOR
	)
	Title.TextXAlignment, Title.TextScaled, Title.TextStrokeTransparency = Enum.TextXAlignment.Center, true, 0.25

	const SizeConstraint = Instance.new("UITextSizeConstraint")
	SizeConstraint.MaxTextSize, SizeConstraint.MinTextSize, SizeConstraint.Parent = 24, 12, Title

	return Button :: ActionButton
end

--[=[
	Creates, registers, and plays a Tween on target inside owner Janitor under key.
]=]
function StationOverviewWidgetsHelper.playTween(
	target: Instance, duration: number, style: Enum.EasingStyle, direction: Enum.EasingDirection, properties: { [string]: any }, owner: any, key: any
): Tween
	const Animation = TweenService:Create(target, TweenInfo.new(duration, style, direction), properties)
	owner:Add(Animation, "Cancel", key)
	Animation:Play()
	return Animation
end

--[=[
	Constructs StationOverviewGui, the right-side Pets/Eggs tab buttons, and the slide-out overview Drawer.
]=]
function StationOverviewWidgetsHelper.buildOverviewUi(playerGui: PlayerGui, cleanup: any): OverviewUi
	return StationOverviewDrawerHelper.buildDrawer(playerGui, cleanup, StationOverviewWidgetsHelper)
end

return StationOverviewWidgetsHelper
