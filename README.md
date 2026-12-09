# Glide For Eggs

## Overview
- **Target Platform:** Roblox / Luau Native Compilation (`--!strict`, `--!native`, `--!optimize 2`)
- **Project Mapping (`default.project.json`):**
  - `ReplicatedFirst` -> [`src/replicatedFirst`](file:///C:/Users/Startklar/Documents/Development/Roblox/Ball/src/replicatedFirst)
  - `ReplicatedStorage.Shared` -> [`src/shared`](file:///C:/Users/Startklar/Documents/Development/Roblox/Ball/src/shared)
  - `ServerScriptService.Server` -> [`src/server`](file:///C:/Users/Startklar/Documents/Development/Roblox/Ball/src/server)
  - `StarterPlayer.StarterPlayerScripts.Client` -> [`src/client`](file:///C:/Users/Startklar/Documents/Development/Roblox/Ball/src/client)
  - `StarterPlayer.StarterCharacterScripts.Character` -> [`src/character`](file:///C:/Users/Startklar/Documents/Development/Roblox/Ball/src/character)
  - `StarterGui.GuiScripts` -> [`src/gui`](file:///C:/Users/Startklar/Documents/Development/Roblox/Ball/src/gui)

---

## System & SubSystem Directory

### Shared Layer (`src/shared/`)
| Domain | Documentation / Entry | Highlights |
| :--- | :--- | :--- |
| **Centralized Configs** | [`SystemsConfigs.luau`](file:///C:/Users/Startklar/Documents/Development/Roblox/Ball/src/shared/SystemsConfigs.luau) | Re-exports frozen tuning configs from `src/shared/Configs/` (`CourseLayoutConfig`, `EconomyConfig`, `GlideTuningConfig`, `MonetizationConfig`, `PlayerSettingsConfig`). |
| **Multiplexed Network** | [`Network.md`](file:///C:/Users/Startklar/Documents/Development/Roblox/Ball/src/shared/Utilities/Network/Network.md) | Typed client/server event bus (`GliderNetwork`) and wire payload validators (`NetworkSchema`). |
| **Flight & Boosters** | [`Flight.md`](file:///C:/Users/Startklar/Documents/Development/Roblox/Ball/src/shared/Utilities/Flight/Flight.md) | Aerodynamic lift/drag solver (`GlidePhysics`), course distance/corridor math (`CourseLayout`), and booster upgrade tiers (`BoosterCatalog`, `BoosterProgression`). |
| **Economy & Store** | [`Economy.md`](file:///C:/Users/Startklar/Documents/Development/Roblox/Ball/src/shared/Utilities/Economy/Economy.md) | Exponential formatting (`BigNumber`), offline collection curves (`IncomeCalculator`), monetization catalog (`Monetization`), and rotating egg restock schedules (`EggStoreCatalog`). |
| **Eggs & Pets** | [`EggsPets.md`](file:///C:/Users/Startklar/Documents/Development/Roblox/Ball/src/shared/Utilities/EggsPets/EggsPets.md) | Egg rarities, mutation probabilities, pet buffs, incubators, and deterministic 3D rig builders (`EggFactory`, `PetVisuals`). |
| **Apex Birds** | [`ApexBirds.md`](file:///C:/Users/Startklar/Documents/Development/Roblox/Ball/src/shared/Utilities/ApexBirds/ApexBirds.md) | Spline route sampling (`ApexBirdRoute`), baked waypoint paths (`ApexBirdRoutes`), catch windows (`ApexBirdRules`), and wing animation profiles (`ApexBirdAnimations`). |
| **UI Theme & Reactive Atoms** | [`UI.md`](file:///C:/Users/Startklar/Documents/Development/Roblox/Ball/src/shared/Utilities/UI/UI.md) | Charm reactive state (`ClientState`), player preferences (`PlayerSettings`), visual tokens (`UiTheme`), and viewport asset helpers (`UiAssets`). |

### Server Domains (`src/server/`)
| Domain | Documentation / Entry | Highlights |
| :--- | :--- | :--- |
| **Bootstrap** | [`Main.server.luau`](file:///C:/Users/Startklar/Documents/Development/Roblox/Ball/src/server/Main.server.luau) | Sequential startup of profiles, home bases, egg/pet simulation, flight mounts, ramps, apex birds, and monetization. |
| **Station** | [`Station.md`](file:///C:/Users/Startklar/Documents/Development/Roblox/Ball/src/server/Objects/Station/Station.md) | ProfileStore persistence (`ProfileService`), plot assignment and hatching/pedestal surfaces (`HomeBase`), and world dressing (`WorldSetup`). |
| **Flight** | [`Flight.md`](file:///C:/Users/Startklar/Documents/Development/Roblox/Ball/src/server/Objects/Flight/Flight.md) | Booster sled rigging and launch force (`Ride`), active flight verification (`RideState`), escalating ramp levels (`RampProgression`), and authoritative bird encounters (`ApexBirds`). |
| **Eggs & Pets** | [`EggsPets.md`](file:///C:/Users/Startklar/Documents/Development/Roblox/Ball/src/server/Objects/EggsPets/EggsPets.md) | Field egg spawning and carry attachment (`NestCapture`), home-base delivery (`DeliveryState`), incubator hatching and pedestal collection (`EggPets`), and wingman rig syncing (`FlightCompanion`). |
| **Progression** | [`Progression.md`](file:///C:/Users/Startklar/Documents/Development/Roblox/Ball/src/server/Objects/Progression/Progression.md) | Booster coin upgrades (`Progression`), restocking egg store (`EggStore`), server announcements (`ServerEvents`), Robux receipts (`Commerce`), and `leaderstats` (`Leaderstats`). |

### Client, GUI, Character & ReplicatedFirst
| Domain | Documentation / Entry | Highlights |
| :--- | :--- | :--- |
| **Client Flight & World** | [`Flight.md`](file:///C:/Users/Startklar/Documents/Development/Roblox/Ball/src/client/Objects/Flight/Flight.md), [`World.md`](file:///C:/Users/Startklar/Documents/Development/Roblox/Ball/src/client/Objects/World/World.md) | Local pitch/yaw flight physics (`FlightController`), procedural flight SFX (`FlightAudio`), spline birds (`ApexBirdClient`), ambient sky/cloud loops, and ground wingman followers (`CompanionFollowers`). |
| **Client Station & EggsPets** | [`Station.md`](file:///C:/Users/Startklar/Documents/Development/Roblox/Ball/src/client/Objects/Station/Station.md), [`EggsPets.md`](file:///C:/Users/Startklar/Documents/Development/Roblox/Ball/src/client/Objects/EggsPets/EggsPets.md) | Network -> Charm synchronizer (`ClientReplication`), base signs/guides (`StationWorld`), proximity interaction prompts (`RusticInteraction`), and pedestal/hatch/drop visuals. |
| **GUI (`StarterGui.GuiScripts`)** | [`GUI.md`](file:///C:/Users/Startklar/Documents/Development/Roblox/Ball/src/gui/GUI.md) | `UiBootstrap.client.luau` mounting HUD (`HudUi`), backpack (`Backpack`), egg store (`EggStoreUi`), upgrade shop (`ShopUi`), Robux store (`RobuxShop`), index (`IndexUi`), trade (`TradeUi`), and settings (`UtilityUi`). |
| **Character (`StarterCharacterScripts`)** | [`Character.md`](file:///C:/Users/Startklar/Documents/Development/Roblox/Ball/src/character/Character.md) | Local character state sync (`CharacterState.client.luau`) and sled rider weld detachment (`DropSled.client.luau`). |
| **Loading (`ReplicatedFirst`)** | [`Loading.client.luau`](file:///C:/Users/Startklar/Documents/Development/Roblox/Ball/src/replicatedFirst/Loading.client.luau) | Pre-game loading screen and `FlightAssets` warm-up (`LoadingViewHelper.luau`). |

---

## Build

```powershell
wally install
rojo build default.project.json -o "RobloxProjects.rbxlx"
```
