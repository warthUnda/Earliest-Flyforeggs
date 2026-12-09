--!strict
--!native
--!optimize 2

-- Services --
const MarketplaceService = game:GetService("MarketplaceService") :: MarketplaceService
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const UiCore = Shared:WaitForChild("Utilities"):WaitForChild("UI"):WaitForChild("Core") :: Folder

-- Libraries --
const RusticAssets = require(UiCore:WaitForChild("RusticAssets"))

-- Configs --
export type Category = "Gliders" | "Sleds" | "Boosters"

export type Equipment = {
	id: string,
	name: string,
	image: string,
	lockedImage: string?,
	rarity: string?,
	category: Category,
	priceText: string,
	owned: boolean,
	equipped: boolean,
}

export type Product = {
	id: number,
	name: string,
	image: string,
	priceText: string,
	category: Category?,
}

export type Boost = {
	id: string,
	slot: "Xp" | "Gem" | "Skip",
	name: string,
	productId: number?,
	image: string?,
}

export type Config = {
	equipment: { Equipment },
	products: { Product },
	boosts: { Boost },
	requestPurchase: ((string) -> ())?,
	requestEquip: ((string) -> ())?,
}

export type ActionButton = ImageButton & {
	Caption: TextLabel,
}

export type StatRowUi = {
	frame: Frame,
	label: TextLabel,
	empty: ImageLabel,
	clip: Frame,
	fill: ImageLabel,
	fraction: number,
}

export type CardRecord = {
	card: Instance,
	owned: any,
	item: Equipment,
	highlight: Frame,
	status: TextLabel,
}

-- Tables --
const GameUiWidgetsHelper = {}

-- Functions --

-- ============================================================================
-- 1. SHARED TREE & CONTROL BUILDERS
-- ============================================================================

--[=[
	Traverses a dot-delimited child path starting at root.
	@param root Starting Instance.
	@param path Dot-delimited descendant path.
	@return Resolved Instance or nil.
]=]
function GameUiWidgetsHelper.findAt(root: Instance, path: string): Instance?
	local Current: Instance? = root
	for Segment in string.gmatch(path, "[^.]+") do
		Current = if Current then Current:FindFirstChild(Segment) else nil
	end
	return Current
end

--[=[
	Creates a full-scale GothamBold white TextLabel inside parent.
	@param parent Optional parent Instance.
	@param name Label name.
	@param value Initial text string.
	@return Created TextLabel.
]=]
function GameUiWidgetsHelper.createText(parent: Instance?, name: string, value: string): TextLabel
	const Label = Instance.new("TextLabel")
	Label.Name, Label.Text = name, value
	Label.Size = UDim2.fromScale(1, 1)
	Label.BackgroundTransparency = 1
	Label.TextColor3 = Color3.new(1, 1, 1)
	Label.TextScaled = true
	Label.Font = Enum.Font.GothamBold
	Label.ZIndex = 10
	Label.Parent = parent
	return Label
end

--[=[
	Creates a Rustic action ImageButton with a FredokaOne Caption child.
	@param parent Destination parent Instance.
	@param name Button name.
	@param value Initial caption text.
	@param deferParent When true, leaves Parent nil so caller can finish styling first.
	@return Created ActionButton.
]=]
function GameUiWidgetsHelper.createButton(
	parent: Instance,
	name: string,
	value: string,
	deferParent: boolean?
): ActionButton
	const Control = Instance.new("ImageButton")
	Control.Name = name
	Control.Image, Control.HoverImage, Control.PressedImage =
		RusticAssets.Action, RusticAssets.ActionHover, RusticAssets.ActionPressed
	Control.BackgroundTransparency = 1
	Control.AutoButtonColor = false
	Control.ZIndex = 9

	const Caption = GameUiWidgetsHelper.createText(Control, "Caption", value)
	Caption.TextColor3 = Color3.fromRGB(62, 39, 26)
	Caption.Font = Enum.Font.FredokaOne
	Caption.AnchorPoint = Vector2.new(0.5, 0.5)
	Caption.Position, Caption.Size = UDim2.fromScale(0.5, 0.43), UDim2.fromScale(0.8, 0.55)

	const SizeConstraint = Instance.new("UITextSizeConstraint")
	SizeConstraint.MaxTextSize = 28
	SizeConstraint.Parent = Caption

	if not deferParent then
		Control.Parent = parent
	end
	return Control :: ActionButton
end

--[=[
	Prompts a developer product purchase safely when productId is a positive integer.
	@param productId Developer product ID.
]=]
function GameUiWidgetsHelper.promptProduct(productId: number?)
	if type(productId) ~= "number" or productId <= 0 or productId % 1 ~= 0 or productId == math.huge then
		return
	end
	const Ok, Problem = pcall(MarketplaceService.PromptProductPurchase, MarketplaceService, Players.LocalPlayer, productId)
	if not Ok then
		warn("Product prompt failed", Problem)
	end
end

--[=[
	Creates a sidebar navigation ActionButton with optional left icon and stroked white caption.
	@param parent Sidebar container Frame.
	@param name Button name.
	@param title Display caption text.
	@param icon Optional rbxassetid icon string.
	@return Created ActionButton.
]=]
function GameUiWidgetsHelper.createNavigationButton(
	parent: Instance,
	name: string,
	title: string,
	icon: string?
): ActionButton
	const Control = GameUiWidgetsHelper.createButton(parent, name, title, false)
	Control.Image, Control.HoverImage, Control.PressedImage =
		RusticAssets.SidebarButton, RusticAssets.SidebarButtonHover, RusticAssets.SidebarButtonPressed
	Control.Size = UDim2.fromOffset(200, 78)
	Control.LayoutOrder = #parent:GetChildren()

	Control.Caption.TextScaled, Control.Caption.TextSize = false, 40
	const ExistingConstraint = Control.Caption:FindFirstChildOfClass("UITextSizeConstraint")
	if ExistingConstraint then
		ExistingConstraint.MaxTextSize = 40
	end
	Control.Caption.AnchorPoint = Vector2.zero
	Control.Caption.Position = UDim2.fromOffset(if icon then 96 else 12, 0)
	Control.Caption.Size = UDim2.new(1, if icon then -110 else -24, 1, 0)
	Control.Caption.TextColor3, Control.Caption.TextStrokeTransparency = Color3.new(1, 1, 1), 1

	const Outline = Instance.new("UIStroke")
	Outline.Name = "TextOutline"
	Outline.Color, Outline.Thickness = Color3.new(0, 0, 0), 2
	Outline.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	Outline.Parent = Control.Caption

	if icon then
		Control.Caption.TextXAlignment = Enum.TextXAlignment.Left
		const Image = Instance.new("ImageLabel")
		Image.Name, Image.Image = "Icon", icon
		Image.Position, Image.Size = UDim2.fromOffset(20, 9), UDim2.fromOffset(60, 60)
		Image.BackgroundTransparency = 1
		Image.ScaleType = Enum.ScaleType.Fit
		Image.ZIndex = 10
		Image.Parent = Control
	end

	return Control
end

return GameUiWidgetsHelper
