# ApexBirds Shared Subsystem

## Classification & Domain Terminology
- **Domain:** Shared Course Wildlife & Aerial Capture (`ReplicatedStorage.Shared.Utilities.ApexBirds`)
- **Subsystem:** `ApexBirds` (`Core/ApexBirdRules.luau`, `Core/ApexBirdRoute.luau`, `Core/ApexBirdRoutes.luau`, `Core/ApexBirdAnimations.luau`)
- **Architecture / Memory Model:** Stateless route polyline interpolators, swept relative-velocity sphere intersection math, and compact JSON-decoded route/keyframe tables.

## Architectural Mechanisms
- **`ApexBirdRules`:** Defines zone populations, capture radius, rarity/mutation/weight probability distributions, and continuous quadratic swept-sphere crossing detection (`crossing`).
- **`ApexBirdRoute`:** Pre-computes cumulative polyline arc lengths (`O(log N)` binary-search position sampling) and smooth multi-span turn banking (`frame`).
- **`ApexBirdRoutes` & `ApexBirdAnimations`:** Decode static authored collision-verified flight polylines and Blender bone keyframe clips once at module load time.
