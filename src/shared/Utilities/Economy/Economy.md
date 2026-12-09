# Economy Shared Subsystem

## Classification & Domain Terminology
- **Domain:** Shared Progression Pricing, Gear Ownership, Monetization Ledgers, Onboarding & Analytics (`ReplicatedStorage.Shared.Utilities.Economy`)
- **Subsystem:** `Economy` (`Core/NumberFormat.luau`, `Core/UpgradeEconomy.luau`, `Core/GearRules.luau`, `Core/DailyRewardRules.luau`, `Core/CommerceRules.luau`, `Core/OnboardingRules.luau`, `Core/ProgressAnalyticsRules.luau`, `Core/PlayerSettingsRules.luau`)
- **Architecture / Memory Model:** Pure deterministic validators, profile schema reconcilers, tutorial-aware price resolvers backed by `SystemsConfigs.Economy` and `SystemsConfigs.Monetization`, and zero-yield transaction mutators.

## Architectural Mechanisms
- **`NumberFormat`:** Formats sub-10,000 numbers with comma grouping and large balances (`>= 10,000`) with trimmed decimal suffixes (`K` through `Dc`).
- **`UpgradeEconomy` & `GearRules`:** Resolve station track prices (`sled`, `height`, `length`, `dash`, `pen`) and tiered glider/booster catalogs from `SystemsConfigs.Economy.Prices`, applying `$1` tutorial overrides during active onboarding purchase stages.
- **`DailyRewardRules`:** Evaluates 7-day cyclic login reward eligibility on UTC day boundaries and computes 2x timed earnings boost overlap durations.
- **`CommerceRules`:** Validates entitlements, paid vs. earned premium egg pools, instant-growth / Grow-All credits (delegating batch maturation to `EggPetRules.hatchAll`), and atomic gift intent/receipt/forwarding ledgers against `SystemsConfigs.Monetization`.
- **`OnboardingRules` & `ProgressAnalyticsRules`:** Define the 21-step first-session onboarding state machine, pad visibility/shop gating rules, and 24-event funnel milestone telemetry validators.
- **`PlayerSettingsRules`:** Validates and reconciles persisted audio volume `[0, 1]` and pet visibility boolean preferences against `SystemsConfigs.PlayerSettings.Defaults`.
