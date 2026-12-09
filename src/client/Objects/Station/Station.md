# Client Station Subsystem (`src/client/Objects/Station/`)

## Classification & Domain Terminology
- **Domain:** Client World Presentation & Station Fixture Interaction
- **Subsystem:** `Client.Objects.Station`
- **Architecture / Memory Model:** Event-driven `Janitor`-scoped controllers paired with shared `Heartbeat` / `RenderStepped` observers for world buttons, private station culling, local dressing projection, and offline earnings pickup.

## Architectural Mechanisms
- **World Button Discovery & Feedback (`Main.client.luau`, `Controller/ButtonEffects.luau`, `Controller/ButtonEffectsHelper.luau`, `Controller/ButtonStepProbeHelper.luau`):**
  - `Main.client.luau` structurally binds each `RampButton`, `LipButton`, `DashButton`, `GoButton`, and `SledButton` containing a `Button` `BasePart` once per streamed `Model`, tearing down cleanly on destruction or streaming out.
  - `ButtonEffects` drives Ripple spring compression and radial widening directly from cached resting geometry (preventing drift across interrupted impulses), emits 4-color press confetti and click audio, and shares a single local `Heartbeat` ground raycast probe (`ButtonStepProbeHelper.WatchSteps`) across all station buttons for zero-latency step feedback.
- **Procedural Outlines & Surface Labels (`Controller/ButtonOutline.luau`, `Controller/ButtonLabelDisplay.luau`, `Controller/SledUpgradeDisplay.luau`):**
  - `ButtonOutline` renders cylinder ring paths and camera-tangent silhouette edges onto `Workspace.Terrain`-adorned `WireframeHandleAdornment`s within 512 studs, rebuilding rings only on transform/scale changes and tangent lines only when camera position moves.
  - `ButtonLabelDisplay` orients `SurfaceGui` anchors toward the camera (or local character root for `GoButton` orbit placement) and scales glow brightness inversely with projected viewport pixel height.
  - `SledUpgradeDisplay` normalizes, scales, and rotates 3D `RideSleds` hologram clones above `SledButton` once `FlightWarmupDescendantCount` and `StationDetailVisible` are satisfied.
- **Ownership Visibility & Local Dressing (`Controller/StationVisibility.client.luau`, `Controller/StationVisibilityHelper.luau`, `Controller/StationDressingHelper.luau`):**
  - Evaluates `RespawnLocation` and `StationOwnerUserId` to hide non-owned private fixtures (`RampButton`, `LipButton`, `DashButton`, `UpgradeSign`, `FuseMachine`, gear stands, and claim-gated `CommunityRewardChest` prompts) while keeping public floors, growing eggs, and roaming pets visible.
  - Polls local player presence inside each `PlayerPlate[1-6]` volume at 5 Hz (`0.2s`) to toggle `StationDetailVisible` and mirrors `ReplicatedStorage.StationDressing` inert clones onto the player's owned plate via `Workspace.LocalStationDressing`.
- **Offline Earnings Pickup (`Controller/OfflineEarnings.client.luau`):**
  - Projects `OfflineEarningsTemplate` at depth-scaled height (`OfflineEarningsCFrame`) once `PlayerDataReady` is true, predicts coin handoff animation via `RewardHandoff` when the character enters `OfflineEarningsBounds`, and reconciles settlement with `OfflineEarningsClaim`.
