--!strict
--!native
--!optimize 2

-- Libraries --
const UpgradeEconomy = require(script.Parent:WaitForChild("UpgradeEconomy"))

-- Configs --
export type Kind = "gliders" | "boosters"
export type Rarity = "Common" | "Rare" | "Epic" | "Legendary" | "Mythic" | "Divine"

export type Item = {
	Kind: Kind,
	Id: string,
	Rarity: Rarity,
	Order: number,
	Cost: number,
}

export type Collection = {
	owned: { [string]: boolean },
	selected: string,
}

export type Data = {
	gliders: Collection,
	boosters: Collection,
}

const KINDS = table.freeze({ "gliders", "boosters" } :: { Kind })
const RARITIES = table.freeze({ "Common", "Rare", "Epic", "Legendary", "Mythic", "Divine" } :: { Rarity })

-- Tables --
const Items: { gliders: { Item }, boosters: { Item } } = {
	gliders = {},
	boosters = {},
}

const Entries: { gliders: { [string]: Item }, boosters: { [string]: Item } } = {
	gliders = {},
	boosters = {},
}

const Progression: { [Kind]: { { string } } } = {
	gliders = {
		{ "kite", "OldGlider", "Balloon" },
		{ "Umbrella", "ProGlider" },
		{ "CeilingFan", "Parachute", "HighTechGlider" },
		{ "HotAirBalloon", "Paratrike" },
		{ "Zeppelin", "SailPlane" },
		{ "Wings" },
	},
	boosters = {
		{ "WaterJetpack", "Oxygen Tank (VEX)", "ClockworkJetpack" },
		{ "ExtinguisherJetpack", "Jetpack" },
		{ "Firework", "ToyRocket", "Model" },
		{ "Missile", "NuclearJetpack" },
		{ "SpaceshipBooster", "AlienPropulsor" },
	},
}

const RawPrices = UpgradeEconomy.Prices :: { [string]: { [string]: number } }
const ItemsByKind = Items :: { [string]: { Item } }
const EntriesByKind = Entries :: { [string]: { [string]: Item } }

for _, GearKind: Kind in ipairs(KINDS) do
	const Tiers = Progression[GearKind]
	const TargetList = ItemsByKind[GearKind]
	const TargetMap = EntriesByKind[GearKind]
	for TierIndex: number, Ids: { string } in ipairs(Tiers) do
		for _, GearId: string in ipairs(Ids) do
			const EntryItem: Item = table.freeze({
				Kind = GearKind,
				Id = GearId,
				Rarity = RARITIES[TierIndex],
				Order = #TargetList + 1,
				Cost = RawPrices[GearKind][GearId],
			})
			table.insert(TargetList, EntryItem)
			TargetMap[GearId] = EntryItem
		end
	end
	table.freeze(TargetList)
	table.freeze(TargetMap)
end

-- Local Functions --
const function IsValidCollection(RawCollection: any, CatalogMap: { [string]: Item }): boolean
	if type(RawCollection) ~= "table" then
		return false
	end
	const Owned = RawCollection.owned
	const Selected = RawCollection.selected
	if type(Owned) ~= "table" or type(Selected) ~= "string" then
		return false
	end
	for IdKey: any, IsOwned: any in pairs(Owned) do
		if type(IdKey) ~= "string" or not CatalogMap[IdKey] or IsOwned ~= true then
			return false
		end
	end
	if Selected ~= "" and Owned[Selected] ~= true then
		return false
	end
	return true
end

-- Functions --

-- ============================================================================
-- 1. GEAR INVENTORY TEMPLATE, VALIDATION & PURCHASE
-- ============================================================================

--[=[
	Creates a default gear inventory containing the starter `"kite"` glider.
	@return Data -- Initialized gear ownership data.
]=]
const function Template(): Data
	return {
		gliders = { owned = { kite = true }, selected = "kite" },
		boosters = { owned = {}, selected = "" },
	}
end

--[=[
	Validates persisted gear ownership collections and active selections.
	@param data any -- Candidate saved gear data.
	@return boolean -- True if structurally valid and starter kite ownership holds.
]=]
const function Validate(data: any): boolean
	if type(data) ~= "table" then
		return false
	end
	for _, GearKind: Kind in ipairs(KINDS) do
		if not IsValidCollection(data[GearKind], EntriesByKind[GearKind]) then
			return false
		end
	end
	return data.gliders.owned.kite == true and data.gliders.selected ~= ""
end

--[=[
	Executes an atomic non-yielding gear purchase against `coins`, unlocking and selecting the item.
	@param data Data -- Mutable player gear profile table.
	@param kind Kind -- `"gliders"` or `"boosters"`.
	@param id string -- Target gear ID.
	@param coins number -- Current player coin balance.
	@param stage string? -- Optional onboarding stage for tutorial pricing.
	@return (number?, boolean) -- Remaining coins (nil if rejected) and whether a new purchase occurred.
]=]
const function Purchase(data: Data, kind: Kind, id: string, coins: number, stage: string?): (number?, boolean)
	const TargetItem = EntriesByKind[kind][id]
	if not TargetItem then
		return nil, false
	end

	const TargetCollection = (data :: { [string]: Collection })[kind]
	if TargetCollection.owned[id] then
		return coins, false
	end

	const Price = UpgradeEconomy.gearCost(kind, id, stage) :: number
	if not (coins >= Price and coins < math.huge and (Price == 0 or coins - Price < coins)) then
		return nil, false
	end

	TargetCollection.owned[id] = true
	TargetCollection.selected = id
	return coins - Price, true
end

const GearRules = table.freeze({
	Items = table.freeze(Items),
	Entries = table.freeze(Entries),
	template = Template,
	validate = Validate,
	purchase = Purchase,
})

return GearRules
