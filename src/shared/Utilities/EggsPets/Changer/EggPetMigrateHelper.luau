--!strict
--!native
--!optimize 2

-- Static References --
const InfoFolder = script.Parent.Parent:WaitForChild("info") :: Folder

-- Libraries --
const EggPetCatalog = require(InfoFolder:WaitForChild("EggPetCatalog"))
const EggPetPools = require(InfoFolder:WaitForChild("EggPetPools"))
const EggPetIncomeHelper = require(script.Parent.Parent:WaitForChild("Rewards"):WaitForChild("EggPetIncomeHelper"))
const EggPetRollHelper = require(script.Parent.Parent:WaitForChild("Rewards"):WaitForChild("EggPetRollHelper"))
const EggPetTraitValidator = require(script.Parent.Parent:WaitForChild("InputEntry"):WaitForChild("EggPetTraitValidator"))
const EggPetValidationHelper = require(script.Parent.Parent:WaitForChild("InputEntry"):WaitForChild("EggPetValidationHelper"))

-- Configs --
type WeightTier = EggPetCatalog.WeightTier
type Placement = EggPetCatalog.Placement
type Egg = EggPetCatalog.Egg
type Pet = EggPetCatalog.Pet
type Data = EggPetCatalog.Data

const RENAMED_SPECIES = table.freeze({
	MountainDuckling = "Wasp",
	EmperorOwl = "MoonOwl",
})
const COLLECTION_KEYS = table.freeze({ "eggs", "pets" })
const PENDING_KEYS = table.freeze({ "pendingFusion", "pendingApex" })

-- Tables --
const EggPetMigrateHelper = {}

-- Local Functions --
const function ConvertLegacyRecord(Record: any, SpeciesFieldKey: string): any
	if type(Record) ~= "table" then
		return Record
	end
	const Copy = table.clone(Record) :: { [string]: any }
	const OldSpecies = Copy[SpeciesFieldKey]
	if OldSpecies == "MountainDuckling" or (SpeciesFieldKey == "pet" and OldSpecies == "UglyDuckling" and Copy.zone == 3) then
		Copy[SpeciesFieldKey] = "Wasp"
		const OldWeight = Copy.weightKg
		if EggPetTraitValidator.finite(OldWeight) then
			Copy.weightKg = (OldWeight :: number) * (EggPetCatalog.baseWeights.Wasp / 10)
		end
	elseif OldSpecies == "EmperorOwl" then
		Copy[SpeciesFieldKey] = "MoonOwl"
	end

	if SpeciesFieldKey == "pet" and Copy.pet == "Wasp" then
		if Copy.rarity == "Epic" then
			Copy.rarity = "Rare"
		end
		if Copy.fusionRarity == "Epic" then
			Copy.fusionRarity = "Rare"
		end
	end
	return Copy
end

const function BackfillRecordTraits(Record: { [string]: any })
	if EggPetTraitValidator.traitState(Record) == 0 then
		const SpeciesName = (Record.pet or Record.name) :: string
		const Tier = EggPetTraitValidator.legacyTier(Record.sizeMultiplier) :: WeightTier
		const MigratedTraits = EggPetRollHelper.traits(SpeciesName, Tier, 0, "Ordinary")
		for Key: string, Value: any in pairs(MigratedTraits :: { [string]: any }) do
			Record[Key] = Value
		end
		if Record.pet then
			Record.sizeVariant = MigratedTraits.weightTier
		end
	elseif not EggPetTraitValidator.validTraits(Record) then
		Record.weightKg *= 5
	end
end

const function StoreHatchedPet(DataRecord: Data, Id: string, SourceEgg: Egg, HatchedAt: number): Pet
	const HatchedPet: Pet = {
		name = SourceEgg.pet,
		rewardOrigin = SourceEgg.rewardOrigin,
		sizeMultiplier = SourceEgg.sizeMultiplier,
		mutation = SourceEgg.mutation,
		weightTier = SourceEgg.weightTier,
		weightKg = SourceEgg.weightKg,
		scaleMultiplier = SourceEgg.scaleMultiplier,
		incomeFactor = SourceEgg.incomeFactor,
		active = false,
		origin = table.clone(SourceEgg.placement),
		hatchedAt = HatchedAt,
		hatchOneIn = EggPetRollHelper.baseHatchOneIn(SourceEgg.pet),
	}
	DataRecord.eggs[Id] = nil
	DataRecord.pets[Id] = HatchedPet

	if not DataRecord.discovered[HatchedPet.name] then
		DataRecord.discovered[HatchedPet.name] = true
		const ZoneIndex = EggPetPools.petZones[HatchedPet.name]
		const FoundCount: number, TotalCount: number = EggPetIncomeHelper.zoneProgress(DataRecord.discovered, ZoneIndex)
		if FoundCount == TotalCount then
			DataRecord.unreadTrails = bit32.bor(DataRecord.unreadTrails, bit32.lshift(1, ZoneIndex - 1))
		end
	end
	return HatchedPet
end

-- Functions --

-- ============================================================================
-- 1. ATOMIC LEGACY MIGRATION, APEX PLACEMENT & HATCHING
-- ============================================================================

--[=[
	Atomically migrates legacy species names, weight scales, missing trait records, and index-trail flags in-place.
	@param data any -- Candidate persisted EggPets data table.
	@return boolean -- True if migration succeeded and passed validation; false without mutating `data` if invalid.
]=]
function EggPetMigrateHelper.migrate(data: any): boolean
	if type(data) ~= "table" or type(data.eggs) ~= "table" or type(data.pets) ~= "table" then
		return false
	end

	const Original = data :: { [string]: any }
	const Working = table.clone(Original)
	const PreviouslyEquipped = EggPetTraitValidator.integer(Working.equippedTrail, 1, 4)

	for _, CollectionName: string in ipairs(COLLECTION_KEYS) do
		const ClonedMap = table.clone(Working[CollectionName])
		const FieldKey = if CollectionName == "eggs" then "pet" else "name"
		for IdKey: any, Record: any in pairs(ClonedMap) do
			ClonedMap[IdKey] = ConvertLegacyRecord(Record, FieldKey)
		end
		Working[CollectionName] = ClonedMap
	end

	for _, PendingKey: string in ipairs(PENDING_KEYS) do
		if type(Working[PendingKey]) == "table" then
			const ClonedPending = table.clone(Working[PendingKey])
			ClonedPending.egg = ConvertLegacyRecord(ClonedPending.egg, "pet")
			Working[PendingKey] = ClonedPending
		end
	end

	if type(Working.discovered) == "table" then
		const RosterChanged = Working.discovered.MountainDuckling == true or Working.discovered.EmperorOwl == true
		const ClonedDiscovered = table.clone(Working.discovered)
		for OldName: string, ReplacementName: string in pairs(RENAMED_SPECIES) do
			if ClonedDiscovered[OldName] == true then
				ClonedDiscovered[ReplacementName] = true
				ClonedDiscovered[OldName] = nil
			end
		end
		Working.discovered = ClonedDiscovered
		if RosterChanged and EggPetTraitValidator.integer(Working.equippedTrail, 1, 4) then
			const FoundCount: number, TotalCount: number = EggPetIncomeHelper.zoneProgress(ClonedDiscovered, Working.equippedTrail)
			if FoundCount ~= TotalCount then
				Working.equippedTrail = 0
			end
		end
	end

	if not EggPetValidationHelper.validateData(Working, true) then
		return false
	end

	const Collections = { Working.eggs, Working.pets }
	for _, PendingKey: string in ipairs(PENDING_KEYS) do
		if Working[PendingKey] then
			table.insert(Collections, { Working[PendingKey].egg })
		end
	end
	for _, TargetCollection: { [any]: any } in ipairs(Collections) do
		for _, Record: any in pairs(TargetCollection) do
			BackfillRecordTraits(Record)
		end
	end

	Working.discovered = Working.discovered or {}
	Working.equippedTrail = Working.equippedTrail or 0
	Working.unreadTrails = Working.unreadTrails or 0
	for _, PetRecord: any in pairs(Working.pets) do
		Working.discovered[PetRecord.name] = true
	end

	if Working.trailGuideCompleted == nil then
		Working.trailGuideCompleted = PreviouslyEquipped
		for ZoneIndex = 1, 4 do
			const FoundCount: number, TotalCount: number = EggPetIncomeHelper.zoneProgress(Working.discovered, ZoneIndex)
			if TotalCount > 0 and FoundCount == TotalCount then
				Working.trailGuideCompleted = true
				break
			end
		end
	end

	for Key: string, Value: any in pairs(Working) do
		Original[Key] = Value
	end
	return true
end

--[=[
	Commits a carried `pendingApex` reward egg onto a validated lot placement and starts incubation.
	@param data Data -- Mutable player EggPets data.
	@param id string -- Pending apex egg ID.
	@param placement Placement -- Lot placement pose.
	@param now number -- Current timestamp.
	@param growthRate number -- Active growth rate multiplier.
	@return boolean -- True if placed and validated.
]=]
function EggPetMigrateHelper.placeApex(
	data: Data,
	id: string,
	placement: Placement,
	now: number,
	growthRate: number
): boolean
	const Pending = data.pendingApex
	if not Pending or Pending.id ~= id then
		return false
	end

	const PlacedEgg = table.clone(Pending.egg)
	PlacedEgg.placement = placement
	PlacedEgg.placedAt = now
	PlacedEgg.growthRate = growthRate
	PlacedEgg.readyAt = now + EggPetIncomeHelper.duration(PlacedEgg.zone, PlacedEgg.rarity) / growthRate

	const Candidate = table.clone(data)
	Candidate.pendingApex = nil
	Candidate.eggs = table.clone(data.eggs)
	Candidate.eggs[id] = PlacedEgg
	if not EggPetValidationHelper.validate(Candidate) then
		return false
	end

	data.pendingApex = nil
	data.eggs = Candidate.eggs
	return true
end

--[=[
	Completes hatching of a single ready egg after `hatchSeconds` have elapsed since `hatchStartedAt`.
	@param data Data -- Mutable player EggPets data.
	@param id string -- Placed egg ID.
	@param now number -- Current timestamp.
	@return Pet? -- Newly stored pet record, or nil if not ready.
]=]
function EggPetMigrateHelper.hatch(data: Data, id: string, now: number): Pet?
	const TargetEgg = data.eggs[id]
	if
		not TargetEgg
		or now < TargetEgg.readyAt
		or data.pets[id]
		or not TargetEgg.hatchStartedAt
		or now < TargetEgg.hatchStartedAt + EggPetPools.hatchSeconds
	then
		return nil
	end
	return StoreHatchedPet(data, id, TargetEgg, TargetEgg.hatchStartedAt + EggPetPools.hatchSeconds)
end

--[=[
	Instantly hatches all placed eggs not currently mid-hatch animation (used by Grow All credits).
	@param data Data -- Mutable player EggPets data.
	@param now number -- Current timestamp.
	@return number -- Count of eggs hatched.
]=]
function EggPetMigrateHelper.hatchAll(data: Data, now: number): number
	local HatchedCount = 0
	for IdKey: string, TargetEgg: Egg in pairs(data.eggs) do
		if TargetEgg.hatchStartedAt then
			continue
		end
		StoreHatchedPet(data, IdKey, TargetEgg, now)
		HatchedCount += 1
	end
	return HatchedCount
end

return table.freeze(EggPetMigrateHelper)
