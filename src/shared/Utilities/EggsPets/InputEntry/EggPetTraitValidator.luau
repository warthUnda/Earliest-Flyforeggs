--!strict
--!native
--!optimize 2

-- Static References --
const InfoFolder = script.Parent.Parent:WaitForChild("info") :: Folder

-- Libraries --
const EggPetCatalog = require(InfoFolder:WaitForChild("EggPetCatalog"))
const EggPetPools = require(InfoFolder:WaitForChild("EggPetPools"))

-- Configs --
type WeightTier = EggPetCatalog.WeightTier

const TRAIT_KEYS = table.freeze({ "mutation", "weightTier", "weightKg", "scaleMultiplier", "incomeFactor" })
const PLACEMENT_KEYS = table.freeze({ "x", "y", "z", "yaw" })

-- Tables --
const EggPetTraitValidator = {
	TRAIT_KEY_COUNT = #TRAIT_KEYS,
}

-- Functions --

-- ============================================================================
-- 1. PRIMITIVE, PLACEMENT & TRAIT CORRELATION VALIDATORS
-- ============================================================================

--[=[
	Checks whether `value` is a finite non-NaN number.
	@param value any -- Candidate value.
	@return boolean -- True if finite number.
]=]
function EggPetTraitValidator.finite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) < math.huge
end

--[=[
	Checks whether `value` is an integer within `[minimum, maximum]`.
	@param value any -- Candidate value.
	@param minimum number -- Inclusive lower bound.
	@param maximum number -- Inclusive upper bound.
	@return boolean -- True if integer within bounds.
]=]
function EggPetTraitValidator.integer(value: any, minimum: number, maximum: number): boolean
	return EggPetTraitValidator.finite(value) and value % 1 == 0 and value >= minimum and value <= maximum
end

--[=[
	Validates that a string entity key parses as a canonical positive integer `< nextId`.
	@param idValue any -- Candidate entity ID string.
	@param nextId number -- Exclusive upper numeric ID bound.
	@return boolean -- True if canonical stringified integer ID.
]=]
function EggPetTraitValidator.validEntityId(idValue: any, nextId: number): boolean
	const NumericId = if type(idValue) == "string" then tonumber(idValue) else nil
	return NumericId ~= nil
		and EggPetTraitValidator.integer(NumericId, 1, nextId - 1)
		and tostring(NumericId) == idValue
end

--[=[
	Validates that a placement dictionary contains finite `x`, `y`, `z`, and `yaw` numbers.
	@param candidate any -- Candidate placement table.
	@return boolean -- True if valid placement pose.
]=]
function EggPetTraitValidator.validPlacement(candidate: any): boolean
	if type(candidate) ~= "table" then
		return false
	end
	for _, Key: string in ipairs(PLACEMENT_KEYS) do
		if not EggPetTraitValidator.finite(candidate[Key]) then
			return false
		end
	end
	return true
end

--[=[
	Validates species existence and allowed legacy/current `sizeMultiplier` discrete values.
	@param name any -- Species key.
	@param sizeMultiplier any -- Model size multiplier.
	@return boolean -- True if valid species and size multiplier.
]=]
function EggPetTraitValidator.validPet(name: any, sizeMultiplier: any): boolean
	return type(name) == "string"
		and EggPetCatalog.pets[name] ~= nil
		and (sizeMultiplier == 1 or sizeMultiplier == 1.25 or sizeMultiplier == 1.6)
end

--[=[
	Maps a discrete `sizeMultiplier` (`1`, `1.25`, `1.6`) to its canonical `WeightTier`.
	@param sizeMultiplier number -- Discrete size multiplier.
	@return WeightTier? -- Corresponding weight tier, or nil.
]=]
function EggPetTraitValidator.legacyTier(sizeMultiplier: number): WeightTier?
	return if sizeMultiplier == 1
		then "Normal"
		elseif sizeMultiplier == 1.25 then "Large"
		elseif sizeMultiplier == 1.6 then "Huge"
		else nil
end

--[=[
	Counts how many of the 5 trait fields are populated on a record.
	@param record any -- Egg or Pet table.
	@return number -- Count of non-nil trait keys (`0..5`).
]=]
function EggPetTraitValidator.traitState(record: any): number
	local Count = 0
	for _, Key: string in ipairs(TRAIT_KEYS) do
		if record[Key] ~= nil then
			Count += 1
		end
	end
	return Count
end

--[=[
	Verifies that a record's weight, scale, and income factor correlate identically to the same within-tier curve point.
	@param record any -- Egg or Pet table.
	@param legacyWeight boolean? -- True to validate pre-5x legacy base weights.
	@return boolean -- True if trait correlation invariants hold within floating-point tolerance.
]=]
function EggPetTraitValidator.validTraits(record: any, legacyWeight: boolean?): boolean
	const MutationKey = record.mutation
	const TierKey = record.weightTier
	const Band = if type(TierKey) == "string" then EggPetPools.weightTiers[TierKey] else nil
	local BaseWeight = EggPetCatalog.baseWeights[record.pet or record.name]
	if BaseWeight and legacyWeight then
		BaseWeight /= 5
	end
	const MutationFactor = if type(MutationKey) == "string" then EggPetPools.mutationFactors[MutationKey] else nil

	if not Band or not BaseWeight or not MutationFactor then
		return false
	end
	if
		not EggPetTraitValidator.finite(record.weightKg)
		or record.weightKg < BaseWeight * (Band.weight[1] - 1e-9)
		or record.weightKg > BaseWeight * (Band.weight[2] + 1e-9)
		or not EggPetTraitValidator.finite(record.scaleMultiplier)
		or record.scaleMultiplier < Band.scale[1]
		or record.scaleMultiplier > Band.scale[2]
		or not EggPetTraitValidator.finite(record.incomeFactor)
		or record.incomeFactor < Band.income[1] * MutationFactor
		or record.incomeFactor > Band.income[2] * MutationFactor
	then
		return false
	end

	const Alpha = (record.weightKg / BaseWeight - Band.weight[1]) / (Band.weight[2] - Band.weight[1])
	const ExpectedScale = Band.scale[1] + (Band.scale[2] - Band.scale[1]) * Alpha
	const ExpectedIncome = (Band.income[1] + (Band.income[2] - Band.income[1]) * Alpha) * MutationFactor
	return math.abs(record.scaleMultiplier - ExpectedScale) < 1e-6
		and math.abs(record.incomeFactor - ExpectedIncome) < 1e-6
end

return table.freeze(EggPetTraitValidator)
