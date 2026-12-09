--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const TweenService = game:GetService("TweenService") :: TweenService
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const PlayerScripts = Players.LocalPlayer:WaitForChild("PlayerScripts") :: PlayerScripts
const ClientEggsPetsController = PlayerScripts:WaitForChild("Client"):WaitForChild("Objects"):WaitForChild("EggsPets"):WaitForChild("Controller") :: Folder
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const Utilities = Shared:WaitForChild("Utilities") :: Folder
const EggsPetsCore = Utilities:WaitForChild("EggsPets") :: Folder
const UiCore = Utilities:WaitForChild("UI"):WaitForChild("Core") :: Folder

-- Libraries --
const NumberFormat = require(Utilities:WaitForChild("Economy"):WaitForChild("Core"):WaitForChild("NumberFormat"))
const PetTraitVisuals = require(ClientEggsPetsController:WaitForChild("PetTraitVisuals"))
const EggPetPools = require(EggsPetsCore.info.EggPetPools)
const FusionRules = require(EggsPetsCore:WaitForChild("Changer"):WaitForChild("FusionRules"))
const PetLabelStyle = require(UiCore:WaitForChild("PetLabelStyle"))
const RusticAssets = require(UiCore:WaitForChild("RusticAssets"))
const FuseMachineWidgetsHelper = require(script.Parent:WaitForChild("FuseMachineWidgetsHelper"))

-- Configs --
type FuseWindowUi = FuseMachineWidgetsHelper.FuseWindowUi

export type StateContext = {
	player: Player,
	ui: FuseWindowUi,
	cleanup: any,
	selectedIds: { [number]: string? },
	activeInventory: Instance,
	isSelling: boolean,
	isBusy: boolean,
	pickerSlot: number?,
	revealedCount: number,
	oddsSpecies: string?,
	oddsDisclosureText: string,
	resize: () -> (),
}

-- Tables --
const FuseMachineStateHelper = {}

-- Functions --
-- ============================================================================
-- 1. SELECTION QUERIES & STATE RECONCILIATION
-- ============================================================================

--[=[
	Returns the first selected pet's species key across slots 1..3.
]=]
function FuseMachineStateHelper.getChosenSpecies(activeInventory: Instance, selectedIds: { [number]: string? }): string?
	for SlotIdx = 1, 3 do
		const ChosenId = selectedIds[SlotIdx]
		const Record = if ChosenId then activeInventory:FindFirstChild(ChosenId) else nil
		const PetName = if Record then Record:GetAttribute("PetName") else nil
		if type(PetName) == "string" and PetName ~= "" then
			return PetName
		end
	end
	return nil
end

--[=[
	Checks whether any selected pet is blocked from fusion by PaidRandomAllowed account policy.
]=]
function FuseMachineStateHelper.isFusionBlocked(player: Player, activeInventory: Instance, selectedIds: { [number]: string? }): boolean
	if player:GetAttribute("PaidRandomAllowed") == true then
		return false
	end
	for SlotIdx = 1, 3 do
		const ChosenId = selectedIds[SlotIdx]
		const Record = if ChosenId then activeInventory:FindFirstChild(ChosenId) else nil
		if Record and Record:GetAttribute("RewardOrigin") ~= "Earned" then
			return true
		end
	end
	return false
end

--[=[
	Reconciles FuseMachineGui slots, sell button, mystery egg cover tween, and odds caption.
	@return Tuple of (revealedCount, oddsSpecies, oddsDisclosureText).
]=]
function FuseMachineStateHelper.refreshState(ctx: StateContext): (number, string?, string)
	const Ui, ActiveInventory, SelectedIds = ctx.ui, ctx.activeInventory, ctx.selectedIds
	if ctx.isSelling then
		const SelectedId = SelectedIds[1]
		local Record = if SelectedId then ActiveInventory:FindFirstChild(SelectedId) else nil
		if Record then
			const ReadyAt = Record:GetAttribute("HatchReadyAt")
			const ReadyTimestamp = if type(ReadyAt) == "number" then ReadyAt else 0
			if Record:GetAttribute("Active") == true or Workspace:GetServerTimeNow() < ReadyTimestamp then
				Record = nil
			end
		end
		if not Record then
			SelectedIds[1] = nil
		end

		const RawIncome = if Record then Record:GetAttribute("IncomePerSecond") else nil
		const SellValue = if type(RawIncome) == "number" then math.round(RawIncome * 50) else 0
		Ui.SellButton.Label.Text = if ctx.isBusy
			then "Selling..."
			elseif Record then "Sell for $" .. NumberFormat(SellValue, 0, 0)
			else "Select a pet"
		FuseMachineWidgetsHelper.setActionState(Ui.SellButton, Record ~= nil and not ctx.isBusy)
		Ui.Hint.Text = "Choose an inactive pet. Selling is permanent."
		Ui.Hint.Visible, Ui.Message.Visible = Ui.Message.Text == "", Ui.Message.Text ~= ""
		return ctx.revealedCount, ctx.oddsSpecies, ctx.oddsDisclosureText
	end

	const PetsArtMap = RusticAssets.Pets :: { [string]: { preview: string } }
	local FilledCount = 0

	for SlotIdx, Slot in ipairs(Ui.Slots) do
		const ChosenId = SelectedIds[SlotIdx]
		local Record = if ChosenId then ActiveInventory:FindFirstChild(ChosenId) else nil
		const RawName = if Record then Record:GetAttribute("PetName") else nil
		local SpeciesName: string? = if type(RawName) == "string" then RawName else nil

		if not SpeciesName or not EggPetPools.pets[SpeciesName] or (Record and Record:GetAttribute("Active") == true) then
			SelectedIds[SlotIdx], Record, SpeciesName = nil, nil, nil
		end
		if SpeciesName then
			FilledCount += 1
		end

		Slot.name.Text = if SpeciesName and Record then FuseMachineWidgetsHelper.formatPetTitle(Record) else "Empty"
		const Artwork = if SpeciesName then PetsArtMap[SpeciesName].preview else RusticAssets.PawIcon
		const RawMutation = if Record then Record:GetAttribute("Mutation") else nil
		const Mutation = if type(RawMutation) == "string" and RawMutation ~= "" then RawMutation else "Ordinary"
		if Slot.art.Image ~= Artwork or Slot.mutation ~= Mutation then
			Slot.art.Image = Artwork
			PetTraitVisuals.applyImage(Slot.art, Mutation)
			Slot.mutation = Mutation
		end

		const Rarity = if SpeciesName then EggPetPools.pets[SpeciesName].rarity else ""
		Slot.rarity.Text = Rarity
		if Slot.rarityTier ~= Rarity then
			PetLabelStyle.rarity(Slot.rarity, if SpeciesName then Rarity else nil)
			Slot.rarityTier = Rarity
		end
		Slot.choose.Visible, Slot.remove.Visible = SpeciesName == nil, SpeciesName ~= nil
	end

	Ui.Gui:SetAttribute("SelectedCount", FilledCount)
	const Blocked = FuseMachineStateHelper.isFusionBlocked(ctx.player, ActiveInventory, SelectedIds)
	const CanFuse = FilledCount == 3 and not ctx.isBusy and not Blocked
	Ui.Output.Active, Ui.Output.Selectable = CanFuse, CanFuse

	local NextRevealed = ctx.revealedCount
	if FilledCount ~= NextRevealed then
		NextRevealed = FilledCount
		const CoverTween = TweenService:Create(
			Ui.Cover,
			TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Size = UDim2.fromScale(1 - FilledCount / 3, 1) }
		)
		ctx.cleanup:Add(CoverTween, "Cancel", "OutputReveal")
		CoverTween:Play()
	end

	Ui.OutputArt.Image = if FilledCount == 3 then RusticAssets.EggIcon else (RusticAssets.FusionMysteryEgg or RusticAssets.EggIcon)
	Ui.OutputLabel.Text = if FilledCount == 3 then "Fusion Egg" else "Mystery egg"
	Ui.FuseButton.Label.Text = if ctx.isBusy
		then "Fusing..."
		elseif Blocked then "Choose earned pets"
		elseif FilledCount == 3 then "Fuse Pets"
		else tostring(3 - FilledCount) .. " Pets Left"
	FuseMachineWidgetsHelper.setActionState(Ui.FuseButton, CanFuse)

	const ActiveSpecies = FuseMachineStateHelper.getChosenSpecies(ActiveInventory, SelectedIds)
	Ui.OddsButton.Visible = ActiveSpecies ~= nil
	local NextOddsSpecies, NextOddsText = ctx.oddsSpecies, ctx.oddsDisclosureText
	if ActiveSpecies ~= NextOddsSpecies then
		NextOddsSpecies, NextOddsText = ActiveSpecies, ""
		if Ui.OddsPanel.Visible then
			Ui.OddsPanel.Visible, Ui.Fusion.Visible, Ui.Heading.Text = false, true, "Fuse Machine"
		end
	end

	if ActiveSpecies then
		const Entries = {} :: { string }
		for _, Entry in ipairs(FusionRules.odds(ActiveSpecies)) do
			table.insert(Entries, Entry.rarity .. " " .. tostring(math.round(Entry.chance * 100)) .. "%")
		end
		Ui.Odds.Text = table.concat(Entries, "  •  ")
		const RarityColors = PetLabelStyle.RarityColors :: { [string]: Color3 }
		Ui.OutputArt.ImageColor3 = if FilledCount == 3 then RarityColors[EggPetPools.pets[ActiveSpecies].rarity] else Color3.new(1, 1, 1)
	else
		Ui.Odds.Text, Ui.OutputArt.ImageColor3 = "Same rarity or better", Color3.new(1, 1, 1)
	end

	if not ctx.pickerSlot then
		Ui.Hint.Text = if Blocked
			then "Paid or unverified pets cannot fuse on this account. Choose earned pets."
			else "Choose 3 stored matching pets. Fusing consumes them."
	end
	Ui.Hint.Visible = not Ui.OddsPanel.Visible and (Blocked or Ui.Message.Text == "")
	Ui.Message.Visible = not Ui.OddsPanel.Visible and not Blocked and Ui.Message.Text ~= ""
	ctx.resize()
	return NextRevealed, NextOddsSpecies, NextOddsText
end

return FuseMachineStateHelper
