# ADR-0004 · Dependency policy

Status: accepted · Date: 2026-12-10

## Decision
- Runtime dependencies of published packages: Flutter SDK, `plugin_platform_interface`, `meta`, and the sibling
  workspace packages, each listed only where actually imported.
- Dev-only: `pigeon`, `lints`, `flutter_test`, `integration_test`, `fake_async` (test time control;
  named by the approved api.md §10 / ADR-0009; already pinned by the Flutter SDK).
- Native code: platform SDKs and the Kotlin standard library only. Test-only: kotlin-test (JUnit Platform), XCTest.
- Test bench (never shipped): Python + `bumble[android]` (the extra adds grpcio and protobuf for the emulator
  transport), locked in `test_bench/requirements.txt`.
- Anything else needs a new ADR and the maintainer's approval first.

## Consequences
Small attack surface and no license surprises for users. More code is written by hand (UUID and byte helpers, etc.).
