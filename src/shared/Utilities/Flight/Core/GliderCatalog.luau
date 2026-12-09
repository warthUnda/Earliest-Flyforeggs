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
const GLIDER_PRICES = SystemsConfigs.Economy.Prices.gliders
const DEFAULT_ID = "kite"
const RATING_NAMES = table.freeze({ "ManeuverControl", "Flight", "Speed" })

export type Stats = {
	Gravity: number,
	SinkMultiplier: number,
	SpeedBleed: number,
	PitchRate: number,
	RollAcceleration: number,
	MaxRollRate: number,
	YawAcceleration: number,
	MaxTurnRate: number,
	SustainableTurnRate: number,
	CornerSpeed: number,
	TurnDrag: number,
	Stability: number,
}

export type Ratings = {
	ManeuverControl: number,
	Flight: number,
	Speed: number,
}

export type Item = {
	Id: string,
	Name: string,
	Group: "RegGliders" | "UpGliders",
	Cost: number?,
	Ratings: Ratings,
}

-- Tables --
const BaselineRatings: Ratings = table.freeze({
	ManeuverControl = 20,
	Flight = 10,
	Speed = 15,
})

const IndexTrailBonuses = table.freeze({ 0.25, 0.5, 0.75, 1 })

const Items: { Item } = {
	{
		Id = "OldGlider",
		Name = "Old Glider",
		Group = "RegGliders",
		Ratings = { ManeuverControl = 15, Flight = 14, Speed = 9 },
	},
	{
		Id = "HighTechGlider",
		Name = "High Tech Glider",
		Group = "RegGliders",
		Ratings = { ManeuverControl = 25, Flight = 22, Speed = 22 },
	},
	{
		Id = "Paratrike",
		Name = "Paratrike",
		Group = "RegGliders",
		Ratings = { ManeuverControl = 30, Flight = 24, Speed = 27 },
	},
	{
		Id = "Wings",
		Name = "Wings",
		Group = "RegGliders",
		Ratings = { ManeuverControl = 50, Flight = 34, Speed = 34 },
	},
	{
		Id = "SailPlane",
		Name = "Sail Plane",
		Group = "RegGliders",
		Ratings = { ManeuverControl = 40, Flight = 25, Speed = 28 },
	},
	{
		Id = "ProGlider",
		Name = "Pro Glider",
		Group = "RegGliders",
		Ratings = { ManeuverControl = 25, Flight = 14, Speed = 18 },
	},
	{
		Id = "kite",
		Name = "Kite",
		Group = "RegGliders",
		Ratings = { ManeuverControl = 10, Flight = 9, Speed = 5 },
	},
	{
		Id = "Balloon",
		Name = "Balloon",
		Group = "UpGliders",
		Ratings = { ManeuverControl = 5, Flight = 23, Speed = 9 },
	},
	{
		Id = "Umbrella",
		Name = "Umbrella",
		Group = "UpGliders",
		Ratings = { ManeuverControl = 10, Flight = 27, Speed = 9 },
	},
	{
		Id = "Parachute",
		Name = "Parachute",
		Group = "UpGliders",
		Ratings = { ManeuverControl = 15, Flight = 30, Speed = 17 },
	},
	{
		Id = "HotAirBalloon",
		Name = "Hot Air Balloon",
		Group = "UpGliders",
		Ratings = { ManeuverControl = 15, Flight = 37, Speed = 21 },
	},
	{
		Id = "Zeppelin",
		Name = "Zeppelin",
		Group = "UpGliders",
		Ratings = { ManeuverControl = 50, Flight = 39, Speed = 24 },
	},
	{
		Id = "CeilingFan",
		Name = "Ceiling Fan",
		Group = "UpGliders",
		Ratings = { ManeuverControl = 25, Flight = 18, Speed = 20 },
	},
}

const Entries = {} :: { [string]: Stats }
const TrailEntries = {} :: { [number]: { [string]: Stats } }

-- Functions --

-- ============================================================================
-- 1. RATING RESOLUTION & CATALOG INDEXING
-- ============================================================================

--[=[
	Converts discrete 1..50 glider shop ratings into physical flight dynamics parameters.
	@param ratings Ratings -- Shop rating triple (ManeuverControl, Flight, Speed).
	@param ratingMultiplier number? -- Optional index-trail rating multiplier (defaults to 1).
	@return Stats -- Frozen flight physics stats table.
]=]
const function ResolveRatings(ratings: Ratings, ratingMultiplier: number?): Stats
	const RawRatings = ratings :: { [string]: any }
	for _, Name: string in ipairs(RATING_NAMES) do
		const Value = RawRatings[Name]
		assert(
			type(Value) == "number" and Value >= 1 and Value <= 50 and Value % 1 == 0,
			`Expected {Name} rating from 1 to 50`
		)
	end

	const Multiplier = ratingMultiplier or 1
	const Response = math.sqrt((ratings.ManeuverControl * Multiplier) / BaselineRatings.ManeuverControl)
	return table.freeze({
		Gravity = 1,
		SinkMultiplier = BaselineRatings.Flight / (ratings.Flight * Multiplier * 1.25),
		SpeedBleed = BaselineRatings.Speed / (ratings.Speed * Multiplier),
		PitchRate = math.rad(220),
		RollAcceleration = math.rad(1200) * Response,
		MaxRollRate = math.rad(220) * Response,
		YawAcceleration = math.rad(400) * Response,
		MaxTurnRate = math.rad(75) * Response,
		SustainableTurnRate = math.rad(50) * Response,
		CornerSpeed = 260,
		TurnDrag = 0.055 / Response,
		Stability = 1,
	})
end

for Zone: number in ipairs(IndexTrailBonuses) do
	TrailEntries[Zone] = {}
end

const RawPrices = GLIDER_PRICES :: { [string]: number? }
for _, EntryItem: Item in ipairs(Items) do
	EntryItem.Cost = RawPrices[EntryItem.Id]
	Entries[EntryItem.Id] = ResolveRatings(EntryItem.Ratings)
	for Zone: number, Bonus: number in ipairs(IndexTrailBonuses) do
		TrailEntries[Zone][EntryItem.Id] = ResolveRatings(EntryItem.Ratings, 1 + Bonus / 3)
	end
	table.freeze(EntryItem.Ratings)
	table.freeze(EntryItem)
end

for _, BoostedMap: { [string]: Stats } in pairs(TrailEntries) do
	table.freeze(BoostedMap)
end
table.freeze(TrailEntries)

--[=[
	Looks up resolved flight stats for a glider ID and optional index trail tier.
	@param id string -- Canonical glider identifier.
	@param trail number? -- Optional unlocked index trail tier (1..4).
	@return Stats? -- Resolved stats if the glider ID exists.
]=]
const function StatsFor(id: string, trail: number?): Stats?
	const TargetMap = TrailEntries[trail or 0] or Entries
	return TargetMap[id]
end

const GliderCatalog = table.freeze({
	DefaultId = DEFAULT_ID,
	BaselineRatings = BaselineRatings,
	resolveRatings = ResolveRatings,
	IndexTrailBonuses = IndexTrailBonuses,
	statsFor = StatsFor,
	Items = table.freeze(Items),
	Entries = table.freeze(Entries),
})

return GliderCatalog
