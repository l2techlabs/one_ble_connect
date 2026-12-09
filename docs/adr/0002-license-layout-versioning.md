# ADR-0002 · License, federated layout, shared version

Status: accepted · Date: 2026-12-10 · Confirmed by the maintainer

## Decision
- **License:** BSD-3-Clause, copyright holder `l2techlabs`, in every package.
- **Layout:** federated plugin in a Dart pub workspace. `one_ble_connect` (app-facing, endorses the platform packages),
  `one_ble_connect_platform_interface`, `one_ble_connect_android`, `one_ble_connect_darwin` (iOS now; Swift sources in
  `darwin/` with `sharedDarwinSource: true`, so macOS is added in Stage 2 by a pubspec entry, not by moving files),
  `one_ble_connect_testing`, and the unpublished `conformance` suite.
- **Versioning:** all published packages share one version number; inter-package constraints are exact. Pre-release
  labels `alpha` → `beta` → `rc` (pub sorts them correctly). Unpublished skeleton version: `1.0.0-alpha.0`.
- **Ids:** org id `com.l2techlabs`; Android namespace and Kotlin package `com.l2techlabs.one_ble_connect`.

## Consequences
- Stage 2 platforms are new packages; mobile code is untouched.
- Every release bumps all five packages together, even if one did not change.
