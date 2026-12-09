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
const EggsPetsUtilities = Utilities:WaitForChild("EggsPets") :: Folder
const UiCore = Utilities:WaitForChild("UI"):WaitForChild("Core") :: Folder

-- Libraries --
const PetTraitVisuals = require(ClientEggsPetsController:WaitForChild("PetTraitVisuals"))
const EggPetPools = require(EggsPetsUtilities:WaitForChild("info"):WaitForChild("EggPetPools"))
const EggPetIncomeHelper = require(EggsPetsUtilities:WaitForChild("Rewards"):WaitForChild("EggPetIncomeHelper"))
const PetLabelStyle = require(UiCore:WaitForChild("PetLabelStyle"))
const RusticAssets = require(UiCore:WaitForChild("RusticAssets"))
const StationOverviewWidgetsHelper = require(script.Parent:WaitForChild("StationOverviewWidgetsHelper"))
const StationOverviewRowBuildHelper = require(script.Parent:WaitForChild("StationOverviewRowBuildHelper"))

-- Configs --
type OverviewUi = StationOverviewWidgetsHelper.OverviewUi
type OverviewRow = StationOverviewWidgetsHelper.OverviewRow

const WOOD_COLOR = StationOverviewWidgetsHelper.WOOD_COLOR
const ZONE_NAMES = StationOverviewWidgetsHelper.ZONE_NAMES
const RARITY_COLORS = StationOverviewWidgetsHelper.RARITY_COLORS

-- Tables --
const StationOverviewRowsHelper = {
	resizeRow = StationOverviewRowBuildHelper.resizeRow,
	getOrCreateRow = StationOverviewRowBuildHelper.getOrCreateRow,
}

-- Functions --
-- ============================================================================
-- 1. ROW RECONCILIATION
-- ============================================================================

--[=[
	Reconciles all active Pet and placed Egg rows, updates countdowns/previews/sorting, and returns latest overview counts.
	@return Tuple of (eggCount, petCount, capacity, isReady).
]=]
function StationOverviewRowsHelper.reconcileRows(
	ui: OverviewUi,
	cleanup: any,
	rows: { [Instance]: OverviewRow },
	inventory: Instance?,
	player: Player,
	onEggChanged: () -> ()
): (number, number, number?, boolean)
	const Wanted = {} :: { [Instance]: string }
	local PetCount, EggCount = 0, 0
	local PetOrderChanged = false

	if inventory then
		for _, Record: Instance in ipairs(inventory:GetChildren()) do
			if Record:GetAttribute("Active") == true and Record:GetAttribute("OwnerUserId") == player.UserId then
				Wanted[Record] = "Pets"
				PetCount += 1
			end
		end
	end

	for PlateIdx = 1, 6 do
		const Station = Workspace:FindFirstChild("PlayerPlate" .. PlateIdx)
		const PlacedFolder = if Station then Station:FindFirstChild("PlacedEggs") else nil
		if PlacedFolder and PlacedFolder:GetAttribute("OwnerUserId") == player.UserId then
			for _, Record: Instance in ipairs(PlacedFolder:GetChildren()) do
				if Record:IsA("Model") and Record:GetAttribute("OwnerUserId") == player.UserId then
					Wanted[Record] = "Eggs"
					EggCount += 1
				end
			end
		end
	end

	const StaleRecords = {} :: { Instance }
	for Record, ExistingRow: OverviewRow in pairs(rows) do
		if not Wanted[Record] then
			PetOrderChanged = PetOrderChanged or ExistingRow.kind == "Pets"
			table.insert(StaleRecords, Record)
		end
	end
	for _, Stale: Instance in ipairs(StaleRecords) do
		cleanup:Remove(Stale)
		rows[Stale] = nil
	end

	const PetsArtMap = RusticAssets.Pets :: { [string]: { preview: string } }

	for Record, Kind: string in pairs(Wanted) do
		const Row = StationOverviewRowBuildHelper.getOrCreateRow(ui, cleanup, rows, Record, Kind, player, onEggChanged)
		const Rarity = Record:GetAttribute(if Kind == "Pets" then "PetRarity" else "EggRarity")

		if Kind == "Pets" then
			if Row.rarity ~= Rarity then
				PetLabelStyle.rarity(Row.detail, if type(Rarity) == "string" then Rarity else nil)
				Row.rarity = Rarity
			end
			const PetName = Record:GetAttribute("PetName")
			Row.title.Text = if type(PetName) == "string" then EggPetPools.displayName(PetName) else "Loading pet..."

			const Income = Record:GetAttribute("IncomePerSecond")
			const SortIncome = if type(Income) == "number" then Income else 0
			if Row.income ~= SortIncome then
				Row.income = SortIncome
				PetOrderChanged = true
			end
			Row.detail.Text = tostring(Rarity or "...")
			Row.status.Text = if type(Income) == "number" then EggPetIncomeHelper.incomeText(Income) else "..."

			if not Row.preview and type(PetName) == "string" and PetsArtMap[PetName] then
				const PreviewImg = Instance.new("ImageLabel")
				PreviewImg.Name, PreviewImg.Image, PreviewImg.BackgroundTransparency = "Preview", PetsArtMap[PetName].preview, 1
				PreviewImg.Position, PreviewImg.Size = UDim2.new(1, -112, 0, 8), UDim2.fromOffset(100, 108)
				PreviewImg.ScaleType, PreviewImg.Parent = Enum.ScaleType.Fit, Row.frame

				PetTraitVisuals.applyImage(PreviewImg, tostring(Record:GetAttribute("Mutation") or "Ordinary"))
				Row.preview = true
				StationOverviewRowBuildHelper.resizeRow(ui, Row)
			end
		else
			const RarityKey = if type(Rarity) == "string" then Rarity else ""
			Row.detail.TextColor3 = RARITY_COLORS[RarityKey] or WOOD_COLOR
			Row.title.Text = if Record:GetAttribute("Premium") == true then "Rainbow Egg" else `{Rarity or "..."} Egg`

			const ZoneIndex = Record:GetAttribute("EggNumber")
			const ZoneLabel = if type(ZoneIndex) == "number" then (ZONE_NAMES[ZoneIndex] or "...") else "..."
			Row.detail.Text = `{Record:GetAttribute("EggSizeVariant") or "..."} · {ZoneLabel}`

			const PlacedAt, ReadyAt = Record:GetAttribute("PlacedAt"), Record:GetAttribute("ReadyAt")
			if type(PlacedAt) == "number" and type(ReadyAt) == "number" and ReadyAt > PlacedAt then
				const Now = Workspace:GetServerTimeNow()
				const Remaining = math.max(0, math.ceil(ReadyAt - Now))
				Row.status.Text = if Record:GetAttribute("HatchStartedAt") ~= nil
					then "Hatching..."
					elseif Remaining == 0 then "Ready to hatch!"
					else `{math.floor(Remaining / 60)}m {Remaining % 60}s remaining`
				if Row.fill then
					Row.fill.Size = UDim2.fromScale(EggPetIncomeHelper.progress(PlacedAt, ReadyAt, Now), 1)
				end
			end

			if not Row.preview and Record:IsA("Model") then
				Row.preview = StationOverviewRowBuildHelper.attachEggPreview(Row.frame, Record)
				StationOverviewRowBuildHelper.resizeRow(ui, Row)
			end
		end
	end

	if PetOrderChanged then
		const OrderedPetRows = {} :: { OverviewRow }
		for _, Row: OverviewRow in pairs(rows) do
			if Row.kind == "Pets" then
				table.insert(OrderedPetRows, Row)
			end
		end
		table.sort(OrderedPetRows, function(First: OverviewRow, Second: OverviewRow): boolean
			const FirstIncome, SecondIncome = First.income or 0, Second.income or 0
			return if FirstIncome == SecondIncome then First.frame.Name < Second.frame.Name else FirstIncome > SecondIncome
		end)
		for Index, Row: OverviewRow in ipairs(OrderedPetRows) do
			Row.frame.LayoutOrder = Index
		end
	end

	const RawCapacity = if inventory then inventory:GetAttribute("ActiveCapacity") else nil
	const Capacity: number? = if type(RawCapacity) == "number" then RawCapacity else nil
	return EggCount, PetCount, Capacity, player:GetAttribute("PlayerDataReady") == true
end

return StationOverviewRowsHelper
