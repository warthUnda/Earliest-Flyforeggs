--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder

-- Libraries --
const SystemsConfigs = require(SharedFolder:WaitForChild("SystemsConfigs"))

-- Configs --
const SLED_PRICES = SystemsConfigs.Economy.Prices.sleds
const DEFAULT_ID = "Plank"

export type Item = {
	Id: string,
	Name: string,
	Cost: number?,
	Speed: number,
}

-- Tables --
const Items: { Item } = {
	{ Id = "OldSled", Name = "Basic Sled", Speed = 10 },
	{ Id = "Plank", Name = "Plank", Speed = 5 },
	{ Id = "OpenBackSled", Name = "Basic Sleigh", Speed = 20 },
	{ Id = "SantaSleigh", Name = "Santa's Sleigh", Speed = 40 },
	{ Id = "HighTechBobsled", Name = "High Tech Bobsled", Speed = 35 },
	{ Id = "HighTechSleigh", Name = "High Tech Sleigh", Speed = 30 },
	{ Id = "BobSled", Name = "Bobsled", Speed = 25 },
}

const Entries = {} :: { [string]: Item }
const RawPrices = SLED_PRICES :: { [string]: number? }
for _, EntryItem: Item in ipairs(Items) do
	EntryItem.Cost = RawPrices[EntryItem.Id]
	Entries[EntryItem.Id] = table.freeze(EntryItem)
end

const Progression = table.clone(Items)
table.sort(Progression, function(Left: Item, Right: Item): boolean
	return Left.Speed < Right.Speed
end)

const Positions = {} :: { [string]: number }
const Scales = {} :: { [number]: number }
for Index: number, EntryItem: Item in ipairs(Progression) do
	Positions[EntryItem.Id] = Index
	Scales[EntryItem.Speed] = if Index == 1 then 0.75 else 1 + (Index - 2) / (#Progression - 2)
end

-- Functions --

-- ============================================================================
-- 1. SLED PROGRESSION & SPEED SCALING
-- ============================================================================

--[=[
	Returns the next higher-speed sled in progression order after the given sled ID.
	@param id string -- Current sled identifier.
	@return Item? -- Next sled entry, or nil if at maximum tier or unknown.
]=]
const function NextOf(id: string): Item?
	const CurrentIndex = Positions[id]
	return if CurrentIndex then Progression[CurrentIndex + 1] else nil
end

--[=[
	Resolves the ramp release speed scale factor for a sled's speed rating.
	@param speed number -- Sled speed rating.
	@return number -- Normalized speed scale multiplier.
]=]
const function SpeedScale(speed: number): number
	return Scales[speed] or 1
end

const SledCatalog = table.freeze({
	DefaultId = DEFAULT_ID,
	Items = table.freeze(Items),
	Entries = table.freeze(Entries),
	Progression = table.freeze(Progression),
	nextOf = NextOf,
	speedScale = SpeedScale,
})

return SledCatalog
