# Flight System (`src/server/Objects/Flight/`)

## Classification & Domain Terminology
- **Domain:** Server Vehicle Simulation, Anti-Cheat Flight Envelope & Course Prop Streaming
- **Subsystem:** Sled Slide Physics, Lip Release Payoffs, Glide Sessions, Equipment Mounting & Course Springs/Rings
- **Architecture / Memory Model:** Decoupled `Charm` atoms (`RideStoreHelper.luau`) and `RideState.luau` service registry eliminating circular requires; modular `<= 250`-line `Core/` pure math and `Controller/` state machines with sibling `*Helper.luau` decomposition.

## Architectural Mechanisms
- **Decoupled Ride State Registry (`Controller/RideState.luau`):**
  - Bound once by `Ride.luau` at module load so `Station/Controller/Stations`, `EggsPets/Controller/EggPets`, and `EggsPets/Controller/ApexBirds` query `phaseOf`, `flightOf`, and `cancel` with zero circular `require` chains.
- **Berth-Aware Sled Slide & Takeoff Pipeline (`Controller/Ride.luau` + `Ride*Helper.luau`):**
  - **Boarding & Welding (`RideBoardingHelper.luau`, `RideStudioHooksHelper.luau`, `RideAttachmentHelper.luau`):** Queues `GoButton` reservations across active ramp morphs, ghosts rider parts into a massless non-collidable `SledRider` group so the sled (`RootPriority = 1`) retains low center of mass, and poses R6/R15 joints + grip/foot `IKControl`s (`Controller/PilotPose.luau`, `Controller/PilotPoseIkHelper.luau`).
  - **Attitude Rail & Fast-Sled Plane Guide (`RideContactHelper.luau`, `RideFastGuideInitHelper.luau`, `RideFastGuideQueryHelper.luau`, `RideFastGuideStepHelper.luau`, `RideFastGuideTraceHelper.luau`, `RideHeadingHelper.luau`):** Standard sleds track runner raycast chords with torque-capped `AlignOrientation` and `SlideDownforce`; `speedScale > 1` sleds run a curvature-forecasting `PreSimulation` `Plane` `LinearVelocity` backed by runner `Spherecast`s and full-hull `Blockcast` clearance envelopes.
  - **Pre-Lip Gates, Dash Boosts & Release (`RideCalibrationHelper.luau`, `RideTakeoffBoostHelper.luau`, `RideExitRingsHelper.luau`, `RideReleaseHelper.luau`, `Core/BoosterMath.luau`, `Core/RampReleaseReward.luau`):** Solves backward-chained kinetic energy needs across 5 takeoff windows, evaluates swept XZ crossings on `Dash Panel1` and outgoing exit rings, awards calibrated release momentum after native lip clearance, and detaches into client-simulated flight after `RELEASE_DELAY = 0.5s`.
  - **Landing & UI Projection (`RideLandingHelper.luau`, `Controller/UiRunProjection.server.luau`):** Combines course-end clamping, separation-armed `.Touched` events, and swept `LandingGround.contact` checks to settle run telemetry, trigger `ApexBirds.checkNow()`, and hand off to `NestCapture`.
- **Authoritative Glide Envelope & Equipment (`Core/FlightEnvelope.luau`, `Controller/GlideSession.luau` + `GlideSession*Helper.luau`, `Gliders.luau`, `Boosters.luau`, `*Equipment.luau`):**
  - Tracks mechanical ceiling + airspeed bounds, booster fuel consumption/spooling, barrel-roll queues, and anti-hover motion windows while publishing `GlideSession` constraints (`LinearVelocity`, `AlignOrientation`) and remotes under `HumanoidRootPart`.
- **Stratified Course Props & Streaming (`Core/SpawnOccupancy.luau`, `SpawnDistribution.luau`, `SpringSpawnMath.luau`, `RingSpawnMath.luau`, `MountainSpawnClearance.luau`, `FlightPropVisibility.luau`, `Controller/SpringPlatforms.luau`, `Controller/RingPlatforms.luau`, `FlightStreaming.luau`, `DistantScenery.luau`):**
  - Distributes minimum-spaced bounce springs and 24-segment hollow boost rings (including 3-ring Zone 2–4 luck chains verified via corridor box/spherecasts), synchronizing `PersistentPerPlayer` streaming membership and 2.4s lookahead `ReplicationFocus` markers.
