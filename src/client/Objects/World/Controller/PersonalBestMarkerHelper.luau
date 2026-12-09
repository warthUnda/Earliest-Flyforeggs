--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const TweenService = game:GetService("TweenService") :: TweenService

-- Libraries --
const NumberFormat = require(ReplicatedStorage.Shared.Utilities.Economy.Core.NumberFormat)
const PetLabelStyle = require(ReplicatedStorage.Shared.Utilities.UI.Core.PetLabelStyle)

-- Configs --
const GOLD = Color3.fromRGB(255, 203, 65)
const CYAN = Color3.fromRGB(85, 225, 255)
const INK = Color3.fromRGB(26, 39, 54)
const VISIBILITY_RANGE = 5000
const BEACON_SIDES = { -1, 1 }

export type MarkerVisual = {
	model: Model,
	anchor: Part,
	gui: BillboardGui,
	panel: Frame,
	heading: TextLabel,
	distanceLabel: TextLabel,
	parts: { BasePart },
	baseTransparency: { number },
	strokes: { UIStroke },
}

-- Tables --
const PersonalBestMarkerHelper = {
	GOLD = GOLD,
	CYAN = CYAN,
	INK = INK,
	RANGE = VISIBILITY_RANGE,
}

-- Functions --
-- ============================================================================
-- 1. PERSONAL BEST GATE GEOMETRY & CELEBRATION TOAST
-- ============================================================================

--[=[
	Creates the styled PERSONAL BEST badge card with title and distance labels.
	@param Parent Instance -- Parent GUI container.
	@return Frame -- Outer badge panel.
	@return TextLabel -- Title label.
	@return TextLabel -- Distance value label.
]=]
function PersonalBestMarkerHelper.CreateBadge(Parent: Instance): (Frame, TextLabel, TextLabel)
	const BadgeFrame = Instance.new("Frame")
	BadgeFrame.Name = "RecordBadge"
	BadgeFrame.Size = UDim2.fromScale(1, 1)
	BadgeFrame.BackgroundColor3 = INK

	const Corner = Instance.new("UICorner")
	Corner.CornerRadius = UDim.new(0, 16)
	Corner.Parent = BadgeFrame

	const Stroke = Instance.new("UIStroke")
	Stroke.Color = GOLD
	Stroke.Thickness = 3
	Stroke.Parent = BadgeFrame

	const Gradient = Instance.new("UIGradient")
	Gradient.Color = ColorSequence.new(Color3.fromRGB(65, 84, 103), INK)
	Gradient.Rotation = 90
	Gradient.Parent = BadgeFrame

	const Title = Instance.new("TextLabel")
	Title.Name = "Title"
	Title.Text = "PERSONAL BEST"
	Title.Position = UDim2.fromScale(0.04, 0.08)
	Title.Size = UDim2.fromScale(0.92, 0.34)
	Title.BackgroundTransparency = 1
	Title.TextScaled = true
	PetLabelStyle.name(Title)
	Title.TextColor3 = GOLD
	Title.Parent = BadgeFrame

	const Distance = Title:Clone()
	Distance.Name = "Distance"
	Distance.Text = ""
	Distance.Position = UDim2.fromScale(0.04, 0.46)
	Distance.Size = UDim2.fromScale(0.92, 0.43)
	Distance.TextColor3 = Color3.new(1, 1, 1)
	Distance.Parent = BadgeFrame

	BadgeFrame.Parent = Parent
	return BadgeFrame, Title, Distance
end

--[=[
	Constructs the world-space neon beacon gate, checkered ribbon, and overhead BillboardGui for a personal best distance.
	@param RecordDistance number -- Personal best distance in studs.
	@param RecordOrigin Vector3 -- Run launch origin position.
	@return MarkerVisual -- Assembled marker parts and UI handles.
]=]
function PersonalBestMarkerHelper.BuildGate(RecordDistance: number, RecordOrigin: Vector3): MarkerVisual
	const GateModel = Instance.new("Model")
	GateModel.Name = "PersonalBestMarker"
	GateModel:SetAttribute("RecordDistance", RecordDistance)
	GateModel:SetAttribute("RecordOrigin", RecordOrigin)

	const Parts = {} :: { BasePart }
	const BaseTransparency = {} :: { number }

	const function AddPart(
		Name: string,
		Size: Vector3,
		Position: Vector3,
		Color: Color3,
		Transparency: number
	): Part
		const Item = Instance.new("Part")
		Item.Name = Name
		Item.Size = Size
		Item.CFrame = CFrame.new(Position)
		Item.Anchored = true
		Item.CanCollide = false
		Item.CanTouch = false
		Item.CanQuery = false
		Item.CastShadow = false
		Item.Color = Color
		Item.Material = Enum.Material.Neon
		Item.Transparency = Transparency
		Item.Parent = GateModel
		table.insert(Parts, Item)
		table.insert(BaseTransparency, Transparency)
		return Item
	end

	for _, Side: number in BEACON_SIDES do
		AddPart("Beacon", Vector3.new(2, 95, 2), Vector3.new(Side * 180, 15, 0), CYAN, 0.2)
		AddPart("BeaconGlow", Vector3.new(5, 95, 5), Vector3.new(Side * 180, 15, 0), CYAN, 0.86)
		const Cap = AddPart("GoldDiamond", Vector3.new(9, 9, 3), Vector3.new(Side * 180, 65, 0), GOLD, 0)
		Cap.CFrame *= CFrame.Angles(0, 0, math.pi / 4)
	end

	AddPart("RibbonGlow", Vector3.new(360, 12, 0.6), Vector3.new(0, 53, 1), GOLD, 0.8)
	for Row = 0, 1 do
		for Column = 0, 11 do
			const CheckerColor = if (Row + Column) % 2 == 0 then GOLD else INK
			AddPart(
				"Checker",
				Vector3.new(30, 4, 0.4),
				Vector3.new(-165 + Column * 30, 51 + Row * 4, 0),
				CheckerColor,
				0.15
			)
		end
	end

	const Anchor = AddPart("BadgeAnchor", Vector3.one, Vector3.new(0, 80, 0), GOLD, 1)
	const Gui = Instance.new("BillboardGui")
	Gui.Name = "RecordLabel"
	Gui.Adornee = Anchor
	Gui.Size = UDim2.fromOffset(136, 46)
	Gui.AlwaysOnTop = false
	Gui.MaxDistance = VISIBILITY_RANGE + 1000
	Gui.LightInfluence = 0
	Gui.Parent = Anchor

	const Panel, Heading, DistanceLabel = PersonalBestMarkerHelper.CreateBadge(Gui)
	const Corner = Panel:FindFirstChildOfClass("UICorner")
	if Corner then
		Corner.CornerRadius = UDim.new(0, 8)
	end
	const Border = Panel:FindFirstChildOfClass("UIStroke")
	if Border then
		Border.Thickness = 1.5
	end

	const Strokes = {} :: { UIStroke }
	for _, Item: Instance in Panel:GetDescendants() do
		if Item:IsA("UIStroke") then
			if Item.Parent and Item.Parent:IsA("TextLabel") then
				Item.Thickness = 1
			end
			table.insert(Strokes, Item)
		end
	end

	DistanceLabel.Text = NumberFormat(RecordDistance, 0, 1) .. " studs"
	GateModel.WorldPivot = CFrame.identity

	return {
		model = GateModel,
		anchor = Anchor,
		gui = Gui,
		panel = Panel,
		heading = Heading,
		distanceLabel = DistanceLabel,
		parts = Parts,
		baseTransparency = BaseTransparency,
		strokes = Strokes,
	}
end

--[=[
	Spawns and animates the NEW PERSONAL BEST! celebration ScreenGui toast when crossing the marker plane.
	@param TargetPlayer Player -- LocalPlayer owning the run.
	@param RecordDistance number -- Beaten personal best distance in studs.
	@param Scope any -- Ride Janitor managing toast and tween cleanup.
	@return ScreenGui -- Spawned PersonalBestToast ScreenGui.
]=]
function PersonalBestMarkerHelper.SpawnToast(
	TargetPlayer: Player,
	RecordDistance: number,
	Scope: any
): ScreenGui
	const Screen = Instance.new("ScreenGui")
	Screen.Name = "PersonalBestToast"
	Screen.ResetOnSpawn = false
	Screen.DisplayOrder = 45

	const Holder = Instance.new("Frame")
	Holder.AnchorPoint = Vector2.new(0.5, 0)
	Holder.Position = UDim2.fromScale(0.5, 0.15)
	Holder.Size = UDim2.fromOffset(310, 96)
	Holder.BackgroundTransparency = 1
	Holder.Parent = Screen

	const ToastPanel, Title, Value = PersonalBestMarkerHelper.CreateBadge(Holder)
	Title.Text = "NEW PERSONAL BEST!"
	Title.TextColor3 = CYAN
	Value.Text = NumberFormat(RecordDistance, 0, 1) .. " studs beaten!"

	const Scale = Instance.new("UIScale")
	Scale.Scale = 0.7
	Scale.Parent = ToastPanel

	const PopTween = TweenService:Create(
		Scale,
		TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
		{ Scale = 1 }
	)
	Scope:Add(PopTween)
	PopTween:Play()

	Screen.Parent = TargetPlayer:FindFirstChildOfClass("PlayerGui")
	Scope:Add(Screen)
	return Screen
end

return PersonalBestMarkerHelper
