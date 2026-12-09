--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Libraries --
const PetLabelStyle = require(ReplicatedStorage.Shared.Utilities.UI.Core.PetLabelStyle)
const FlightCompanion = require(script.Parent.Parent.Parent.Flight.Controller.FlightCompanion)
const EggPetsStateHelper = require(script.Parent.EggPetsStateHelper)
const EggPetsGreetingHelper = require(script.Parent.EggPetsGreetingHelper)
const EggPetsBindingHelper = require(script.Parent.EggPetsBindingHelper)

-- Tables --
const EggPetsDiscoveryHelper = {}

-- Local Functions --
const function DiscoverStations()
	for Plate, Connection in EggPetsStateHelper.PenConnections do
		if not Plate:IsDescendantOf(Workspace) then
			Connection:Disconnect()
			EggPetsStateHelper.PenConnections[Plate] = nil
		end
	end

	for _, ChildInstance: Instance in ipairs(Workspace:GetChildren()) do
		if not ChildInstance:IsA("BasePart") or not string.match(ChildInstance.Name, "^PlayerPlate[1-6]$") then
			continue
		end
		const Patch = ChildInstance:FindFirstChild("GrowPatch")
		if not Patch or not Patch:IsA("BasePart") then
			continue
		end

		if not EggPetsStateHelper.PenConnections[ChildInstance] then
			EggPetsStateHelper.PenConnections[ChildInstance] = ChildInstance:GetAttributeChangedSignal("PetsPenned")
				:Connect(function()
					const IsPenned = ChildInstance:GetAttribute("PetsPenned") == true
					for _, Pet in EggPetsStateHelper.Pets do
						if Pet.plate == ChildInstance then
							EggPetsGreetingHelper.SetPenMode(Pet, IsPenned)
						end
					end
				end)
		end

		const PlacedFolder = ChildInstance:FindFirstChild("PlacedEggs")
		if PlacedFolder then
			for _, EggCandidate: Instance in ipairs(PlacedFolder:GetChildren()) do
				if EggCandidate:IsA("Model") then
					EggPetsBindingHelper.BindEgg(EggCandidate, Patch)
				end
			end
		end
	end
end

const function EnsureCarriedEggLabel(OwnerPlayer: Player)
	const Character = OwnerPlayer.Character
	const CarriedModel = Character and Character:FindFirstChild("CarriedEgg")
	if
		not CarriedModel
		or not CarriedModel:IsA("Model")
		or not CarriedModel.PrimaryPart
		or CarriedModel:FindFirstChild("EggRarityLabel")
	then
		return
	end

	const BoundsFrame, BoundsSize = CarriedModel:GetBoundingBox()
	const RarityAttr = CarriedModel:GetAttribute("EggRarity")
	const RarityText = if type(RarityAttr) == "string" then RarityAttr else "Common"
	const WorldOffset = Vector3.new(
		0,
		BoundsFrame.Position.Y + BoundsSize.Y * 0.5 - CarriedModel.PrimaryPart.Position.Y + 2,
		0
	)
	PetLabelStyle.eggLabel(CarriedModel, CarriedModel.PrimaryPart, RarityText, WorldOffset)
end

const function SelectHighestIncomeFlyingRecord(Records: { Instance }, ServerNow: number): Instance?
	local BestRecord: Instance? = nil
	local BestIncome = -math.huge
	for _, Record: Instance in ipairs(Records) do
		const Income = Record:GetAttribute("IncomePerSecond")
		const ReadyAt = Record:GetAttribute("HatchReadyAt")
		if
			Record:GetAttribute("Active") == true
			and type(ReadyAt) == "number"
			and ServerNow >= ReadyAt
			and type(Income) == "number"
		then
			if not BestRecord or Income > BestIncome or (Income == BestIncome and Record.Name < BestRecord.Name) then
				BestRecord = Record
				BestIncome = Income
			end
		end
	end
	return BestRecord
end

-- Functions --
-- ============================================================================
-- 1. WORLD EGG, PET INVENTORY, AND COMPANION DISCOVERY
-- ============================================================================

--[=[
	Scans active station plates and player `PetInventory` folders to bind, update, or retire egg and pet visuals.
]=]
function EggPetsDiscoveryHelper.DiscoverWorldState()
	DiscoverStations()

	const DesiredKeys = {} :: { [string]: boolean }
	table.clear(EggPetsStateHelper.Companions)
	const ServerNow = Workspace:GetServerTimeNow()

	for _, OwnerPlayer: Player in ipairs(Players:GetPlayers()) do
		EnsureCarriedEggLabel(OwnerPlayer)
		const InventoryFolder = OwnerPlayer:FindFirstChild("PetInventory")
		if not InventoryFolder then
			continue
		end

		const Records = InventoryFolder:GetChildren()
		const IsOwnerFlying = FlightCompanion.active(OwnerPlayer)
		const RootCandidate = OwnerPlayer.Character and OwnerPlayer.Character:FindFirstChild("HumanoidRootPart")
		const RiderRoot = if RootCandidate and RootCandidate:IsA("BasePart") and RootCandidate:IsDescendantOf(Workspace)
			then RootCandidate
			else nil
		const BestFlyingRecord = if IsOwnerFlying then SelectHighestIncomeFlyingRecord(Records, ServerNow) else nil
		const SelectedPetId = InventoryFolder:GetAttribute("SelectedPetId")

		for _, Record: Instance in ipairs(Records) do
			const Key = EggPetsStateHelper.PetKey(Record)
			const StationName = Record:GetAttribute("StationName")
			const PlateCandidate = if type(StationName) == "string" then Workspace:FindFirstChild(StationName) else nil
			const PatchCandidate = PlateCandidate and PlateCandidate:FindFirstChild("GrowPatch")
			const IsHomeReady = PatchCandidate ~= nil and PatchCandidate:IsA("BasePart")

			if not IsHomeReady and RiderRoot and (SelectedPetId == Record.Name or Record == BestFlyingRecord) then
				const ReadyAt = Record:GetAttribute("HatchReadyAt")
				if type(ReadyAt) == "number" and ServerNow >= ReadyAt then
					EggPetsStateHelper.CompletedHatches[Key] = true
				end
			end

			const ResolvedMode: EggPetsStateHelper.PetMode? = if EggPetsStateHelper.IsReturningToInventory(Record)
				then "Returning"
				elseif not EggPetsStateHelper.IsInventoryReady(Record) then "Hatching"
				elseif SelectedPetId == Record.Name then "Held"
				elseif Record:GetAttribute("Active") == true then "Roaming"
				else nil

			if PatchCandidate and PatchCandidate:IsA("BasePart") and ResolvedMode then
				EggPetsBindingHelper.BindPet(Record, PatchCandidate, ResolvedMode)
			elseif RiderRoot and (ResolvedMode == "Held" or (ResolvedMode == "Roaming" and Record == BestFlyingRecord)) then
				EggPetsBindingHelper.BindPet(Record, nil, ResolvedMode, RiderRoot)
			else
				continue
			end

			if ResolvedMode then
				DesiredKeys[Key] = true
				const BoundPet = EggPetsStateHelper.Pets[Key]
				const CurrentCompanion = EggPetsStateHelper.Companions[OwnerPlayer.UserId]
				if
					BoundPet
					and ResolvedMode == "Roaming"
					and (
						not CurrentCompanion
						or BoundPet.income > CurrentCompanion.income
						or (BoundPet.income == CurrentCompanion.income and Record.Name < CurrentCompanion.record.Name)
					)
				then
					EggPetsStateHelper.Companions[OwnerPlayer.UserId] = BoundPet
				end
			end
		end
	end

	for Key, Pet in EggPetsStateHelper.Pets do
		if not DesiredKeys[Key] then
			EggPetsGreetingHelper.ClearHeldPose(Pet)
			FlightCompanion.forget(Pet.model)
			Pet.model:Destroy()
			EggPetsStateHelper.Pets[Key] = nil
		end
	end
end

return EggPetsDiscoveryHelper
