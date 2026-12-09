# GUI Systems (`src/gui/`)

## Classification & Domain Terminology
- **Domain:** Client Presentation, Responsive HUDs, Modal Orchestration, & World-Adorned UI
- **Subsystem:** `StarterGui.GuiScripts` (`ScreenGui` container with `ResetOnSpawn = false`)
- **Architecture / Memory Model:** Reactive `Charm` state atoms paired with `Janitor`-scoped instance/event lifecycles, zero-flicker clone preloading (`UiAssets`), and modular `<= 250`-line `*Helper.luau` decomposition under `src/gui/Objects/`.

## Architectural Mechanisms
- **Bootstrap & Modal Gating (`UiBootstrap.client.luau` + `UiBootstrapHelper.luau`):**
  - Mounts artwork/font preloading (`UiAssets`), clones `WeaponsGui` into `GearShopGui`, gates station-only `ScreenGui`s on `UiAtStation` (explicitly excluding `GuiScripts` itself so root `LocalScript`s remain live), and wires `GameUi`, `UtilityUi`, `PlayerSettings`, `RobuxShop`, `InstantGrowth`, `PetIndex`, `RunResults`, `RusticInteraction`, `Music`, and `PremiumEggVisuals`.
- **Gamepad Cursor & Movement Arbitration (`ControllerUi.client.luau` + `ControllerUiHelper.luau`):**
  - Tracks active modal `ScreenGui`s by `DisplayOrder` and open sequence, toggles `ProximityPromptService.Enabled`, suspends character `PlayerModule` controls during loading or `StationBrowserGui` camera tours, and routes `ButtonSelect` / `ButtonB` (`ControllerBack` `BindableEvent`s).
- **Navigation, Equipment & Flight HUDs (`GameUi.luau` + `GameUi*Helper.luau`):**
  - Renders the responsive `GameUiNavigation` sidebar, desktop/mobile `WeaponsGui` and `GearShopGui` glider/booster/sled catalogs with live `RewardHandoff` cash readouts and rating bars, `DistanceBarGui` landing progress tweens, and `BoostGui` expiry timers.
- **Station & Pet Management (`StationOverview.client.luau`, `PetInventory.client.luau`, `FuseMachine.client.luau`, `PenUpgradeSign.client.luau`):**
  - `StationOverview` drives the slide-out active Pets / growing Eggs drawer (`Grow All` / `Equip Best`) and bottom-left `CashTracker` / `LuckTracker` currency counters.
  - `PetInventory` manages the 9-slot bottom hotbar (`RainbowEgg` claim slot + lazy-mounted `ViewportFrame` 3D pet rigs) and raycast world placement.
  - `FuseMachine` drives both 3-pet fusion (with `FusionRules` / `EggOddsDisclosure` panels and world hold-prompt `BillboardGui`s) and inactive pet selling.
  - `PenUpgradeSign` clones world `UpgradeSign` `SurfaceGui`s into `PlayerGui` for interactive pen capacity upgrades and `PetsPenned` roam/lock toggling.
- **Onboarding, Base Visiting & Monetization (`Onboarding.client.luau`, `StationBrowser.client.luau`, `RobuxShop.luau`, `InstantGrowth.luau`, `UtilityUi.luau`, `PlayerSettings.luau`, `RunResults.luau`):**
  - `Onboarding` + `OnboardingSpotlight` coordinate neon 3D chevron trails, private starter-nest rings, offscreen/control arrows, and multi-rect screen dimming.
  - `StationBrowser` scriptably tweens the camera across `PlayerPlate1..6` bases and queues coalesced Apex Bird announcements.
  - `RobuxShop` & `InstantGrowth` read `SystemsConfigs.Monetization` for Rainbow Egg hero showcases, passes, cash packs, player-to-player gifting, and placed-egg hold-to-grow world prompts.
  - `RunResults` + `LandingConfetti` present post-glide stat records, 3D paper confetti bursts, and `RewardHandoff` coin/luck animations.
  - `UtilityUi` & `PlayerSettings` manage `DailyRewardsGui`, `CodeGui`, `GenericPopupGui`, `SoundGroup` mixer routing (`PlayerSettingsMusic` / `PlayerSettingsSFX`), and local pet visibility filtering.
