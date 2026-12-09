--!strict
--!native
--!optimize 2

-- Libraries --
const DefaultSpawnerService = require(script.Parent:WaitForChild("SpawnerService"))

-- Configs --
type SpawnerApi = DefaultSpawnerService.ServiceApi
type EggRarity = DefaultSpawnerService.EggRarity
type Egg = DefaultSpawnerService.Egg
type RolledEggTraits = DefaultSpawnerService.RolledEggTraits

-- Variables --
local BoundService: SpawnerApi = DefaultSpawnerService :: any
local Started = false :: boolean

-- Tables --
const SpawnerUser = {}

-- Functions --

-- ============================================================================
-- 1. LOOSELY COUPLED SPAWNER RUNNER
-- ============================================================================

--[=[
	Optionally injects a custom `SpawnerService`-compatible implementation for loose coupling or testing.
	@param service SpawnerApi -- Custom spawner service implementation.
]=]
function SpawnerUser.BindService(service: SpawnerApi)
	BoundService = service
end

--[=[
	Starts world egg and nest spawning through the bound `SpawnerService`.
]=]
function SpawnerUser.Start()
	if Started then
		return
	end
	Started = true
	BoundService.StartWorldSpawns()
end

--[=[
	Spawns and applies rarity/mutation visuals to a configured egg model via the bound `SpawnerService`.
	@param eggRecord Egg -- Egg data record describing zone, rarity, and mutation.
	@return Model -- Built egg model with visuals applied.
]=]
function SpawnerUser.SpawnEggModel(eggRecord: Egg): Model
	const Model = BoundService.BuildEggModel(eggRecord)
	if not eggRecord.premium then
		BoundService.ApplyRarityVisuals(Model, eggRecord.mutation)
	end
	return Model
end

--[=[
	Rolls rarity-backed mutation and weight traits through the bound `SpawnerService`.
	@param rarity EggRarity -- Egg rarity tier.
	@param rng Random? -- Optional RNG instance.
	@return RolledEggTraits -- Rolled egg trait bundle.
]=]
function SpawnerUser.RollEgg(rarity: EggRarity, rng: Random?): RolledEggTraits
	return BoundService.RollEggTraits(rarity, rng)
end

return table.freeze(SpawnerUser)
