# UI Shared Subsystem

## Classification & Domain Terminology
- **Domain:** Shared HUD Formatting Math, Rarity Typography, Rustic Art Catalogs & Reward Fly-In Orchestration (`ReplicatedStorage.Shared.Utilities.UI`)
- **Subsystem:** `UI` (`Core/UiMath.luau`, `Core/PetLabelStyle.luau`, `Core/RusticAssets.luau`, `Core/RusticGearAssets.luau`, `Core/RusticPetAssets.luau`, `Core/RewardHandoffHelper.luau`, `Controller/RewardHandoff.luau`)
- **Architecture / Memory Model:** Pure countdown/progress formatters, frozen `rbxassetid://` art registries decomposed across gear/HUD and species tables, standardized `BuilderSans` `UIStroke`/`UIGradient` stylers, and `Janitor`+`Ripple` spring-animated HUD credit handoff.

## Architectural Mechanisms
- **`UiMath`:** Computes NaN/infinity-safe course completion fractions, ceiled countdown seconds, `H:MM:SS` / `M:SS` egg timers, and timed boost minute-tick wakeups.
- **`PetLabelStyle`:** Applies extra-bold `BuilderSans` typography with contextual 2px black strokes, rarity/mutation `UIGradient` sequences, and world-space `EggRarityLabel` / Mythic `RarityGlow` billboards.
- **`RusticAssets` (Facade merging `RusticGearAssets` + `RusticPetAssets`):** Centralizes frozen `rbxassetid://` texture IDs and preview crop `Rect` bounds for HUD chrome, buttons, fuel gauges, rarity cards, 25 gear items, and 36 pet species within `<= 250` non-comment lines per module.
- **`RewardHandoff` & `RewardHandoffHelper`:** Decode replicated `UiWallet` JSON snapshots on `LocalPlayer`, withhold unsettled reward deltas until flying HUD badge clones (`Ripple` spring bounce + `Quint` travel curve) overlap their target trackers, and guarantee credit reconciliation on early `Janitor` teardown.
