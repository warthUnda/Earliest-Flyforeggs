--!strict
--!native
--!optimize 2

-- Static References --
const InfoFolder = script.Parent.Parent:WaitForChild("info") :: Folder

-- Libraries --
const EggPetCatalog = require(InfoFolder:WaitForChild("EggPetCatalog"))
const EggPetPools = require(InfoFolder:WaitForChild("EggPetPools"))
const EggPetIncomeHelper = require(script.Parent.Parent:WaitForChild("Rewards"):WaitForChild("EggPetIncomeHelper"))
const EggPetTraitValidator = require(script.Parent:WaitForChild("EggPetTraitValidator"))

-- Configs --
type Data = EggPetCatalog.Data

const MAX_SAFE_INTEGER = 9007199254740991
const FULL_TRAIT_COUNT = EggPetTraitValidator.TRAIT_KEY_COUNT

-- Tables --
const EggPetValidationHelper = {}

-- Local Functions --
const function ValidateRecordTraitBlock(Record: any, StateCount: number, AllowLegacy: boolean): boolean
	if StateCount == 0 and AllowLegacy then
		return true
	end
	if StateCount ~= FULL_TRAIT_COUNT then
		return false
	end
	return EggPetTraitValidator.validTraits(Record) or (AllowLegacy and EggPetTraitValidator.validTraits(Record, true))
end

const function ValidateEggRecord(EggRecord: any, AllowLegacy: boolean): boolean
	if type(EggRecord) ~= "table" then
		return false
	end

	const ExpectedSize = EggPetPools.sizes[EggRecord.sizeVariant]
		or (if AllowLegacy and EggRecord.sizeVariant == "Big" then 1.25 else nil)
	const InvalidOptionals = (EggRecord.premium ~= nil and type(EggRecord.premium) ~= "boolean")
		or (EggRecord.rewardOrigin ~= nil and not table.find(EggPetPools.rewardOrigins, EggRecord.rewardOrigin))
		or (EggRecord.fusionRarity ~= nil and not table.find(EggPetPools.rarities, EggRecord.fusionRarity))
		or (EggRecord.fusionOneIn ~= nil and not EggPetTraitValidator.integer(EggRecord.fusionOneIn, 1, math.huge))
		or ((EggRecord.fusionRarity == nil) ~= (EggRecord.fusionOneIn == nil))
		or (EggRecord.fusionRarity ~= nil and EggRecord.premium == true)
		or (EggRecord.growthRate ~= nil and EggRecord.growthRate ~= 1 and EggRecord.growthRate ~= 2.5)
	const InvalidHatchStart = EggRecord.hatchStartedAt ~= nil
		and (not EggPetTraitValidator.finite(EggRecord.hatchStartedAt) or EggRecord.hatchStartedAt < EggRecord.readyAt)

	if
		not EggPetTraitValidator.integer(EggRecord.zone, 1, 4)
		or type(EggRecord.rarity) ~= "string"
		or EggPetPools.seconds[EggRecord.rarity] == nil
		or InvalidOptionals
		or not EggPetTraitValidator.validPet(EggRecord.pet, EggRecord.sizeMultiplier)
		or ExpectedSize ~= EggRecord.sizeMultiplier
		or not EggPetTraitValidator.finite(EggRecord.fullScale)
		or EggRecord.fullScale <= 0
		or not EggPetTraitValidator.finite(EggRecord.placedAt)
		or EggRecord.placedAt < 0
		or not EggPetTraitValidator.finite(EggRecord.readyAt)
		or EggRecord.readyAt <= EggRecord.placedAt
		or InvalidHatchStart
		or not EggPetTraitValidator.validPlacement(EggRecord.placement)
	then
		return false
	end

	const StateCount = EggPetTraitValidator.traitState(EggRecord)
	if not ValidateRecordTraitBlock(EggRecord, StateCount, AllowLegacy) then
		return false
	end
	if
		StateCount == FULL_TRAIT_COUNT
		and (
			EggRecord.sizeVariant ~= EggRecord.weightTier
			or EggPetTraitValidator.legacyTier(EggRecord.sizeMultiplier) ~= EggRecord.weightTier
		)
	then
		return false
	end

	const CanonicalName = EggPetIncomeHelper.regionalPet(EggRecord.zone, EggRecord.pet)
	const SpeciesRarity = EggPetCatalog.pets[CanonicalName].rarity
	const Tier = table.find(EggPetPools.rarities, SpeciesRarity) :: number
	const MinTier = EggPetPools.minimumTiers[EggRecord.rarity]
	const InZonePool = table.find(EggPetPools.pools[EggRecord.zone][Tier], CanonicalName) ~= nil
		or EggPetPools.legacyLegendaryPets[EggRecord.zone] == CanonicalName
	const InvalidPremium = EggRecord.premium == true and (EggRecord.rarity ~= "Legendary" or Tier < 4)
	const InvalidFusion = EggRecord.fusionRarity ~= nil
		and (EggRecord.fusionRarity ~= SpeciesRarity or EggRecord.rarity ~= EggPetPools.rarities[math.min(4, Tier)])

	return not (InvalidPremium or InvalidFusion or Tier < MinTier or not InZonePool)
end

const function ValidatePetRecord(PetRecord: any, AllowLegacy: boolean): boolean
	if type(PetRecord) ~= "table" then
		return false
	end
	const InvalidOptionals = (PetRecord.rewardOrigin ~= nil and not table.find(EggPetPools.rewardOrigins, PetRecord.rewardOrigin))
		or (PetRecord.hatchOneIn ~= nil and not EggPetTraitValidator.integer(PetRecord.hatchOneIn, 1, math.huge))
	if
		not EggPetTraitValidator.validPet(PetRecord.name, PetRecord.sizeMultiplier)
		or type(PetRecord.active) ~= "boolean"
		or InvalidOptionals
	then
		return false
	end

	const StateCount = EggPetTraitValidator.traitState(PetRecord)
	if not ValidateRecordTraitBlock(PetRecord, StateCount, AllowLegacy) then
		return false
	end
	if StateCount == FULL_TRAIT_COUNT and EggPetTraitValidator.legacyTier(PetRecord.sizeMultiplier) ~= PetRecord.weightTier then
		return false
	end
	if PetRecord.hatchedAt ~= nil and (not EggPetTraitValidator.finite(PetRecord.hatchedAt) or PetRecord.hatchedAt < 0) then
		return false
	end
	if PetRecord.origin ~= nil and not EggPetTraitValidator.validPlacement(PetRecord.origin) then
		return false
	end
	return true
end

const function ValidateTrailMetadata(DataRecord: any, AllowLegacy: boolean): boolean
	if DataRecord.discovered == nil then
		if not AllowLegacy then
			return false
		end
	elseif type(DataRecord.discovered) ~= "table" then
		return false
	else
		for SpeciesName: any, IsFound: any in pairs(DataRecord.discovered) do
			if type(SpeciesName) ~= "string" or not EggPetCatalog.pets[SpeciesName] or IsFound ~= true then
				return false
			end
		end
	end

	if DataRecord.unreadTrails == nil then
		if not AllowLegacy then
			return false
		end
	elseif not EggPetTraitValidator.integer(DataRecord.unreadTrails, 0, 15) then
		return false
	end

	if DataRecord.trailGuideCompleted == nil then
		if not AllowLegacy then
			return false
		end
	elseif type(DataRecord.trailGuideCompleted) ~= "boolean" then
		return false
	end

	if DataRecord.equippedTrail == nil then
		if not AllowLegacy then
			return false
		end
	elseif not EggPetTraitValidator.integer(DataRecord.equippedTrail, 0, 4) then
		return false
	end

	if DataRecord.equippedTrail and DataRecord.equippedTrail > 0 then
		if not DataRecord.discovered then
			return false
		end
		const FoundCount: number, TotalCount: number = EggPetIncomeHelper.zoneProgress(DataRecord.discovered, DataRecord.equippedTrail)
		if FoundCount ~= TotalCount or TotalCount == 0 then
			return false
		end
	end
	return true
end

-- Functions --

-- ============================================================================
-- 1. PROFILE VALIDATION & INDEX TRAIL MUTATORS
-- ============================================================================

--[=[
	Validates an entire `EggPets` profile state, optionally permitting unmigrated legacy fields.
	@param data any -- Candidate EggPets state.
	@param allowLegacy boolean -- Permit legacy capacity/trait omissions during migration.
	@return boolean -- True if all schema, pool, and capacity invariants pass.
]=]
function EggPetValidationHelper.validateData(data: any, allowLegacy: boolean): boolean
	if
		type(data) ~= "table"
		or not EggPetTraitValidator.integer(data.nextId, 1, MAX_SAFE_INTEGER)
		or not EggPetTraitValidator.integer(data.capacity, 4, EggPetPools.maximumCapacity)
		or type(data.eggs) ~= "table"
		or type(data.pets) ~= "table"
		or not ValidateTrailMetadata(data, allowLegacy)
	then
		return false
	end

	const PendingKey = if data.pendingApex ~= nil then "pendingApex" else "pendingFusion"
	const Pending = data[PendingKey]
	if Pending ~= nil then
		const BothPending = data.pendingApex ~= nil and data.pendingFusion ~= nil
		if
			BothPending
			or type(Pending) ~= "table"
			or not EggPetTraitValidator.validEntityId(Pending.id, data.nextId)
			or data.eggs[Pending.id] ~= nil
			or data.pets[Pending.id] ~= nil
			or type(Pending.egg) ~= "table"
			or Pending.egg.hatchStartedAt ~= nil
		then
			return false
		end
		const IsApexRarity = Pending.egg.rarity == "Epic" or Pending.egg.rarity == "Legendary"
		const InvalidPendingFusion = PendingKey == "pendingFusion" and Pending.egg.fusionRarity == nil
		const InvalidPendingApex = PendingKey == "pendingApex"
			and (not IsApexRarity or Pending.egg.premium ~= nil or Pending.egg.fusionRarity ~= nil)
		if InvalidPendingFusion or InvalidPendingApex then
			return false
		end

		const Candidate = table.clone(data)
		Candidate[PendingKey] = nil
		Candidate.eggs = table.clone(data.eggs)
		Candidate.eggs[Pending.id] = Pending.egg
		return EggPetValidationHelper.validateData(Candidate, allowLegacy)
	end

	for EggId: any, EggRecord: any in pairs(data.eggs) do
		if
			not EggPetTraitValidator.validEntityId(EggId, data.nextId)
			or data.pets[EggId] ~= nil
			or not ValidateEggRecord(EggRecord, allowLegacy)
		then
			return false
		end
	end

	local ActivePets = 0
	for PetId: any, PetRecord: any in pairs(data.pets) do
		if not EggPetTraitValidator.validEntityId(PetId, data.nextId) or not ValidatePetRecord(PetRecord, allowLegacy) then
			return false
		end
		if PetRecord.active then
			ActivePets += 1
		end
	end

	return ActivePets <= data.capacity
end

--[=[
	Validates a current-schema `EggPets` profile record.
	@param data any -- Candidate profile state.
	@return boolean -- True when strictly valid.
]=]
function EggPetValidationHelper.validate(data: any): boolean
	return EggPetValidationHelper.validateData(data, false)
end

--[=[
	Equips an unlocked zone index trail (`1..4`) or unequips (`0`).
	@param data Data -- Mutable player EggPets data.
	@param zone any -- Target trail zone (`0..4`).
	@return boolean -- True if equipped.
]=]
function EggPetValidationHelper.equipTrail(data: Data, zone: any): boolean
	if not EggPetTraitValidator.integer(zone, 0, 4) then
		return false
	end
	const TargetZone = zone :: number
	if TargetZone > 0 then
		const FoundCount: number, TotalCount: number = EggPetIncomeHelper.zoneProgress(data.discovered, TargetZone)
		if TotalCount == 0 or FoundCount ~= TotalCount then
			return false
		end
		data.trailGuideCompleted = true
	end
	data.equippedTrail = TargetZone
	return true
end

--[=[
	Clears observed zone bits (`0..15` bitmask) from `data.unreadTrails`.
	@param data Data -- Mutable player EggPets data.
	@param observed any -- Bitmask of viewed unlocked trails.
	@return boolean -- True if `unreadTrails` changed.
]=]
function EggPetValidationHelper.readTrails(data: Data, observed: any): boolean
	if not EggPetTraitValidator.integer(observed, 0, 15) then
		return false
	end
	const Remaining = bit32.band(data.unreadTrails, bit32.bnot(observed :: number))
	if Remaining == data.unreadTrails then
		return false
	end
	data.unreadTrails = Remaining
	return true
end

return table.freeze(EggPetValidationHelper)
