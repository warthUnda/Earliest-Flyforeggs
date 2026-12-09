# Client Eggs & Pets Subsystem (`src/client/Objects/EggsPets/`)

## Classification & Domain Terminology
- **Domain:** Client Egg Placement, Hatch Staging, Skinned Pet Animation & Station Roaming
- **Subsystem:** `Client.Objects.EggsPets`
- **Architecture / Memory Model:** Centralized `EggPetsStateHelper` state table driven by a single `EggPetVisuals` RenderStep loop (`Enum.RenderPriority.Last.Value + 2`) with pre-compiled linear `PoseFrame` tables, offscreen `ViewportFrame` GPU warmup, and `Blockcast`/OBB station obstacle navigation.

## Architectural Mechanisms
- **Egg Placement Hologram & Prompt Gating (`Controller/EggPlacement.client.luau`, `EggPlacementPreviewHelper.luau`, `EggPlacementModelHelper.luau`, `EggPlacementPromptHelper.luau`):**
  - Projects a translucent ghost clone of `CarriedEgg` onto upward-facing owned `GrowPatch` hits during `KeyboardAndMouse` carry mode, validating full-grown `EggPlacementRules` footprints against live `PlacedEggs` attributes and swapping invalid `SurfaceAppearance`s to `ReplicatedStorage.Shared.PlacementInvalidSurface`.
  - Dynamically switches `PlaceCarriedEgg` `ProximityPrompt`s between `Default` (gamepad) and `Custom`/disabled (mouse/touch) prior to enabling so keyboard fallback prompts never flash.
- **Egg Growth, Warmup Staging & Reveal Presentation (`EggPetsEggBindHelper.luau`, `EggPetsEggUpdateHelper.luau`, `EggPetsWarmupHelper.luau`, `EggPetsModeHelper.luau`, `HatchAudio.luau`, `HatchRevealEffects.luau`, `PremiumEggVisuals.luau`):**
  - Scales and rocks growing/hatching eggs per frame, throttling distant (>90 stud) eggs to 5 Hz and cloning a temporary `HatchingEgg_*` shell if the server model despawns before the reveal rig binds.
  - `EggPetsWarmupHelper` pre-clones upcoming hatch pets within a per-frame budget, compiles `KeyframeSequence` clips, preloads assets via `ContentProvider`, and renders 3 warm frames inside a `1x1` `ViewportFrame` (`HatchAssetWarmup`) before staging invisibly on the plate for hitch-free reveal playback alongside `HatchAudio` and `HatchRevealEffects`.
  - `PremiumEggVisuals` scrolls `PremiumRainbow` `Texture` offsets at 30 Hz for visible `PremiumRainbowEgg`-tagged parts within 200 studs.
- **Skinned Rig Compilation & Pose Evaluation (`EggPetsBindingHelper.luau`, `EggPetsRigHelper.luau`, `EggPetsPoseHelper.luau`, `EggPetsNameplateHelper.luau`):**
  - Compiles `ReplicatedStorage.PetAnimationSources` linear `KeyframeSequence`s asynchronously (yielding every 8 keyframes) into sorted `PoseFrame` arrays and interpolates `Bone.Transform` plus bone-attached effect `BasePart`s every active render step.
  - Evaluates four visual modes: `Hatching` (reveal bounce + quadratic Bezier torso absorption), `Returning` (inventory recall absorption), `Held` (overhead carry with dual-arm `IKControl` targets), and `Roaming` (station navigation or `FlightCompanion` wingman flight).
- **Station Roaming, Obstacle Escape & Affectionate Orbits (`EggPetsObstacleHelper.luau`, `EggPetsSteeringHelper.luau`, `EggPetsRoamHelper.luau`, `EggPetsGreetingHelper.luau`):**
  - Steps roaming decisions at 5 Hz (`0.2s`) inside `PlayerPlate` or penned `GrowPatch` bounds (`SetPenMode`), combining reciprocal neighbor separation, OBB penetration scoring, 8-direction `Blockcast` escape planning, and committed obstacle detours.
  - Periodically triggers obstruction-checked affectionate owner greetings (`Turn` -> `Surprise` -> `Approach` -> `Orbit` -> `Settle`) with local emoji speech bubbles and floating heart billboards.
- **Discovery, Culling & Weight Tooltip (`EggPets.luau`, `EggPetsDiscoveryHelper.luau`, `EggPetsRenderHelper.luau`):**
  - Discovers plates, carried egg labels, deployed pets, and highest-income flight companions every `0.25s`, frustum/distance-suspends offscreen roaming pets (`CosmeticSuspended`), and raycasts pointer/touch hover targets for the `PetWeightHover` (`WeightKg`) tooltip.
