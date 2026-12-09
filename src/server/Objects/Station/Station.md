# Station System (`src/server/Objects/Station/`)

## Classification & Domain Terminology
- **Domain:** Server Gameplay Infrastructure & Base Ownership
- **Subsystem:** Station Berths, Mega-Ramp Morphing, Vehicle Spawning & Base Fixtures
- **Architecture / Memory Model:** Immutable `Charm` atoms for berth occupancy, stage names, and dash upgrade counts; decomposed stateless `Core/` geometry/rule modules paired with `<= 250`-line `Controller/` orchestrators and sibling `*Helper.luau` modules.

## Architectural Mechanisms
- **Pure Berth Assignment (`Core/BerthRules.luau`, `Controller/Berths.luau`):**
  - Six numbered station plates (`PlayerPlate1..6`) and paired ramps (`MegaRamp1..6`) are aligned to canonical Berth 1 layout (`Core/StationLayout.luau`), enclosed in invisible collision fences (`Core/PlateFence.luau`), and assigned atomically via lowest-free berth lookup.
  - All button interactions (`Controller/StationButtons.luau`) combine ClickDetectors, ProximityPrompts, and a single batched 10 Hz downward ground raycast per player rather than per-limb `.Touched` listeners.
- **Station Visiting & Collision Isolation (`Controller/Stations.luau`, `Controller/StationsCollisionHelper.luau`, `Controller/StationsLifecycleHelper.luau`):**
  - Per-berth collision groups (`StationProps1..6`, `StationCharacter1..6`, `PetStationBoundary`) isolate owner-only buttons and pet roam exclusions while keeping `GoButton` public for base visitors.
  - Teleporter visits validate proximity, lock state, and `IsFriendsWithAsync` permissions, ejecting unauthorized visitors back to their home berth on lock or owner departure.
- **Composable Three-Track Mega-Ramp Upgrades:**
  - **Height (`Controller/RampStages.luau`, `RampStagesLadderHelper.luau`, `RampStagesMorphHelper.luau`):** Strips `ProceduralModel` generators, substitutes CSG union geometry in place (`SubstituteGeometry`) to preserve mobile mesh residency, defers collider activation in 24-part Heartbeat chunks, and animates parts upward via height-staggered `Ripple` wave springs.
  - **Length (`Core/LipMath.luau`, `Controller/LipStages.luau`, `LipStagesColliderHelper.luau`, `LipStagesAnimationHelper.luau`):** Stretches lip Z-length across 12 rungs (`+6` studs/rung) relative to the authored stage snapshot, applies quadratic exit-ray tip lift to preserve takeoff chord angle, and blends additively when pressed mid-height-morph.
  - **Boost & Exit Rings (`Controller/DashPanels.luau`, `DashPanelsGeometryHelper.luau`, `Controller/RampExitRings.luau`, `RampExitRingsGeometryHelper.luau`):** Tracks 6 dash upgrades (3 ghosted ramp dash panels rising on springs, followed by 3 outgoing lip exit rings aligned to the distal collider tangent).
- **Sled Spawning & Base Progression (`Controller/Sleds.luau`, `SledsVisualHelper.luau`, `SledUpgrades.luau`, `PenUpgrades.luau`, `CommunityReward.luau`, `OfflineEarnings.luau`, `Onboarding.luau`):**
  - Clones physics sled roots from `OldSled`, welds catalog `RideSleds` visual models with computed `SlideCameraLift` and `RiderFrame` attributes, and coordinates persisted station restoration on player join.
