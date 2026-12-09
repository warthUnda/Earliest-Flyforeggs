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
const EggPetValidationHelper = require(script.Parent.Parent:WaitForChild("InputEntry"):WaitForChild("EggPetValidationHelper"))

-- Configs --
type PetRarity = EggPetCatalog.PetRarity
type RewardOrigin = EggPetCatalog.RewardOrigin
type Pet = EggPetCatalog.Pet
type Data = EggPetCatalog.Data
type Egg = EggPetCatalog.Egg
type Placement = EggPetCatalog.Placement

export type Outcome = {
	rarity: PetRarity,
	chance: number,
	zone: number,
}

const FUSION_INPUT_COUNT = 3
const TIER_OFFSET_CHANCES = table.freeze({ 0.74, 0.2, 0.05, 0.01 })

-- Local Functions --
const function ResolveNearestPoolZone(OriginZone: number, TargetTier: number): number
	if #EggPetPools.pools[OriginZone][TargetTier] > 0 then
		return OriginZone
	end
	local BestZone = OriginZone
	local BestDistance = math.huge
	for CandidateZone: number, ZoneTiers: { { string } } in ipairs(EggPetPools.pools) do
		const Distance = math.abs(CandidateZone - OriginZone)
		if #ZoneTiers[TargetTier] > 0 and Distance < BestDistance then
			BestZone = CandidateZone
			BestDistance = Distance
		end
	end
	return BestZone
end

-- Functions --

-- ============================================================================
-- 1. FUSION PROBABILITY OUTCOMES & TRANSACTIONS
-- ============================================================================

--[=[
	Computes rarity-upgrade probability outcomes and nearest pool zones when fusing 3 copies of `name`.
	@param name string -- Input species key.
	@return { Outcome } -- Merged outcome distribution entries.
]=]
const function Odds(name: string): { Outcome }
	const Definition = assert(EggPetCatalog.pets[name], "Unknown fusion pet")
	const BaseTier = table.find(EggPetPools.rarities, Definition.rarity) :: number
	local OriginZone = 1
	for ZoneIndex: number, ZoneTiers: { { string } } in ipairs(EggPetPools.pools) do
		if table.find(ZoneTiers[BaseTier], name) then
			OriginZone = ZoneIndex
			break
		end
	end

	const Result = {} :: { Outcome }
	for OffsetIndex: number, Chance: number in ipairs(TIER_OFFSET_CHANCES) do
		const TargetTier = math.min(#EggPetPools.rarities, BaseTier + OffsetIndex - 1)
		const TargetZone = ResolveNearestPoolZone(OriginZone, TargetTier)
		const TargetRarity = EggPetPools.rarities[TargetTier]
		const Previous = Result[#Result]
		if Previous and Previous.rarity == TargetRarity then
			Previous.chance += Chance
		else
			table.insert(Result, { rarity = TargetRarity, chance = Chance, zone = TargetZone })
		end
	end
	return Result
end

--[=[
	Rolls a fused output species, zone, rarity, and `1 in N` odds denominator from `tierRoll` and `speciesRoll`.
	@param name string -- Input species key.
	@param tierRoll number -- Uniform `[0, 1)` tier upgrade roll.
	@param speciesRoll number -- Uniform `[0, 1)` species pool roll.
	@return (string, number, PetRarity, number) -- Selected species, zone, rarity, and `oneIn` denominator.
]=]
const function Choose(name: string, tierRoll: number, speciesRoll: number): (string, number, PetRarity, number)
	const Distribution = Odds(name)
	local SelectedOutcome = Distribution[#Distribution]
	local Cumulative = 0
	for _, Entry: Outcome in ipairs(Distribution) do
		Cumulative += Entry.chance
		if tierRoll < Cumulative then
			SelectedOutcome = Entry
			break
		end
	end

	const TierIndex = table.find(EggPetPools.rarities, SelectedOutcome.rarity) :: number
	const Pool = EggPetPools.pools[SelectedOutcome.zone][TierIndex]
	const SelectedPet = Pool[math.clamp(math.floor(speciesRoll * #Pool) + 1, 1, #Pool)]
	const OneIn = EggPetRollHelper.roundedOneIn(#Pool / SelectedOutcome.chance)
	return SelectedPet, SelectedOutcome.zone, SelectedOutcome.rarity, OneIn
end

--[=[
	Resolves effective `RewardOrigin` for compliance checks on legacy and current pets.
	@param pet Pet -- Pet record.
	@return RewardOrigin -- `"Earned"`, `"Paid"`, or `"Unknown"`.
]=]
const function ResolveRewardOrigin(pet: Pet): RewardOrigin
	if pet.rewardOrigin then
		return pet.rewardOrigin
	end
	const TierIndex = table.find(EggPetPools.rarities, EggPetCatalog.pets[pet.name].rarity) :: number
	return if TierIndex < 4 then "Earned" else "Unknown"
end

--[=[
	Validates a 3-pet fusion selection for species uniformity, unequipped readiness, and paid-random-item compliance.
	@param data Data -- Player EggPets data.
	@param ids any -- Candidate array of 3 pet ID strings.
	@param now number -- Current timestamp.
	@param paidAllowed boolean? -- Whether paid/unknown origin pets may be fused.
	@return (string?, string?, RewardOrigin?) -- Validated species name, error message (if rejected), and propagated origin.
]=]
const function Selection(
	data: Data,
	ids: any,
	now: number,
	paidAllowed: boolean?
): (string?, string?, RewardOrigin?)
	if data.pendingFusion or data.pendingApex then
		return nil, "Place the egg you are carrying before fusing again.", nil
	end
	if type(ids) ~= "table" or #ids ~= FUSION_INPUT_COUNT then
		return nil, "Choose three pets of the same species.", nil
	end

	const Seen = {} :: { [string]: boolean }
	local SharedName: string? = nil
	local Count = 0
	local CombinedOrigin: RewardOrigin = "Earned"

	for Key: any, RawId: any in pairs(ids) do
		if type(Key) ~= "number" or Key % 1 ~= 0 or Key < 1 or Key > FUSION_INPUT_COUNT then
			return nil, "Choose exactly three pets.", nil
		end
		const PetId = if type(RawId) == "string" then RawId else nil
		const PetRecord = if PetId then data.pets[PetId] else nil
		if not PetId or not PetRecord or Seen[PetId] or now < EggPetIncomeHelper.petReadyAt(PetRecord) then
			return nil, "One of those pets is no longer available.", nil
		end
		if PetRecord.active then
			return nil, "Unequip your pets before fusing them.", nil
		end
		if SharedName and PetRecord.name ~= SharedName then
			return nil, "All three pets must be the same species.", nil
		end

		Seen[PetId] = true
		SharedName = PetRecord.name
		const SourceOrigin = ResolveRewardOrigin(PetRecord)
		if SourceOrigin == "Paid" or (SourceOrigin == "Unknown" and CombinedOrigin == "Earned") then
			CombinedOrigin = SourceOrigin
		end
		Count += 1
	end

	if Count ~= FUSION_INPUT_COUNT then
		return nil, "Choose exactly three pets.", nil
	end
	if CombinedOrigin ~= "Earned" and paidAllowed ~= true then
		return nil, "Paid or untracked pets cannot be fused on this account. Choose pets earned in play.", nil
	end
	return SharedName, nil, CombinedOrigin
end

--[=[
	Atomically consumes 3 selected pets and stores `egg` into `data.pendingFusion`.
	@param data Data -- Mutable player EggPets data.
	@param ids any -- Array of 3 input pet IDs.
	@param egg Egg -- Pre-rolled fusion egg record.
	@param now number -- Current timestamp.
	@param paidAllowed boolean? -- Whether paid/unknown origin inputs are allowed.
	@return string? -- Allocated pending fusion egg ID, or nil if rejected.
]=]
const function Commit(data: Data, ids: any, egg: Egg, now: number, paidAllowed: boolean?): string?
	const InputName: string?, _: string?, Origin: RewardOrigin? = Selection(data, ids, now, paidAllowed)
	const OutputTier = if egg.fusionRarity then table.find(EggPetPools.rarities, egg.fusionRarity) else nil
	if not InputName or not Origin or not OutputTier then
		return nil
	end

	const InputTier = table.find(EggPetPools.rarities, EggPetCatalog.pets[InputName].rarity) :: number
	if OutputTier < InputTier then
		return nil
	end

	const Candidate = table.clone(data)
	Candidate.pets = table.clone(data.pets)
	for _, PetId: string in ipairs(ids :: { string }) do
		Candidate.pets[PetId] = nil
	end

	const NewId = tostring(Candidate.nextId)
	const OutputEgg = table.clone(egg)
	OutputEgg.rewardOrigin = Origin
	Candidate.pendingFusion = { id = NewId, egg = OutputEgg }
	Candidate.nextId += 1
	if not EggPetValidationHelper.validate(Candidate) then
		return nil
	end

	data.pets = Candidate.pets
	data.pendingFusion = Candidate.pendingFusion
	data.nextId = Candidate.nextId
	return NewId
end

--[=[
	Places the player's carried `pendingFusion` egg onto a lot placement and starts incubation.
	@param data Data -- Mutable player EggPets data.
	@param id string -- Pending fusion egg ID.
	@param placement Placement -- Lot placement pose.
	@param now number -- Current timestamp.
	@param growthRate number -- Active growth rate multiplier.
	@return boolean -- True if placed and validated.
]=]
const function PlacePending(
	data: Data,
	id: string,
	placement: Placement,
	now: number,
	growthRate: number
): boolean
	const Pending = data.pendingFusion
	if not Pending or Pending.id ~= id then
		return false
	end

	const PlacedEgg = table.clone(Pending.egg)
	PlacedEgg.placement = placement
	PlacedEgg.placedAt = now
	PlacedEgg.growthRate = growthRate
	PlacedEgg.readyAt = now + EggPetIncomeHelper.duration(PlacedEgg.zone, PlacedEgg.rarity) / growthRate

	const Candidate = table.clone(data)
	Candidate.pendingFusion = nil
	Candidate.eggs = table.clone(data.eggs)
	Candidate.eggs[id] = PlacedEgg
	if not EggPetValidationHelper.validate(Candidate) then
		return false
	end

	data.pendingFusion = nil
	data.eggs = Candidate.eggs
	return true
end

const FusionRules = table.freeze({
	odds = Odds,
	choose = Choose,
	selection = Selection,
	commit = Commit,
	placePending = PlacePending,
	rewardOrigin = ResolveRewardOrigin,
})

return FusionRules
