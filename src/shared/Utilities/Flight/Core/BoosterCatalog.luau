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
const BOOSTER_PRICES = SystemsConfigs.Economy.Prices.boosters
const MAX_BOOST_SPEED = 680

export type Ratings = {
	Fuel: number,
	Speed: number,
}

export type Item = {
	Id: string,
	Name: string,
	Group: "Regular" | "Oneshot",
	GaugeStyle: "Rustic" | "Modern" | "Futuristic",
	Cost: number?,
	Ratings: Ratings,
}

export type Entry = Item & {
	FuelSeconds: number,
	BoostSpeed: number,
}

-- Tables --
const Items: { Item } = {
	{
		Id = "WaterJetpack",
		GaugeStyle = "Rustic",
		Name = "Water Jetpack",
		Group = "Regular",
		Ratings = { Fuel = 2, Speed = 1 },
	},
	{
		Id = "ClockworkJetpack",
		GaugeStyle = "Rustic",
		Name = "Clockwork Jetpack",
		Group = "Regular",
		Ratings = { Fuel = 2, Speed = 2 },
	},
	{
		Id = "Jetpack",
		GaugeStyle = "Modern",
		Name = "Jetpack",
		Group = "Regular",
		Ratings = { Fuel = 3, Speed = 3 },
	},
	{
		Id = "Model",
		GaugeStyle = "Modern",
		Name = "Jet Engine",
		Group = "Regular",
		Ratings = { Fuel = 4, Speed = 5 },
	},
	{
		Id = "NuclearJetpack",
		GaugeStyle = "Futuristic",
		Name = "Nuclear Jetpack",
		Group = "Regular",
		Ratings = { Fuel = 6, Speed = 6 },
	},
	{
		Id = "AlienPropulsor",
		GaugeStyle = "Futuristic",
		Name = "Alien Propulsor",
		Group = "Regular",
		Ratings = { Fuel = 8, Speed = 7 },
	},
	{
		Id = "Oxygen Tank (VEX)",
		GaugeStyle = "Rustic",
		Name = "Oxygen Tank",
		Group = "Oneshot",
		Ratings = { Fuel = 1, Speed = 2 },
	},
	{
		Id = "ExtinguisherJetpack",
		GaugeStyle = "Rustic",
		Name = "Extinguisher Jetpack",
		Group = "Oneshot",
		Ratings = { Fuel = 1, Speed = 4 },
	},
	{
		Id = "Firework",
		GaugeStyle = "Modern",
		Name = "Firework",
		Group = "Oneshot",
		Ratings = { Fuel = 1, Speed = 5 },
	},
	{
		Id = "ToyRocket",
		GaugeStyle = "Modern",
		Name = "Toy Rocket",
		Group = "Oneshot",
		Ratings = { Fuel = 2, Speed = 6 },
	},
	{
		Id = "Missile",
		GaugeStyle = "Futuristic",
		Name = "Missile",
		Group = "Oneshot",
		Ratings = { Fuel = 3, Speed = 7 },
	},
	{
		Id = "SpaceshipBooster",
		GaugeStyle = "Futuristic",
		Name = "Spaceship Booster",
		Group = "Oneshot",
		Ratings = { Fuel = 5, Speed = 8 },
	},
}

const Entries = {} :: { [string]: Entry }
const RawPrices = BOOSTER_PRICES :: { [string]: number? }

for _, EntryItem: Item in ipairs(Items) do
	EntryItem.Cost = RawPrices[EntryItem.Id]
	table.freeze(EntryItem.Ratings)
	Entries[EntryItem.Id] = table.freeze({
		Id = EntryItem.Id,
		Name = EntryItem.Name,
		Cost = EntryItem.Cost,
		Group = EntryItem.Group,
		GaugeStyle = EntryItem.GaugeStyle,
		Ratings = EntryItem.Ratings,
		FuelSeconds = EntryItem.Ratings.Fuel * 2,
		BoostSpeed = 142.5 + (EntryItem.Ratings.Speed - 1) * 537.5 / 7,
	})
	table.freeze(EntryItem)
end

const BoosterCatalog = table.freeze({
	MaxBoostSpeed = MAX_BOOST_SPEED,
	Items = table.freeze(Items),
	Entries = table.freeze(Entries),
})

return BoosterCatalog
