# Client Flight Subsystem (`src/client/Objects/Flight/`)

## Classification & Domain Terminology
- **Domain:** Client Flight Physics, Camera Handoff, Input & Presentation
- **Subsystem:** `Client.Objects.Flight`
- **Architecture / Memory Model:** Frame-coupled `RunService` render-step and simulation pipeline (`GlideInput`, `GlideCameraInput`, `GlideCameraHandoff`, `CameraGround`, `PreSimulation`, `PostSimulation`) with deterministic client-side prediction and server receipt reconciliation.

## Architectural Mechanisms
- **Camera Floor Recovery (`Core/CameraGround.luau`):** Executes vertical `Workspace:Spherecast` queries from above the camera boom to keep near-plane frustums above terrain, baseplates, props, and station plates without folding the camera boom past the rider focus.
- **Asset & Launch Streaming Warmup (`Controller/FlightAssets.luau`, `FlightAssetsStationHelper.luau`, `FlightAssetsEquipmentHelper.luau`, `FlightAssetsGenerationHelper.luau`):** Preloads equipped `RideSleds`, `Gliders`, and `BoosterTemplates` inside off-screen `1×1` `ViewportFrame` `WorldModel` instances while warming station `MegaRamp1..6` CSG surfaces and calling `Player:RequestStreamAroundAsync` around the active ramp start platform and lip.
- **Server-Slide Visual Smoothing (`Controller/SlidePresentation.luau`, `SlidePresentationHelper.luau`):** Integrates real sled velocity between irregular server snapshots onto a massless `SlideDisplayPivot` weld tree without mutating the collision root, fading out smoothly across `SlideCameraZoomStart..SlideCameraZoomEnd` prior to flight ownership handoff.
- **Glide Physics, Camera Handoff & Contact Prediction (`Controller/Glide.client.luau` + `Glide*Helper.luau`):**
  - `GlideTypesHelper.luau`: Shared constants, runtime state schemas, and chase-camera math primitives.
  - `GlideInputHelper.luau`: `GlideInput` and `GlideCameraInput` render-step handlers for touch movement suppression, mouse lock, and yaw/pitch turn accumulation.
  - `GlideSlideCameraBeginHelper.luau`, `GlideSlideCameraHandoffHelper.luau` & `GlideSlideCameraHelper.luau`: Ramp slope framing, short-slope clearance probes, and scripted-to-custom camera handoff across detach.
  - `GlideCameraViewHelper.luau`: Post-camera steering view alignment and `CameraGround` render-step binding.
  - `GlideRingWatcherHelper.luau` & `GlideRingHelper.luau`: `SpawnedRings` visual watcher, `RingVesselContact` client boost/roll prediction, and `RingBoostReceipt` reconciliation with `RewardHandoff` luck bursts.
  - `GlideContactHelper.luau`: `PostSimulation` `SpringContact` upward-velocity prediction, `SpringBounce` reconciliation, and `LandingGround` touchdown arrest.
  - `GlideSessionValidationHelper.luau`, `GlideSessionHelper.luau` & `GlidePhysicsHelper.luau`: `GlideSession` constraint validation, `GlideMath` aerodynamics, banking, barrel-roll orientation alignment, and `RunTrace` telemetry.
- **Booster Input & Fuel Gauge (`Controller/BoosterInput.client.luau`, `BoosterInputHelper.luau`, `BoosterInputTouchHelper.luau`):** Binds keyboard/mouse/gamepad `ContextActionService` actions and `TouchGui.JumpButton` pass-throughs to `GlideSession.BoosterUse`, driving the analog `FuelGauge` needle and `OnboardingArrowTarget` first-boost guidance.
- **Post-Animator Procedural Poses (`Controller/PilotPose.client.luau`):** Applies procedural `Motor6D` and `AnimationConstraint` transforms on `PreSimulation` (after `PreAnimation`) for hanging glider boost lean, spinning booster fans, and overhead egg/pet carry arm rigs.
- **Companion Formation & Prop LOD (`Controller/FlightCompanion.luau`, `FlightCompanionHelper.luau`, `FlightPropDetail.client.luau`, `FlightPropDetailHelper.luau`):** Positions pet companions outside oriented vessel bounding boxes with delayed rotation and ground clearance, and fades/culls decorative parts and particle emitters on `SpawnedRings` and `SpawnedSprings` by camera distance.
- **Audio & Speed Overlay (`Controller/FlightAudio.luau`, `FlightAudioHelper.luau`, `Controller/SpeedLines.luau`):** Crossfades slow/fast wind loops, slide stretches, and startup/fuel-fitted booster SFX alongside high-speed FOV expansion and 3-frame speed-line overlays.
