--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder

-- Libraries --
const SystemsConfigs = require(Shared:WaitForChild("SystemsConfigs"))

-- Configs --
export type Offer = typeof(SystemsConfigs.Monetization.offers[1])

export type OfferRow = {
	offer: Offer,
	pair: Frame,
	gift: TextButton,
	buy: TextButton,
	buyText: TextLabel,
	robux: ImageLabel,
	price: number,
	giftPrice: number,
	caption: TextLabel?,
	card: Frame?,
}

export type OfferGroup = {
	holder: Frame,
	kind: string,
	cards: { Frame },
}

const SHOP_ART = table.freeze({
	hero = "rbxassetid://97946170819643",
	window = "rbxassetid://119710005140115",
	row = "rbxassetid://108596072521620",
	rays = "rbxassetid://91185788044962",
	divineRays = "rbxassetid://104238080317780",
	gift = "rbxassetid://127909614615669",
	robux = "rbxassetid://92356168362849",
})

-- Tables --
const RobuxShopWidgetsHelper = {
	SHOP_ART = SHOP_ART,
}

-- Functions --

-- ============================================================================
-- 1. PRIMITIVE SHOP CONTROLS & STYLING
-- ============================================================================

--[=[
	Creates a styled FredokaOne TextLabel inside parent with optional max text size constraint.
	@param parent Owning GuiObject.
	@param value Initial text string.
	@param position UDim2 position.
	@param size UDim2 size.
	@param maxSize Optional maximum font pixel size (defaults to 28).
	@return Created TextLabel.
]=]
function RobuxShopWidgetsHelper.createLabel(
	parent: GuiObject,
	value: string,
	position: UDim2,
	size: UDim2,
	maxSize: number?
): TextLabel
	const Item = Instance.new("TextLabel")
	Item.BackgroundTransparency, Item.Text = 1, value
	Item.Position, Item.Size = position, size
	Item.Font, Item.TextScaled, Item.TextWrapped = Enum.Font.FredokaOne, true, true
	Item.TextColor3, Item.TextStrokeColor3, Item.TextStrokeTransparency =
		Color3.new(1, 1, 1), Color3.fromRGB(35, 24, 18), 0
	Item.ZIndex, Item.Parent = parent.ZIndex + 2, parent

	const Constraint = Instance.new("UITextSizeConstraint")
	Constraint.MaxTextSize, Constraint.Parent = maxSize or 28, Item

	if parent:FindFirstAncestor("BannerList") then
		Item.TextStrokeTransparency = 1
		const Outline = Instance.new("UIStroke")
		Outline.Name, Outline.Color, Outline.Thickness, Outline.Parent =
			"TextOutline", Item.TextStrokeColor3, 2, Item
	end
	return Item
end

--[=[
	Applies rounded corners, dark border stroke, and diagonal gradient to a GuiObject.
	@param item Target GuiObject.
	@param first Gradient start Color3.
	@param second Gradient end Color3.
]=]
function RobuxShopWidgetsHelper.decorateFrame(item: GuiObject, first: Color3, second: Color3)
	item.BackgroundColor3, item.BorderSizePixel = Color3.new(1, 1, 1), 0
	const Corner = Instance.new("UICorner")
	Corner.CornerRadius, Corner.Parent = UDim.new(0, 6), item
	const Stroke = Instance.new("UIStroke")
	Stroke.Color, Stroke.Thickness, Stroke.ApplyStrokeMode, Stroke.Parent =
		Color3.fromRGB(39, 28, 23), 2, Enum.ApplyStrokeMode.Border, item
	const Gradient = Instance.new("UIGradient")
	Gradient.Color, Gradient.Rotation, Gradient.Parent = ColorSequence.new(first, second), 35, item
end

--[=[
	Adds subtle top highlight and bottom shadow bevel strips to a card Frame.
	@param item Target GuiObject.
]=]
function RobuxShopWidgetsHelper.addDepth(item: GuiObject)
	const Shadow = Instance.new("Frame")
	Shadow.Name, Shadow.BorderSizePixel, Shadow.BackgroundColor3 = "BottomShadow", 0, Color3.fromRGB(94, 62, 40)
	Shadow.BackgroundTransparency = 0.45
	Shadow.Position, Shadow.Size = UDim2.new(0, 6, 1, -4), UDim2.new(1, -12, 0, 2)
	Shadow.ZIndex, Shadow.Parent = item.ZIndex + 1, item

	const Highlight = Shadow:Clone()
	Highlight.Name, Highlight.BackgroundColor3, Highlight.BackgroundTransparency =
		"TopHighlight", Color3.fromRGB(255, 245, 202), 0.4
	Highlight.Position, Highlight.Size, Highlight.Parent = UDim2.fromOffset(6, 3), UDim2.new(1, -12, 0, 1), item
end

--[=[
	Updates gradient, bevel, and rim highlight colors for a shop TextButton's active/disabled state.
	@param item Shop TextButton created by createButton.
	@param active True when enabled/purchasable.
	@param first Optional active start Color3.
	@param second Optional active end Color3.
]=]
function RobuxShopWidgetsHelper.setButtonState(item: TextButton, active: boolean, first: Color3?, second: Color3?)
	const StartColor = if active then (first or Color3.fromRGB(161, 255, 88)) else Color3.fromRGB(207, 211, 207)
	const EndColor = if active then (second or Color3.fromRGB(83, 211, 24)) else Color3.fromRGB(130, 141, 137)

	const Gradient = item:FindFirstChildOfClass("UIGradient")
	if Gradient then
		Gradient.Color = ColorSequence.new(StartColor, EndColor)
	end
	const Bevel = item:FindFirstChild("Bevel")
	if Bevel and Bevel:IsA("Frame") then
		Bevel.BackgroundColor3 = EndColor:Lerp(Color3.fromRGB(39, 28, 23), 0.45)
	end
	const InnerHighlight = item:FindFirstChild("InnerHighlight")
	const RimStroke = if InnerHighlight then InnerHighlight:FindFirstChildOfClass("UIStroke") else nil
	if RimStroke then
		RimStroke.Color = if active then Color3.fromRGB(255, 249, 208) else Color3.fromRGB(235, 239, 235)
	end
end

--[=[
	Formats a monetization Offer's human-readable title string.
	@param offer Offer entry from SystemsConfigs.Monetization.
	@return Formatted offer title.
]=]
function RobuxShopWidgetsHelper.formatOfferName(offer: Offer): string
	if offer.kind == "Coins" then
		const ReversedDigits = string.reverse(tostring(offer.amount)):gsub("(%d%d%d)", "%1,")
		const Formatted = string.reverse(ReversedDigits):gsub("^,", "")
		return "$" .. Formatted
	elseif offer.kind == "Eggs" then
		return `{offer.amount} Rainbow {if offer.amount == 1 then "Egg" else "Eggs"}`
	end
	return offer.name
end

--[=[
	Creates a beveled shop TextButton and its inner Label TextLabel.
	@param parent Owning GuiObject.
	@param name Button instance name.
	@param value Initial caption text.
	@param first Optional gradient start Color3.
	@param second Optional gradient end Color3.
	@return Tuple of (TextButton, TextLabel).
]=]
function RobuxShopWidgetsHelper.createButton(
	parent: GuiObject,
	name: string,
	value: string,
	first: Color3?,
	second: Color3?
): (TextButton, TextLabel)
	const Item = Instance.new("TextButton")
	Item.BackgroundColor3 = Color3.new(1, 1, 1)
	Item.Name, Item.Text, Item.ZIndex, Item.Parent = name, "", parent.ZIndex + 3, parent
	Item.AnchorPoint, Item.AutoButtonColor = Vector2.new(0.5, 0.5), false
	RobuxShopWidgetsHelper.decorateFrame(
		Item,
		first or Color3.fromRGB(161, 255, 88),
		second or Color3.fromRGB(83, 211, 24)
	)

	const Bevel = Instance.new("Frame")
	Bevel.Name, Bevel.BorderSizePixel = "Bevel", 0
	Bevel.Position, Bevel.Size = UDim2.new(0, 6, 1, -5), UDim2.new(1, -12, 0, 3)
	Bevel.ZIndex, Bevel.Parent = Item.ZIndex + 1, Item

	const Rim = Instance.new("Frame")
	Rim.Name, Rim.BackgroundTransparency, Rim.BorderSizePixel = "InnerHighlight", 1, 0
	Rim.AnchorPoint, Rim.Position, Rim.Size = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5), UDim2.new(1, -6, 1, -6)
	Rim.ZIndex, Rim.Parent = Item.ZIndex + 1, Item

	const Corner = Instance.new("UICorner")
	Corner.CornerRadius, Corner.Parent = UDim.new(0, 4), Rim
	const Stroke = Instance.new("UIStroke")
	Stroke.Thickness, Stroke.Transparency, Stroke.ApplyStrokeMode, Stroke.Parent =
		1, 0.4, Enum.ApplyStrokeMode.Border, Rim

	RobuxShopWidgetsHelper.setButtonState(Item, true, first, second)
	const Label = RobuxShopWidgetsHelper.createLabel(
		Item,
		value,
		UDim2.fromScale(0.03, 0.08),
		UDim2.fromScale(0.94, 0.84),
		25
	)
	Label.Name, Label.ZIndex = "Label", Item.ZIndex + 3
	return Item, Label
end

--[=[
	Creates a transparent Fit-scaled ImageLabel child inside parent.
	@param parent Owning GuiObject.
	@param name ImageLabel name.
	@param asset Image rbxassetid string.
	@param position UDim2 position.
	@param size UDim2 size.
	@return Created ImageLabel.
]=]
function RobuxShopWidgetsHelper.createImage(
	parent: GuiObject,
	name: string,
	asset: string,
	position: UDim2,
	size: UDim2
): ImageLabel
	const Item = Instance.new("ImageLabel")
	Item.Name, Item.BackgroundTransparency, Item.Image, Item.ScaleType = name, 1, asset, Enum.ScaleType.Fit
	Item.Position, Item.Size, Item.ZIndex, Item.Parent = position, size, parent.ZIndex + 1, parent
	return Item
end

--[=[
	Attaches the GiftArt icon inside a gift TextButton.
	@param parent Gift TextButton.
	@return Created ImageLabel.
]=]
function RobuxShopWidgetsHelper.attachGiftIcon(parent: GuiObject): ImageLabel
	const Icon = RobuxShopWidgetsHelper.createImage(
		parent,
		"GiftArt",
		SHOP_ART.gift,
		UDim2.fromScale(0.12, 0.1),
		UDim2.fromScale(0.76, 0.8)
	)
	Icon.ZIndex = parent.ZIndex + 2
	return Icon
end

-- ============================================================================
-- 2. RESPONSIVE SHOP FRAME FITTING
-- ============================================================================

--[=[
	Binds compact-screen full-bleed fitting and restoration on ShopGui.
	@param screen ShopGui ScreenGui.
	@param frame ShopFrame container.
	@param list BannerList ScrollingFrame.
	@param close CloseButton GuiObject.
	@param scope Owning Janitor.
]=]
function RobuxShopWidgetsHelper.bindShopWindowLayout(
	screen: ScreenGui,
	frame: GuiObject,
	list: GuiObject,
	close: GuiObject,
	scope: any
)
	const OriginalLayoutFitted = screen:GetAttribute("LayoutFitted")
	const OriginalMenuScale = screen:GetAttribute("MenuScale")
	const DesktopSaved = {} :: { [Instance]: { [string]: any } }

	const function FitItem(Item: Instance, Properties: { [string]: any })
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

	const function FitShop()
		const Available = screen.AbsoluteSize
		if Available.X <= 0 or Available.Y <= 0 then
			return
		end
		if math.min(Available.X, Available.Y) >= 650 then
			RestoreLayout()
			screen:SetAttribute("LayoutFitted", OriginalLayoutFitted)
			screen:SetAttribute("MenuScale", OriginalMenuScale)
			return
		end
		const Width, Height = math.floor(math.min(960, Available.X - 16)), math.floor(Available.Y - 8)
		screen:SetAttribute("LayoutFitted", true)
		screen:SetAttribute("MenuScale", 1)
		FitItem(frame, { Size = UDim2.fromOffset(Width, Height) })
		FitItem(list, { Position = UDim2.fromOffset(28, 62), Size = UDim2.fromOffset(Width - 60, Height - 110) })

		const Artwork = frame:FindFirstChild("Artwork")
		if Artwork and Artwork:IsA("ImageLabel") then
			FitItem(Artwork, {
				Size = UDim2.fromScale(1, 1),
				ScaleType = Enum.ScaleType.Slice,
				SliceCenter = Rect.new(360, 110, 960, 745),
				SliceScale = 0.5,
			})
		end
		if close.Parent then
			FitItem(close.Parent, {
				AnchorPoint = Vector2.new(1, 0),
				Position = UDim2.new(1, -8, 0, 4),
				Size = UDim2.fromOffset(49, 49),
			})
		end
		FitItem(close, { Size = UDim2.fromScale(1, 1) })
	end

	scope:Add(screen:GetPropertyChangedSignal("AbsoluteSize"):Connect(FitShop))
	scope:Add(function()
		RestoreLayout()
		screen:SetAttribute("LayoutFitted", OriginalLayoutFitted)
		screen:SetAttribute("MenuScale", OriginalMenuScale)
	end, true)
	FitShop()
end

return RobuxShopWidgetsHelper
