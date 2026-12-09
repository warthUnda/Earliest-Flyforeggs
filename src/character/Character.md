# Character Subsystem

## Classification & Domain Terminology
- **Domain:** Local Character Lifecycle (`StarterPlayer.StarterCharacterScripts.Character`)
- **Subsystem:** `Character` (`CharacterState.client.luau`, `DropSled.client.luau`)
- **Architecture / Memory Model:** Per-spawn `Character`-scoped `LocalScript`s that bind directly to the owning `Model` (`script.Parent.Parent`) and tear down deterministically on `script.Destroying`.

## Architectural Mechanisms
- **`CharacterState.client.luau`:** Synchronizes `Humanoid` `Climbing` and `Swimming` state permissions with `NestCaptureState` and `NestWaterWalking` player attributes without cross-spawn global trackers.
- **`DropSled.client.luau`:** Tracks `SledRiderWeld` attachment on the character's `HumanoidRootPart` during ramp slides and seeds local dropped sled debris pose/velocity when server ownership hands off at takeoff.
