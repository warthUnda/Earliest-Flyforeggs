--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const PlayerScripts = Players.LocalPlayer:WaitForChild("PlayerScripts") :: PlayerScripts
const ClientEggsPetsController = PlayerScripts:WaitForChild("Client"):WaitForChild("Objects"):WaitForChild("EggsPets"):WaitForChild("Controller") :: Folder
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const Utilities = Shared:WaitForChild("Utilities") :: Folder
const UiCore = Utilities:WaitForChild("UI"):WaitForChild("Core") :: Folder

-- Libraries --
const NumberFormat = require(Utilities:WaitForChild("Economy"):WaitForChild("Core"):WaitForChild("NumberFormat"))
const PetTraitVisuals = require(ClientEggsPetsController:WaitForChild("PetTraitVisuals"))
const EggPetPools = require(Utilities:WaitForChild("EggsPets"):WaitForChild("info"):WaitForChild("EggPetPools"))
const PetLabelStyle = require(UiCore:WaitForChild("PetLabelStyle"))
const RusticAssets = require(UiCore:WaitForChild("RusticAssets"))
const FuseMachineWidgetsHelper = require(script.Parent:WaitForChild("FuseMachineWidgetsHelper"))

-- Configs --
type FuseWindowUi = FuseMachineWidgetsHelper.FuseWindowUi

const PAPER_COLOR = FuseMachineWidgetsHelper.PAPER_COLOR
const TEAL_COLOR = FuseMachineWidgetsHelper.TEAL_COLOR
const CARD_GRADIENT = ColorSequence.new(Color3.fromRGB(248, 230, 184), PAPER_COLOR)

-- Tables --
const FuseMachinePickerHelper = {}

-- Local Functions --
const function ReadNumberAttr(Target: Instance, Name: string): number
	const Value = Target:GetAttribute(Name)
	return if type(Value) == "number" then Value else 0
end

const function ReadStringAttr(Target: Instance, Name: string): string
	const Value = Target:GetAttribute(Name)
	return if type(Value) == "string" then Value else ""
end

-- Functions --

-- ============================================================================
-- 1. STORED PET PICKER & SELL CATALOG RENDERING
-- ============================================================================

--[=[
	Rebuilds the stored-pet grid inside Picker for either fusion slot selection or pet selling.
	@param ui FuseWindowUi references.
	@param cardsCleanup Sub-Janitor owning dynamically created picker cells.
	@param inventory PetInventory container Instance.
	@param selected Map of 1..3 fusion/sell slot pet IDs.
	@param isSelling True when browsing inactive pets to sell.
	@param requiredSpecies Matching species filter for fusion (or nil).
	@param clearPickerLayout Callback clearing cached child UDim2 layouts before rebuild.
	@param onResize Callback applying responsive cell sizing after rebuild.
	@param onActivateCard Callback invoked with (record, petId) when a pet card is clicked.
]=]
function FuseMachinePickerHelper.populatePicker(
	ui: FuseWindowUi,
	cardsCleanup: any,
	inventory: Instance,
	selected: { [number]: string? },
	isSelling: boolean,
	requiredSpecies: string?,
	clearPickerLayout: () -> (),
	onResize: () -> (),
	onActivateCard: (record: Instance, petId: string) -> ()
)
	cardsCleanup:Cleanup()
	clearPickerLayout()

	const TargetSpecies = if isSelling then nil else requiredSpecies
	const ChosenSet = {} :: { [string]: boolean }
	if not isSelling then
		for SlotIdx = 1, 3 do
			const ChosenId = selected[SlotIdx]
			if ChosenId then
				ChosenSet[ChosenId] = true
			end
		end
	end

	const EligibleIds = {} :: { string }
	const ServerNow = Workspace:GetServerTimeNow()
	for _, Record: Instance in ipairs(inventory:GetChildren()) do
		const Species = ReadStringAttr(Record, "PetName")
		if
			EggPetPools.pets[Species] ~= nil
			and Record:GetAttribute("Active") ~= true
			and not ChosenSet[Record.Name]
			and (not TargetSpecies or Species == TargetSpecies)
			and ServerNow >= ReadNumberAttr(Record, "HatchReadyAt")
		then
			table.insert(EligibleIds, Record.Name)
		end
	end

	table.sort(EligibleIds, function(FirstId: string, SecondId: string): boolean
		const FirstRecord = inventory:FindFirstChild(FirstId)
		const SecondRecord = inventory:FindFirstChild(SecondId)
		if not FirstRecord or not SecondRecord then
			return FirstId < SecondId
		end
		if not isSelling then
			const FirstSpecies = ReadStringAttr(FirstRecord, "PetName")
			const SecondSpecies = ReadStringAttr(SecondRecord, "PetName")
			if FirstSpecies ~= SecondSpecies then
				return FirstSpecies < SecondSpecies
			end
		end
		const FirstIncome = ReadNumberAttr(FirstRecord, "IncomePerSecond")
		const SecondIncome = ReadNumberAttr(SecondRecord, "IncomePerSecond")
		return if FirstIncome == SecondIncome
			then (tonumber(FirstId) or 0) < (tonumber(SecondId) or 0)
			else FirstIncome > SecondIncome
	end)

	ui.Empty.Visible = #EligibleIds == 0
	ui.Empty.Text = if isSelling
		then "No inactive pets to sell. Unequip a pet first."
		else "No stored matching pets available."

	const PetsArtMap = RusticAssets.Pets :: { [string]: { preview: string } }

	for OrderIndex, PetId: string in ipairs(EligibleIds) do
		const Record = inventory:FindFirstChild(PetId)
		if not Record then
			continue
		end
		const Species = ReadStringAttr(Record, "PetName")
		const PetDef = EggPetPools.pets[Species]
		if not PetDef then
			continue
		end

		const Cell = cardsCleanup:Add(
			FuseMachineWidgetsHelper.createFrame(
				"Cell_" .. PetId,
				ui.List,
				nil,
				UDim2.fromOffset(160, if isSelling then 220 else 196)
			)
		) :: Frame
		Cell.LayoutOrder = OrderIndex

		const Card = Instance.new("TextButton")
		Card.Name = PetId
		Card.Text = ""
		Card.AutoButtonColor = false
		Card.AnchorPoint = Vector2.new(0.5, 0.5)
		Card.Position = UDim2.fromScale(0.5, 0.5)
		Card.Size = UDim2.fromScale(1, 1)
		FuseMachineWidgetsHelper.applyRounded(Card, Color3.new(1, 1, 1))
		Card.ZIndex = Cell.ZIndex + 1
		Card.Parent = Cell

		const Gradient = Instance.new("UIGradient")
		Gradient.Color = CARD_GRADIENT
		Gradient.Rotation = 90
		Gradient.Parent = Card
		FuseMachineWidgetsHelper.applyInset(Card)

		if isSelling and selected[1] == PetId then
			const CardStroke = Card:FindFirstChildOfClass("UIStroke")
			if CardStroke then
				CardStroke.Color = TEAL_COLOR
				CardStroke.Thickness = 4
			end
		end

		const Art = FuseMachineWidgetsHelper.createImage(
			Card,
			"PetImage",
			PetsArtMap[Species].preview,
			11,
			8,
			138,
			114
		)
		const RawMutation = Record:GetAttribute("Mutation")
		const Mutation = if type(RawMutation) == "string" and RawMutation ~= "" then RawMutation else "Ordinary"
		PetTraitVisuals.applyImage(Art, Mutation)

		FuseMachineWidgetsHelper.createText(
			Card,
			"PetName",
			FuseMachineWidgetsHelper.formatPetTitle(Record),
			7,
			126,
			146,
			23,
			19
		)
		const TierLabel = FuseMachineWidgetsHelper.createText(Card, "Rarity", PetDef.rarity, 7, 154, 146, 17, 16)
		PetLabelStyle.rarity(TierLabel, PetDef.rarity)

		const WeightKg = ReadNumberAttr(Record, "WeightKg")
		const FormattedWeight = if WeightKg > 0 and WeightKg < 0.1
			then string.format("%.3g", WeightKg)
			else string.format("%.1f", WeightKg):gsub("%.0$", "")
		const SellPrice = math.round(ReadNumberAttr(Record, "IncomePerSecond") * 50)

		const DetailLabel = FuseMachineWidgetsHelper.createText(
			Card,
			"Weight",
			if isSelling then "$" .. NumberFormat(SellPrice, 0, 0) else FormattedWeight .. " kg",
			6,
			175,
			148,
			if isSelling then 40 else 16,
			if isSelling then 36 else 14
		)
		if isSelling then
			PetLabelStyle.money(DetailLabel)
		end

		cardsCleanup:Add(Card.Activated:Connect(function()
			onActivateCard(Record, PetId)
		end))
	end

	onResize()
end

return FuseMachinePickerHelper
