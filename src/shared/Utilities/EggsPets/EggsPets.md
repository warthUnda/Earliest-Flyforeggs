# EggsPets Shared Subsystem

## Classification & Domain Terminology
- **Domain:** Shared Egg Incubation, Species Pools, Trait Correlations, Fusion & Mutation Finishes (`ReplicatedStorage.Shared.Utilities.EggsPets`)
- **Subsystem:** `EggsPets`
  - `info/`: `init.luau`, `Configs.luau`, `Pools.luau`, `EggPetCatalog.luau`, `EggPetPools.luau`, `EggOddsDisclosure.luau`
  - `InputEntry/`: `init.luau`, `Events.luau`, `PlacementValidator.luau`, `PlacementPipeline.luau`, `EggPetTraitValidator.luau`, `EggPetValidationHelper.luau`
  - `Rewards/`: `EggPetIncomeHelper.luau`, `EggPetRollHelper.luau`
  - `Changer/`: `EggPetMigrateHelper.luau`, `FusionRules.luau`, `PetTraitFinishHelper.luau`
- **Architecture / Memory Model:** Direct domain subfolders (`info`, `InputEntry`, `Rewards`, `Changer`) with event-driven placement validation/math/effects, copy-on-write save validators/migrators, and shared mutation finish helpers (client-side rainbow animation & 2D/3D visuals live in `src/client/Objects/EggsPets/Controller/PetTraitVisuals.luau`).

## Architectural Mechanisms
- **`info/`:** `Configs` defines rarities, reward origins, odds, timers, mutations, weight tiers, and pen capacities; `EggPetPools` builds `PremiumPools`/`PetZones` and aggregates all info/catalog data; `init.luau` exposes getter functions; `EggOddsDisclosure` formats regulatory probability disclosures (`premium`, `hatch`, `fusion`).
- **`InputEntry/`:** Event-driven input-entry pipeline (`PlacementRequested` -> `PlacementValidator` pose/footprint/overlap & permission check -> `PlacementValidated` or `PlacementRejected` -> `PlacementMathResolved` -> `PlacementEffectsTriggered`), alongside schema & trait-correlation validators (`EggPetTraitValidator`, `EggPetValidationHelper`).
- **`Rewards/`:** Incubation timing, income/sale/zone/pen queries (`EggPetIncomeHelper`) and diminishing-returns luck, species, mutation, and weight-tier rolls (`EggPetRollHelper`).
- **`Changer/`:** State-changing pet/egg transformations: atomic legacy migration, apex egg placement, and hatching (`EggPetMigrateHelper`), 3-of-a-kind species fusion/evolution (`FusionRules`), and 3D pet/egg mutation finish application/restoration (`PetTraitFinishHelper`).
