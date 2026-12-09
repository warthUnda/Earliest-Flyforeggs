--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const Utilities = Shared:WaitForChild("Utilities") :: Folder
const UiCore = Utilities:WaitForChild("UI"):WaitForChild("Core") :: Folder

-- Libraries --
const EggPetPools = require(Utilities:WaitForChild("EggsPets"):WaitForChild("info"):WaitForChild("EggPetPools"))
const PetLabelStyle = require(UiCore:WaitForChild("PetLabelStyle"))
const FuseMachineWindowHelper = require(script.Parent:WaitForChild("FuseMachineWindowHelper"))

-- Configs --
const PAPER_COLOR = Color3.fromRGB(241, 222, 170)
const INK_COLOR = Color3.fromRGB(100, 65, 39)
const TEAL_COLOR = Color3.fromRGB(60, 155, 137)

const MAJOR_MENUS: { [string]: boolean } = table.freeze({
	WeaponsGui = true, GearShopGui = true, ShopGui = true, SettingsGui = true,
	CodeGui = true, DailyRewardsGui = true, PetIndexGui = true,
})

const ENABLED_ACTION_GRADIENT = ColorSequence.new(Color3.fromRGB(255, 221, 123), Color3.fromRGB(237, 171, 66))
const DISABLED_ACTION_GRADIENT = ColorSequence.new(Color3.fromRGB(224, 219, 200), Color3.fromRGB(167, 162, 147))

export type ActionButton = FuseMachineWindowHelper.ActionButton
export type FusionSlotUi = FuseMachineWindowHelper.FusionSlotUi
export type FuseWindowUi = FuseMachineWindowHelper.FuseWindowUi

-- Tables --
const FuseMachineWidgetsHelper = {
	PAPER_COLOR = PAPER_COLOR,
	INK_COLOR = INK_COLOR,
	TEAL_COLOR = TEAL_COLOR,
	MAJOR_MENUS = MAJOR_MENUS,
}

-- Local Functions --
const function NextZIndex(Parent: Instance): number
	return if Parent:IsA("GuiObject") then Parent.ZIndex + 1 else 1
end

-- Functions --
-- ============================================================================
-- 1. PRIMITIVE CONTROLS & FUSE WINDOW DELEGATION
-- ============================================================================

--[=[
	Creates a transparent borderless Frame child with automatic ZIndex increment.
]=]
function FuseMachineWidgetsHelper.createFrame(name: string, parent: Instance, position: UDim2?, size: UDim2?): Frame
	const Item = Instance.new("Frame")
	Item.Name, Item.Position, Item.Size = name, position or UDim2.new(), size or UDim2.new()
	Item.BackgroundTransparency, Item.BorderSizePixel, Item.ZIndex = 1, 0, NextZIndex(parent)
	Item.Parent = parent
	return Item
end

--[=[
	Creates a styled PetLabelStyle.name TextLabel with UITextSizeConstraint.
]=]
function FuseMachineWidgetsHelper.createText(
	parent: Instance, name: string, value: string, posX: number, posY: number, width: number, height: number, fontSize: number?
): TextLabel
	const Item = Instance.new("TextLabel")
	Item.Name, Item.Position, Item.Size = name, UDim2.fromOffset(posX, posY), UDim2.fromOffset(width, height)
	Item.BackgroundTransparency, Item.BorderSizePixel, Item.ZIndex = 1, 0, NextZIndex(parent)
	Item.Text, Item.TextScaled, Item.TextWrapped = value, true, true
	Item.Parent = parent
	PetLabelStyle.name(Item)

	const Limit = Instance.new("UITextSizeConstraint")
	Limit.MaxTextSize, Limit.Parent = fontSize or 24, Item
	return Item
end

--[=[
	Creates a Fit-scaled ImageLabel at offset coordinates.
]=]
function FuseMachineWidgetsHelper.createImage(
	parent: Instance, name: string, asset: string, posX: number, posY: number, width: number, height: number
): ImageLabel
	const Item = Instance.new("ImageLabel")
	Item.Name, Item.Position, Item.Size = name, UDim2.fromOffset(posX, posY), UDim2.fromOffset(width, height)
	Item.BackgroundTransparency, Item.BorderSizePixel, Item.ZIndex = 1, 0, NextZIndex(parent)
	Item.Image, Item.ScaleType, Item.Parent = asset, Enum.ScaleType.Fit, parent
	return Item
end

--[=[
	Applies opaque fill, 12px UICorner, and 2px ink border UIStroke to a GuiObject.
]=]
function FuseMachineWidgetsHelper.applyRounded(item: GuiObject, color: Color3)
	item.BackgroundTransparency, item.BackgroundColor3 = 0, color

	const Corner = Instance.new("UICorner")
	Corner.CornerRadius, Corner.Parent = UDim.new(0, 12), item

	const Stroke = Instance.new("UIStroke")
	Stroke.Color, Stroke.Thickness, Stroke.ApplyStrokeMode = INK_COLOR, 2, Enum.ApplyStrokeMode.Border
	Stroke.Parent = item
end

--[=[
	Adds an inset InnerHighlight rim Frame inside a card or button GuiObject.
]=]
function FuseMachineWidgetsHelper.applyInset(item: GuiObject)
	const Rim = FuseMachineWidgetsHelper.createFrame("InnerHighlight", item, UDim2.fromOffset(4, 4), UDim2.new(1, -8, 1, -8))
	const Corner = Instance.new("UICorner")
	Corner.CornerRadius, Corner.Parent = UDim.new(0, 8), Rim

	const Stroke = Instance.new("UIStroke")
	Stroke.Color, Stroke.Thickness, Stroke.Transparency = Color3.fromRGB(255, 246, 205), 1, 0.4
	Stroke.Parent = Rim
end

--[=[
	Updates active/selectable state, gradient, and bevel colors on an ActionButton.
]=]
function FuseMachineWidgetsHelper.setActionState(item: ActionButton, enabled: boolean)
	item.Active, item.Selectable = enabled, enabled
	const Gradient = item:FindFirstChildOfClass("UIGradient")
	if Gradient then
		Gradient.Color = if enabled then ENABLED_ACTION_GRADIENT else DISABLED_ACTION_GRADIENT
	end
	item.Bevel.BackgroundColor3 = if enabled then Color3.fromRGB(164, 104, 43) else Color3.fromRGB(113, 106, 89)
end

--[=[
	Creates a gold beveled ActionButton at offset bounds.
]=]
function FuseMachineWidgetsHelper.createAction(
	parent: GuiObject, name: string, value: string, posX: number, posY: number, width: number, height: number
): ActionButton
	const Item = Instance.new("TextButton")
	Item.Name, Item.Text, Item.AutoButtonColor = name, "", false
	Item.AnchorPoint = Vector2.new(0.5, 0.5)
	Item.Position, Item.Size = UDim2.fromOffset(posX + width / 2, posY + height / 2), UDim2.fromOffset(width, height)
	FuseMachineWidgetsHelper.applyRounded(Item, Color3.new(1, 1, 1))
	Item.ZIndex, Item.Parent = parent.ZIndex + 1, parent

	const Gradient = Instance.new("UIGradient")
	Gradient.Rotation, Gradient.Parent = 90, Item

	const Bevel = FuseMachineWidgetsHelper.createFrame("Bevel", Item, UDim2.new(0, 6, 1, -6), UDim2.new(1, -12, 0, 3))
	Bevel.BackgroundTransparency = 0
	FuseMachineWidgetsHelper.applyInset(Item)

	const Label = FuseMachineWidgetsHelper.createText(Item, "Label", value, 10, 3, width - 20, height - 9, 28)
	Label.ZIndex = Item.ZIndex + 3

	const StyledButton = Item :: ActionButton
	FuseMachineWidgetsHelper.setActionState(StyledButton, true)
	return StyledButton
end

--[=[
	Formats a PetInventory record's display title including non-Ordinary mutation prefix.
]=]
function FuseMachineWidgetsHelper.formatPetTitle(record: Instance): string
	const RawPetName = record:GetAttribute("PetName")
	const BaseName = EggPetPools.displayName(if type(RawPetName) == "string" then RawPetName else "")
	const RawMutation = record:GetAttribute("Mutation")
	const Mutation = if type(RawMutation) == "string" and RawMutation ~= "" then RawMutation else "Ordinary"
	return if Mutation == "Ordinary" then BaseName else Mutation .. " " .. BaseName
end

--[=[
	Constructs the entire FuseMachineGui hierarchy via FuseMachineWindowHelper.
]=]
function FuseMachineWidgetsHelper.buildFuseWindowUi(playerGui: PlayerGui, cleanup: any): FuseWindowUi
	return FuseMachineWindowHelper.buildWindow(playerGui, cleanup, FuseMachineWidgetsHelper)
end

return FuseMachineWidgetsHelper
