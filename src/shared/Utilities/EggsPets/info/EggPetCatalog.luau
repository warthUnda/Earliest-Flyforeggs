--!strict
--!native
--!optimize 2

-- Configs --
export type EggRarity = "Common" | "Rare" | "Epic" | "Legendary"
export type PetRarity = EggRarity | "Mythic" | "Divine"
export type Mutation = "Ordinary" | "Silver" | "Golden" | "Diamond" | "Rainbow"
export type WeightTier = "Normal" | "Large" | "Huge"
export type RewardOrigin = "Earned" | "Paid" | "Unknown"

export type PetDefinition = {
	model: string,
	rarity: PetRarity,
	walk: boolean,
	clip: string?,
	source: string?,
	flightSource: string?,
	flightClip: string?,
}

export type Traits = {
	mutation: Mutation,
	weightTier: WeightTier,
	weightKg: number,
	scaleMultiplier: number,
	incomeFactor: number,
}

export type Placement = {
	x: number,
	y: number,
	z: number,
	yaw: number,
}

export type Egg = {
	premium: boolean?,
	rewardOrigin: RewardOrigin?,
	fusionRarity: PetRarity?,
	fusionOneIn: number?,
	growthRate: number?,
	zone: number,
	rarity: EggRarity,
	sizeVariant: string,
	sizeMultiplier: number,
	fullScale: number,
	placedAt: number,
	readyAt: number,
	hatchStartedAt: number?,
	placement: Placement,
	pet: string,
	mutation: Mutation,
	weightTier: WeightTier,
	weightKg: number,
	scaleMultiplier: number,
	incomeFactor: number,
}

export type Pet = Traits & {
	name: string,
	rewardOrigin: RewardOrigin?,
	sizeMultiplier: number,
	active: boolean,
	origin: Placement?,
	hatchedAt: number?,
	hatchOneIn: number?,
}

export type PendingFusion = {
	id: string,
	egg: Egg,
}

export type PendingApex = {
	id: string,
	egg: Egg,
}

export type Data = {
	nextId: number,
	capacity: number,
	eggs: { [string]: Egg },
	pets: { [string]: Pet },
	discovered: { [string]: boolean },
	equippedTrail: number,
	unreadTrails: number,
	trailGuideCompleted: boolean,
	pendingFusion: PendingFusion?,
	pendingApex: PendingApex?,
}

-- Tables --
const DisplayNames: { [string]: string } = table.freeze({
	MonkeyBat = "Bunny Bat",
	UnderVulture = "Under Vulture",
	FatChirp = "Fat Chirp",
	VenoBee = "Venowasp",
	Cherryblossombird = "Cherry Blossom Bird",
})

const Pets: { [string]: PetDefinition } = {
	Bat = { model = "bat_rigged_roblox", rarity = "Common", walk = false },
	Bumblebee = { model = "bumblebee_rigged_roblox", rarity = "Common", walk = false },
	UglyDuckling = { model = "uglyduckling_rigged_roblox", rarity = "Common", walk = false },
	Toucan = { model = "toucan_rigged_roblox", rarity = "Epic", walk = false },
	Macaw = { model = "macaw_rigged_roblox", rarity = "Rare", walk = false },
	Crow = { model = "crow_rigged_roblox", rarity = "Rare", walk = false },
	SnowyOwl = { model = "snowyowl_rigged_roblox", rarity = "Epic", walk = false },
	DesertBat = { model = "desertbat_rigged_roblox", rarity = "Rare", walk = false },
	HighlandToucan = { model = "highlandtoucan_rigged_roblox", rarity = "Rare", walk = false },
	OceanBumblebee = { model = "oceanbumblebee_rigged_roblox", rarity = "Epic", walk = false },
	IslandMacaw = { model = "islandmacaw_rigged_roblox", rarity = "Epic", walk = false },
	BaldEagle = { model = "baldeagle_rigged_roblox", rarity = "Rare", walk = false },
	Duck = { model = "duck_rigged_roblox", rarity = "Rare", walk = true, clip = "Duck_Walk", flightClip = "Duck_Flight" },
	Rooster = { model = "rooster_rigged_roblox", rarity = "Rare", walk = true, clip = "Walk", flightClip = "Flight" },
	Moth = { model = "moth_rigged_roblox", rarity = "Rare", walk = false },
	FatChirp = { model = "fatchirp_rigged_roblox", rarity = "Epic", walk = false },
	Wasp = { model = "wasp_rigged_roblox", rarity = "Rare", walk = false },
	Lovebird = { model = "lovebird_rigged_roblox", rarity = "Epic", walk = false },
	CoralButterfly = { model = "coralbutterfly_rigged_roblox", rarity = "Epic", walk = false },
	Raven = { model = "Raven_rigged_roblox", rarity = "Epic", walk = false },
	Beetle = { model = "beetle_rigged_roblox", rarity = "Epic", walk = false },
	DullBird = { model = "dullbird_rigged_roblox", rarity = "Epic", walk = false },
	MountainDullBird = { model = "mountaindullbird_rigged_roblox", rarity = "Legendary", walk = false },
	MonkeyBat = { model = "monkeybat_rigged_roblox", rarity = "Epic", walk = false },
	Ostrich = {
		model = "ostrich_rigged_roblox",
		rarity = "Epic",
		walk = true,
		source = "ostrich_walk_roblox",
		flightSource = "ostrich_rigged_roblox",
		flightClip = "Scene",
	},
	BlueEagle = { model = "blueeagle_rigged_roblox", rarity = "Legendary", walk = false },
	GlacierEagle = { model = "glaciereagle_rigged_roblox", rarity = "Epic", walk = false },
	MarinerRaven = { model = "marinerraven_rigged_roblox", rarity = "Legendary", walk = false },
	Crane = { model = "crane_rigged_roblox", rarity = "Legendary", walk = true, clip = "Walk", flightClip = "Fly" },
	Cherryblossombird = { model = "cherryblossombird_rigged_roblox", rarity = "Legendary", walk = false },
	Butterfly = { model = "butterfly_rigged_roblox", rarity = "Legendary", walk = false },
	MoonOwl = { model = "moonowl_rigged_roblox", rarity = "Mythic", walk = false },
	SunOwl = { model = "sunowl_rigged_roblox", rarity = "Mythic", walk = false },
	VenoBee = { model = "venobee_rigged_roblox", rarity = "Mythic", walk = false },
	UnderVulture = {
		model = "undervulture_rigged_roblox",
		rarity = "Mythic",
		walk = true,
		source = "undervulture_walk_roblox",
		flightSource = "undervulture_rigged_roblox",
		flightClip = "Scene",
	},
	BirdDemon = { model = "birddemon_rigged_roblox", rarity = "Divine", walk = true, clip = "Walk", flightClip = "Fly" },
}

const BaseIncomes: { [string]: number } = {
	Bat = 8.32,
	Bumblebee = 16.64,
	UglyDuckling = 33.28,
	Toucan = 5491.2,
	Macaw = 1029.6,
	Crow = 1347.84,
	SnowyOwl = 45968,
	DesertBat = 823.68,
	HighlandToucan = 1647.36,
	OceanBumblebee = 32448,
	IslandMacaw = 40560,
	BaldEagle = 561.6,
	Duck = 436.8,
	Rooster = 1029.6,
	Moth = 823.68,
	FatChirp = 10483.2,
	Wasp = 2096.64,
	Lovebird = 45968,
	CoralButterfly = 59488,
	Raven = 3744,
	Beetle = 5948.8,
	DullBird = 7436,
	MountainDullBird = 188697.6,
	MonkeyBat = 10483.2,
	Ostrich = 14976,
	BlueEagle = 321235.2,
	GlacierEagle = 21216,
	MarinerRaven = 438048,
	Crane = 188697.6,
	Cherryblossombird = 40435.2,
	Butterfly = 88957.44,
	MoonOwl = 865280,
	SunOwl = 865280,
	VenoBee = 146432,
	UnderVulture = 349440,
	BirdDemon = 4326400,
}

const BaseWeights: { [string]: number } = {
	Bat = 0.5,
	Bumblebee = 0.025,
	UglyDuckling = 10,
	Toucan = 7.5,
	Macaw = 6,
	Crow = 5,
	SnowyOwl = 12.5,
	DesertBat = 0.5,
	HighlandToucan = 7.5,
	OceanBumblebee = 0.025,
	IslandMacaw = 6,
	BaldEagle = 25,
	Duck = 12.5,
	Rooster = 15,
	Moth = 0.01,
	FatChirp = 9,
	Wasp = 0.025,
	Lovebird = 0.3,
	CoralButterfly = 0.01,
	Raven = 7.5,
	Beetle = 0.1,
	DullBird = 6,
	MountainDullBird = 6,
	MonkeyBat = 6.5,
	Ostrich = 225,
	BlueEagle = 25,
	GlacierEagle = 25,
	MarinerRaven = 7.5,
	Crane = 30,
	Cherryblossombird = 5,
	Butterfly = 0.01,
	MoonOwl = 20,
	SunOwl = 20,
	VenoBee = 1.5,
	UnderVulture = 40,
	BirdDemon = 50,
}

-- Functions --

-- ============================================================================
-- 1. DISPLAY NAME FORMATTING
-- ============================================================================

--[=[
	Formats an internal PascalCase pet identifier into its player-facing display name.
	@param name string -- Internal species identifier.
	@return string -- Human-readable pet display name.
]=]
const function FormatDisplayName(name: string): string
	const CustomName = DisplayNames[name]
	if CustomName then
		return CustomName
	end
	const SpacedName = name:gsub("(%l)(%u)", "%1 %2")
	return SpacedName
end

const EggPetCatalog = table.freeze({
	pets = Pets,
	baseIncomes = BaseIncomes,
	baseWeights = BaseWeights,
	displayName = FormatDisplayName,
})

return EggPetCatalog
