--!strict
--!native
--!optimize 2

-- Static References --
const CoreFolder = script.Parent.Parent :: Folder

-- Libraries --
const Configs = require(script.Parent:WaitForChild("Configs"))
const EggPetCatalog = require(script.Parent:WaitForChild("EggPetCatalog"))
const EggPetPools = require(script.Parent:WaitForChild("EggPetPools"))
const EggPetRollHelper = require(CoreFolder:WaitForChild("Rewards"):WaitForChild("EggPetRollHelper"))
const FusionRules = require(CoreFolder:WaitForChild("Changer"):WaitForChild("FusionRules"))

-- Configs --
type EggRarity = EggPetCatalog.EggRarity

const ROUNDING_NOTICE = "Probabilities are rounded; total of displayed individual probabilities may not equal 100%."
const WEIGHT_TIERS = Configs.weightTierNames
const PREMIUM_RARITIES = Configs.premiumRarities
const ZONE_NAMES = Configs.zoneNames
const EGG_RARITIES = Configs.eggRarities

-- Local Functions --
const function FormatPercent(value: number): string
	const DecimalPlaces = if value > 0 then math.max(6, 4 - math.floor(math.log10(value))) else 6
	const Trimmed = string.format("%." .. DecimalPlaces .. "f", value):gsub("0+$", ""):gsub("%.$", "")
	return Trimmed .. "%"
end

const function AppendWeightTierDescriptions(Lines: { string })
	for _, TierName: string in ipairs(WEIGHT_TIERS) do
		const Band = EggPetPools.weightTiers[TierName]
		table.insert(
			Lines,
			`{TierName} weight ({FormatPercent(Band.chance * 100)}): {Band.weight[1]}-{Band.weight[2]} times the species' base weight. Within the tier, weight uses a uniform random fraction raised to {Band.exponent}.`
		)
	end
end

-- Functions --

-- ============================================================================
-- 1. REGULATORY PROBABILITY DISCLOSURE FORMATTERS
-- ============================================================================

--[=[
	Builds full joint probability disclosure text for paid/earned Rainbow (Premium) Eggs.
	@return string -- Multi-paragraph disclosure report.
]=]
const function BuildPremiumDisclosure(): string
	const Lines: { string } = {
		"Each egg independently rolls species, mutation and weight tier. Every combination is listed below. Luck does not change these odds.",
	}
	AppendWeightTierDescriptions(Lines)
	table.insert(Lines, ROUNDING_NOTICE)

	for _, RarityName: string in ipairs(PREMIUM_RARITIES) do
		const Pool = EggPetPools.premiumPools[RarityName]
		const SpeciesBaseOdds = EggPetPools.premiumOdds[RarityName] / #Pool
		for _, SpeciesKey: string in ipairs(Pool) do
			const Display = EggPetCatalog.displayName(SpeciesKey)
			table.insert(Lines, `{Display} base weight: {EggPetCatalog.baseWeights[SpeciesKey]} kg.`)
			for _, MutationEntry in ipairs(EggPetPools.mutations) do
				for _, TierName: string in ipairs(WEIGHT_TIERS) do
					const JointChance = SpeciesBaseOdds * MutationEntry.chance * EggPetPools.weightTiers[TierName].chance
					table.insert(Lines, `{Display} / {MutationEntry.name} / {TierName}: {FormatPercent(JointChance * 100)}`)
				end
			end
		end
	end
	return table.concat(Lines, "\n\n")
end

--[=[
	Builds zone-by-zone normal egg hatch probability disclosure text at `luck`.
	@param luck number -- Active effective player luck.
	@return string -- Multi-paragraph disclosure report.
]=]
const function BuildHatchDisclosure(luck: number): string
	const Lines: { string } = {
		"The pass doubles Luck earned on future runs. Buying it does not immediately double saved Luck or hatch probabilities. Hatch odds improve gradually with Luck, using diminishing returns.",
		"Current odds below include any active timed Luck boost. Already planted eggs keep their saved outcomes. Premium egg, mutation and weight odds are unaffected by Luck.",
		ROUNDING_NOTICE,
	}

	for ZoneIndex: number, ZoneName: string in ipairs(ZONE_NAMES) do
		for _, RarityName: EggRarity in ipairs(EGG_RARITIES) do
			table.insert(Lines, `{ZoneName} / {RarityName} egg`)
			for TierIndex: number, TierChance: number in ipairs(EggPetRollHelper.weights(ZoneIndex, RarityName, luck)) do
				if TierChance <= 0 then
					continue
				end
				const DisplayNames = {} :: { string }
				for _, SpeciesKey: string in ipairs(EggPetPools.pools[ZoneIndex][TierIndex]) do
					table.insert(DisplayNames, EggPetCatalog.displayName(SpeciesKey))
				end
				table.insert(Lines, `{FormatPercent(TierChance / #DisplayNames)} each: {table.concat(DisplayNames, ", ")}`)
			end
		end
	end
	return table.concat(Lines, "\n\n")
end

--[=[
	Builds full joint probability disclosure text for fusing 3 pets of species `name`.
	@param name string -- Input species key.
	@return string -- Multi-paragraph disclosure report.
]=]
const function BuildFusionDisclosure(name: string): string
	const Lines: { string } = {
		"Fusing consumes all three selected pets. Each fusion independently rolls species, mutation and weight tier. Input mutations and weights do not carry over. Luck does not change fusion odds.",
		"Every species / mutation / weight-tier combination and its joint probability is listed below.",
		ROUNDING_NOTICE,
	}
	AppendWeightTierDescriptions(Lines)

	for _, Entry in ipairs(FusionRules.odds(name)) do
		const TierIndex = table.find(EggPetPools.rarities, Entry.rarity) :: number
		const Pool = EggPetPools.pools[Entry.zone][TierIndex]
		const SpeciesChance = Entry.chance / #Pool
		for _, SpeciesKey: string in ipairs(Pool) do
			const Display = EggPetCatalog.displayName(SpeciesKey)
			table.insert(
				Lines,
				`{Display} / {Entry.rarity}. Base weight: {EggPetCatalog.baseWeights[SpeciesKey]} kg. Species chance: {FormatPercent(SpeciesChance * 100)}.`
			)
			for _, MutationEntry in ipairs(EggPetPools.mutations) do
				for _, TierName: string in ipairs(WEIGHT_TIERS) do
					const JointChance = SpeciesChance * MutationEntry.chance * EggPetPools.weightTiers[TierName].chance
					table.insert(Lines, `{Display} / {MutationEntry.name} / {TierName}: {FormatPercent(JointChance * 100)}`)
				end
			end
		end
	end
	return table.concat(Lines, "\n\n")
end

const EggOddsDisclosure = table.freeze({
	premium = BuildPremiumDisclosure,
	hatch = BuildHatchDisclosure,
	fusion = BuildFusionDisclosure,
})

return EggOddsDisclosure
