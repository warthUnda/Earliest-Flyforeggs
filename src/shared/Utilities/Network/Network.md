# Network Subsystem

## Classification & Domain Terminology
- **Domain:** Shared Client/Server Transport (`ReplicatedStorage.Shared.Utilities.Network`)
- **Subsystem:** `Network` (`Core/NetworkSchema.luau`, `Controller/GliderNetwork.luau`, `Controller/EggsPetsNetwork.luau`, `Controller/StationNetwork.luau`)
- **Architecture / Memory Model:** Unified ByteNet (`elitriare/bytenet-max`) binary-buffered namespaces with typed `packets` (one-way reliable events) and `queries` (client-to-server request/response RPCs). No ad-hoc `RemoteEvent` or `RemoteFunction` instances are created in `ReplicatedStorage`.

## Architectural Mechanisms
- **`NetworkSchema` (`Core/`):** Validates untrusted network payloads at server handlers (`ValidString` with UTF-8 verification and byte-length bounds, `ValidByte` for berth/day indices, and `ValidFiniteNumber` rejecting `NaN`/`Infinity`).
- **`GliderNetwork` (`Controller/`):** Flight, gear shop, commerce, instant growth, notices, and station visit RPCs:
  - **`packets`:** `OpenGearShop`, `OpenStationBrowser`, `StationNotice`, `EquipGlider`, `EquipSled`, `EquipBooster`, `BuyGlider`, `BuyBooster`.
  - **`queries`:** `ClaimDailyReward`, `PurchaseOffer`, `PurchaseGift`, `SendGift`, `ClaimPremiumEgg`, `RequestInstantGrowth`, `VisitStation`.
- **`EggsPetsNetwork` (`Controller/`):** Pet inventory, fusion, selling, carried-egg placement, and nest-return transition packets:
  - **`packets`:** `PetInventoryAction`, `PetInventoryWarning`, `FuseMachineOpen`, `FuseMachineRequest`, `FuseMachineResult`, `SellPetsOpen`, `SellPetsRequest`, `SellPetsResult`, `PlaceCarriedEgg`, `NestReturnCommand`, `NestReturnAck`.
- **`StationNetwork` (`Controller/`):** Offline earnings, community reward verification, pen upgrades/lock, and player settings patches:
  - **`packets`:** `OfflineEarningsRequest`, `OfflineEarningsGranted`, `CommunityRewardPrompt`, `CommunityRewardVerify`, `UpgradePen`, `SetPetsPenned`, `UpdatePlayerSettings`.
- All three namespace modules wait for their corresponding `ReplicatedStorage.BytenetStorage.<Namespace>` `StringValue` on the client before instantiating the client-side ByteNet namespace.
