# Server Progression Subsystem

## Classification & Domain Terminology
- **Domain:** Server Player Profiles, Economy Settlement, Monetization, Gifting, Gear Booths & Boss Progression (`ServerScriptService.Server.Objects.Progression`)
- **Subsystem:** `Progression` (`Controller/BossProgress*.luau`, `Controller/Bosses*.luau`, `Controller/Commerce*.luau`, `Controller/GearShop*.luau`, `Controller/RewardWallet.luau`, `Controller/ProgressAnalytics.luau`, `Controller/MusicPlaylist.server.luau`)
- **Architecture / Memory Model:** ProfileStore v2 session-locked persistence, Charm reactive boss-count atoms, single-packet JSON `UiWallet` replication, and `<= 250`-line strict controller/helper modules.

## Architectural Mechanisms
- **`BossProgress` (`BossProgressSchemaHelper`, `BossProgressSessionHelper`, `BossProgressEconomyHelper`, `BossProgressGearHelper`, `BossProgressPersistenceHelper`, `BossProgressSettingsHelper`):** Owns the authoritative ProfileStore v2 player data session, schema validation, legacy migration, offline earnings accrual, passive pet income settlers, onboarding stage progression, station upgrade purchases, daily login rewards, flight run settlement, player settings updates, and durable `LastSavedData` acknowledgment barriers for receipts, Apex eggs, and gift versions. Also provisions `ReplicatedStorage.Remotes` cleanly on module load.
- **`Bosses` (`BossesWorldHelper`, `BossesCombatHelper`):** Validates `Workspace.BossCourse`, synchronizes per-player `NoCollisionConstraint`s across defeated boss gates for characters and sleds, and runs swept PostSimulation blockcast impact resolution and locked-gate boundary enforcement.
- **`Commerce` (`CommerceMailboxHelper`, `CommercePurchaseHelper`, `CommerceSessionHelper`):** Enforces `PolicyService` paid-random and paid-trading compliance, reconciles GamePass entitlements, processes `MarketplaceService.ProcessReceipt` idempotently, and delivers cross-server gifts via a `DataStoreService` recipient mailbox paired with `MessagingService` notifications.
- **`GearShop` (`GearShopHelper`):** Bakes procedural `ShopStand` models into static station booths across all berths, manages onboarding-aware `ProximityPrompt`s for gear shopping and pet selling, and routes glider/booster purchases into `GliderEquipment` and `BoosterEquipment`.
- **`RewardWallet`:** Coalesces `Coins` and `Luck` attribute updates with cumulative run reward counters into a single deferred `UiWallet` JSON attribute so HUD balances and reward animations remain coherent.
- **`ProgressAnalytics`:** Tracks eligible new-account in-game minutes, onboarding funnel steps, and combined progression milestones via `AnalyticsService`.
- **`MusicPlaylist` (`MusicPlaylist.server.luau`):** Assigns each joining player a Fisher-Yates shuffled `MusicPlaylist` JSON attribute on connect.
