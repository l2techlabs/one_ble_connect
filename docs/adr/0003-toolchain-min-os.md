# ADR-0003 · Toolchain and minimum OS versions

Status: accepted · Date: 2026-12-10

## Decision
Follow the defaults of Flutter 3.44.4 stable (what `flutter create` generates), so the plugin never forces apps above
Flutter's own floor:

| Item | Value |
|---|---|
| Flutter / Dart | 3.44.4 / 3.12.2 (CI pinned to the same) |
| Android minSdk | 24 (Android 7.0) |
| Android compileSdk | 36 |
| AGP / Kotlin / JVM target | 9.0.1 / 2.3.20 / 17 (built with JDK 21) |
| iOS deployment target | 13.0 |
| Swift | tools 5.9 (SwiftPM), `swift_version` 5.9 (CocoaPods) |

## Consequences
- Features that need newer OS versions (Android 12 permission model, Android 13 GATT callbacks, iOS 18
  AccessorySetupKit, …) are gated at runtime and reported through `capabilities` and `BleNotSupported`
  (PLAN.md §2), never by raising the minimum.
- Raising a minimum later is a breaking change for some users and needs a new ADR.
- Local machine note (2026-12-10): Xcode 16.4 has no iOS platform installed, so local iOS builds cannot run until it is.
