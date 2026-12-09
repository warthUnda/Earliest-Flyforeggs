# Flight Shared Subsystem

## Classification & Domain Terminology
- **Domain:** Shared Flight Dynamics, Equipment Catalogs, Course Contact & Run Settlement (`ReplicatedStorage.Shared.Utilities.Flight`)
- **Subsystem:** `Flight` (`Core/GlideMath.luau`, `Core/GliderCatalog.luau`, `Core/SledCatalog.luau`, `Core/BoosterCatalog.luau`, `Core/LandingGround.luau`, `Core/RingChainRules.luau`, `Core/RingCrossingMath.luau`, `Core/RingRollMath.luau`, `Core/RingVesselContact.luau`, `Core/SpringContact.luau`, `Core/RunSettlement.luau`, `Core/RunTrace.luau`)
- **Architecture / Memory Model:** Stateless fixed-substep flight integrators, frozen equipment rating/pricing catalogs, swept geometric plane/slab intersection tests, reactive 2D spatial-hashed spring sensors, and bounded 8,192-slot ring-buffer diagnostics.

## Architectural Mechanisms
- **`GlideMath`:** Integrates fixed-substep (`1 / 120` s) pitch/bank/heading attitude dynamics, airspeed drag/dive relief, smooth cubic-Hermite booster spooling, spring bounce vertical blending, camera FOV scaling, and energy-conservation speed bounds from cached `SystemsConfigs.GlideTuning` constants.
- **`GliderCatalog`, `SledCatalog` & `BoosterCatalog`:** Bind immutable equipment definitions and shop ratings to `SystemsConfigs.Economy.Prices`, pre-computing glider physics stats across all index-trail bonus tiers, sorted sled speed-scale progressions, and booster fuel/thrust curves at load time.
- **`LandingGround`:** Evaluates R6/R15 standing height, body-only normal clearance, and slope-aware ground raycast probes that automatically exclude physical `SpawnedRings` geometry from hiding real terrain beneath rings.
- **`RingChainRules`, `RingCrossingMath`, `RingVesselContact` & `RingRollMath`:** Govern course zone lucky-ring windows, swept point-in-slab crossing, multi-part 2D convex-hull plane-disk intersection for wide glider wings, and phase-preserving barrel-roll easing queues.
- **`SpringContact`:** Maintains a `CollectionService`-driven `128`-stud 2D spatial hash over `AvailableFlightSpring` sensors for fast swept segment-OBB bounce detection.
- **`RunSettlement` & `RunTrace`:** Validate end-of-run metrics, bound compounding coin payouts against linear time/progress caps, compute luck gains and personal bests, and record JSON-serializable flight telemetry in a bounded circular buffer.
