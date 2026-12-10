# ADR-0007 · One Pigeon schema for both platforms, owned by the platform interface

Status: accepted · Date: 2026-12-10 · Task: T-201a · Builds on ADR-0001

## Context
Android and Darwin need the same bridge. Separate schemas per platform package would duplicate the
message types and let them drift.

## Decision
- One schema, `packages/one_ble_connect_platform_interface/pigeons/ble_api.dart`, generates the Dart
  API into the interface package and the Kotlin / Swift code into the Android / Darwin packages.
- `BlePlatform` (abstract, every member defaults to `UnimplementedError`) mirrors the host API and the
  event streams 1:1 and uses the generated data classes as its types. A test fails if `BlePlatform` or
  `PigeonBlePlatform` miss a schema member.
- `PigeonBlePlatform` (library `pigeon_platform.dart`, for endorsed implementations only) forwards to
  the generated API. The Android and Darwin Dart classes extend it.
- The main interface library hides the generated `BleHostApi` and raw stream functions.
- Native errors: `PlatformException(code: PlatformErrorCode.name, details: PlatformErrorDetails)` with
  the raw platform status, its domain (codes overlap across domains) and constant name, plus missing
  permissions; the core maps them to `BleException` (B-ER-1).
- GATT attributes cross the bridge as **plugin-assigned** integer handles: one monotonic counter per
  connection, never reused while it lives (Android descriptors have no public instance id). Logical
  handles (api.md §4.1) are resolved in the core.
- Every host method is `@async` so native answers from its own serial queue; `initialize()` is the
  first call of each Dart isolate and resets native state (B-LC-3). Scans carry a `scanId`.
- `PigeonBlePlatform` opens each event channel once and shares it (two `receiveBroadcastStream`s on one
  channel would cancel each other).

## Consequences
A schema change touches three packages in one PR, which is the point. Native code is unaffected until
it registers an implementation (Phase 4); calls before that fail with a channel error.
