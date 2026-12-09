# Server EggsPets Subsystem

## Classification & Domain Terminology
- **Domain:** Server World Nests, Egg Capture, Station Egg Planting, Pet Inventory & Apex Wildlife (`ServerScriptService.Server.Objects.EggsPets`)
- **Subsystem:** `EggsPets`
  - `Controller/`: `DeliveryState.luau`, `EggPets.luau`, `EggPetsInventoryHelper.luau`, `EggPetsPlacementHelper.luau`, `EggPetsWatcherHelper.luau`, `NestCapture.luau`, `SpawnerUser.luau`, `ApexBirds/init.luau`
  - `Controller/SpawnerService/`: `init.luau`, `NestSpawns.luau`, `NestSpawnsPoolHelper.luau`, `NestSpawnsModelHelper.luau`, `EggPetsAssetHelper.luau`, `EggPetsCreationHelper.luau`, `EggPetsRecordHelper.luau`
  - `Controller/Capturing/`: `init.luau`, `AnimationApplier.luau`, `NestCaptureCarryHelper.luau`, `NestCaptureMotionHelper.luau`, `NestCaptureSequenceHelper.luau`, `NestCaptureWalkHelper.luau`, `NestCaptureWatcherHelper.luau`
  - `Controller/Rewards/`: `EggPetsRewardHelper.luau`, `EggPetsDeliveryHelper.luau`, `EggPetsProjectionHelper.luau`, `FuseMachine.luau`
- **Architecture / Memory Model:** Event-driven Charm state atoms, Janitor-managed lifecycles, cycle-free `DeliveryState` dependency injection, loosely coupled `SpawnerService` + `SpawnerUser`, and dedicated `ApexBirds/`, `Capturing/`, and `Rewards/` modules.

## Architectural Mechanisms
- **`SpawnerService` & `SpawnerUser`:** `SpawnerService/init.luau` provides a decoupled egg-spawning facade (`StartWorldSpawns`, `EnsureStarterNest`, `RollEggTraits`, `ApplyRarityVisuals`, `BuildEggModel`, `CreateEggRecord`, `CanPlaceEgg`, `PlaceWorldEgg`, `PlaceSavedEgg`, `ProjectEggModel`); `SpawnerUser.luau` runs it from `Main.server.luau` with injectable service binding (`BindService`).
- **`ApexBirds/init.luau`:** Self-contained zone Apex bird controller exposing `CheckRangeAndApply()` to detect gliding players within capture range and apply unobstructed egg steals, respawns, and notices.
- **`Capturing/` (`init`, `AnimationApplier`, `NestCapture*Helper`):** Activates the full capture chain (`Capturing.ActivateSequence`), drives server-owned approach walks, water-walk support, step-up jumps, IK carry arms & cheer animations via `AnimationApplier`, and Cover/Teleport/Reveal station returns.
- **`Rewards/` (`EggPetsRewardHelper`, `EggPetsDeliveryHelper`, `EggPetsProjectionHelper`, `FuseMachine`):** Handles egg hatching into new pets and species discovery, maturity timers, Instant Growth and Growth Pass retiming, Premium/Rainbow & Apex egg claims, and 3-pet Fusion machine rewards.
- **`DeliveryState`, `EggPets` & `NestCapture`:** Decoupled orchestrators coordinating inventory actions, station pet placement, and player lifecycle watchers.
