--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const TextService = game:GetService("TextService") :: TextService

-- Libraries --
const EggPetPools = require(ReplicatedStorage.Shared.Utilities.EggsPets.info.EggPetPools)
const EggPetIncomeHelper = require(ReplicatedStorage.Shared.Utilities.EggsPets.Rewards.EggPetIncomeHelper)
const NumberFormat = require(ReplicatedStorage.Shared.Utilities.Economy.Core.NumberFormat)
const PetLabelStyle = require(ReplicatedStorage.Shared.Utilities.UI.Core.PetLabelStyle)
const EggPetsStateHelper = require(script.Parent.EggPetsStateHelper)

-- Configs --
const BASE_WIDTH = 288
const ODDS_HEIGHT = 80
const INCOME_HEIGHT = 110
const MIN_TEXT_SIZE = 13

type RowSpec = {
	Name: string,
	Text: string,
	Color: Color3,
}

-- Tables --
const EggPetsNameplateHelper = {}

-- Local Functions --
const function AttachMutationNameLine(RowLabel: TextLabel, DisplayName: string, MutationName: string)
	RowLabel.Text = MutationName .. " " .. DisplayName
	RowLabel.TextTransparency = 1
	const OuterStroke = RowLabel:FindFirstChildWhichIsA("UIStroke") :: UIStroke
	OuterStroke.Enabled = false

	const LineFrame = Instance.new("Frame")
	LineFrame.Name = "NameLine"
	LineFrame.BackgroundTransparency = 1
	LineFrame.Size = UDim2.fromScale(1, 1)
	LineFrame.Parent = RowLabel

	const ListLayout = Instance.new("UIListLayout")
	ListLayout.FillDirection = Enum.FillDirection.Horizontal
	ListLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	ListLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	ListLayout.SortOrder = Enum.SortOrder.LayoutOrder
	ListLayout.Padding = UDim.new(0, 5)
	ListLayout.Parent = LineFrame

	const PartLabels = {} :: { TextLabel }
	const Segments = { MutationName, DisplayName }
	for OrderIndex, SegmentText: string in ipairs(Segments) do
		const PartLabel = Instance.new("TextLabel")
		PartLabel.Name = if OrderIndex == 1 then "Mutation" else "PetName"
		PartLabel.Text = SegmentText
		PartLabel.TextSize = MIN_TEXT_SIZE
		PartLabel.BackgroundTransparency = 1
		PartLabel.Size = UDim2.fromScale(0, 1)
		PartLabel.AutomaticSize = Enum.AutomaticSize.X
		PartLabel.LayoutOrder = OrderIndex
		if OrderIndex == 1 then
			PetLabelStyle.mutation(PartLabel, MutationName)
		else
			PetLabelStyle.name(PartLabel)
		end
		PartLabel.Parent = LineFrame
		table.insert(PartLabels, PartLabel)
	end

	task.spawn(function()
		const BoundsParams = Instance.new("GetTextBoundsParams")
		BoundsParams.Font = PetLabelStyle.Font
		BoundsParams.Size = 29
		BoundsParams.Text = RowLabel.Text
		const Succeeded, MeasuredBounds = pcall(function()
			return TextService:GetTextBoundsAsync(BoundsParams)
		end)
		BoundsParams:Destroy()
		if EggPetsStateHelper.Stopped or not Succeeded or not RowLabel.Parent then
			return
		end
		const BaseTextSize = math.clamp(math.floor(29 * 268 / math.max(MeasuredBounds.X, 1)), MIN_TEXT_SIZE, 29)
		const ScaledSize = math.max(MIN_TEXT_SIZE, BaseTextSize * EggPetsStateHelper.PetLabelScale)
		for _, PartLabel: TextLabel in ipairs(PartLabels) do
			PartLabel:SetAttribute("NameTextSize", BaseTextSize)
			PartLabel.TextSize = ScaledSize
		end
	end)
end

-- Functions --
-- ============================================================================
-- 1. PET BILLBOARD NAMEPLATE CONSTRUCTION & SCALING
-- ============================================================================

--[=[
	Rescales a pet `BillboardGui` and its descendant text constraints to the current viewport `PetLabelScale`.

	@param Billboard The `PetIncome` or `HatchOdds` `BillboardGui`.
]=]
function EggPetsNameplateHelper.FitPetNameplate(Billboard: BillboardGui)
	const Scale = EggPetsStateHelper.PetLabelScale
	const IsOdds = Billboard.Name == "HatchOdds"
	const BaseHeight = if IsOdds then ODDS_HEIGHT else INCOME_HEIGHT
	const TargetSize = UDim2.fromOffset(BASE_WIDTH * Scale, BaseHeight * Scale)
	if Billboard.Size == TargetSize then
		return
	end

	Billboard.Size = TargetSize
	const MaxSize = (if IsOdds then 34 else 29) * Scale
	for _, Descendant: Instance in ipairs(Billboard:GetDescendants()) do
		if Descendant:IsA("UITextSizeConstraint") then
			Descendant.MaxTextSize = MaxSize
		elseif Descendant:IsA("TextLabel") then
			const BaseTextSize = Descendant:GetAttribute("NameTextSize")
			if type(BaseTextSize) == "number" then
				Descendant.TextSize = math.max(MIN_TEXT_SIZE, BaseTextSize * Scale)
			end
		end
	end
end

--[=[
	Constructs and parents a `PetIncome` or `HatchOdds` `BillboardGui` onto a pet visual model.

	@param TargetModel The pet `Model`.
	@param PetName Canonical pet catalog identifier.
	@param MutationName Pet mutation tier name.
	@param IncomeAmount Pet coins-per-second value.
	@param TopY Model local-space top bound Y coordinate.
	@param OneInOdds Optional hatch odds denominator for reveal mode.
	@return Mounted `BillboardGui`.
]=]
function EggPetsNameplateHelper.BuildPetNameplate(
	TargetModel: Model,
	PetName: string,
	MutationName: string,
	IncomeAmount: number,
	TopY: number,
	OneInOdds: number?
): BillboardGui
	const AdorneePart = assert(TargetModel:FindFirstChildWhichIsA("BasePart", true))
	const IsOdds = OneInOdds ~= nil
	const BaseHeight = if IsOdds then ODDS_HEIGHT else INCOME_HEIGHT
	const MaxRowTextSize = if IsOdds then 34 else 29

	const Billboard = Instance.new("BillboardGui")
	Billboard.Name = if IsOdds then "HatchOdds" else "PetIncome"
	Billboard.Adornee = AdorneePart
	Billboard.Size = UDim2.fromOffset(BASE_WIDTH, BaseHeight)
	Billboard.StudsOffsetWorldSpace = Vector3.new(0, TopY - AdorneePart.Position.Y + 2, 0)
	Billboard.SizeOffset = Vector2.new(0, 0.5)
	Billboard.MaxDistance = 90
	Billboard.LightInfluence = 0
	Billboard.Enabled = false

	const RarityName = EggPetPools.pets[PetName].rarity
	const DisplayName = EggPetPools.displayName(PetName)
	const Rows: { RowSpec } = if OneInOdds
		then {
			{ Name = "PetName", Text = DisplayName, Color = Color3.new(1, 1, 1) },
			{
				Name = "HatchOdds",
				Text = if OneInOdds == 1 and RarityName == "Divine"
					then "Guaranteed"
					else `1 in {NumberFormat(math.max(2, OneInOdds))}`,
				Color = Color3.new(1, 1, 1),
			},
		}
		else {
			{ Name = "Rarity", Text = RarityName, Color = Color3.new(1, 1, 1) },
			{ Name = "PetName", Text = DisplayName, Color = Color3.new(1, 1, 1) },
			{ Name = "CashFlow", Text = EggPetIncomeHelper.incomeText(IncomeAmount), Color = PetLabelStyle.Money },
		}

	for RowIndex, Row in ipairs(Rows) do
		const RowLabel = Instance.new("TextLabel")
		RowLabel.Name = Row.Name
		RowLabel.Text = Row.Text
		RowLabel.TextColor3 = Row.Color
		RowLabel.Position = UDim2.fromScale(5 / BASE_WIDTH, (RowIndex - 1) * 35 / BaseHeight)
		RowLabel.Size = UDim2.fromScale(278 / BASE_WIDTH, 35 / BaseHeight)
		RowLabel.BackgroundTransparency = 1
		RowLabel.TextSize = MaxRowTextSize
		RowLabel.TextScaled = true

		const SizeConstraint = Instance.new("UITextSizeConstraint")
		SizeConstraint.MinTextSize = MIN_TEXT_SIZE
		SizeConstraint.MaxTextSize = MaxRowTextSize
		SizeConstraint.Parent = RowLabel

		if Row.Name == "Rarity" or Row.Name == "HatchOdds" then
			PetLabelStyle.rarity(RowLabel, RarityName)
		elseif Row.Name == "CashFlow" then
			PetLabelStyle.money(RowLabel)
		else
			PetLabelStyle.name(RowLabel)
		end
		RowLabel.Parent = Billboard

		if Row.Name == "PetName" and MutationName ~= "Ordinary" then
			AttachMutationNameLine(RowLabel, DisplayName, MutationName)
		end
	end

	EggPetsNameplateHelper.FitPetNameplate(Billboard)
	Billboard.Parent = TargetModel
	return Billboard
end

return EggPetsNameplateHelper
