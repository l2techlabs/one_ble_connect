# ADR-0001 · Native bridge: Pigeon host API + Pigeon event channels

Status: accepted (Android emulator + iOS simulator) · Date: 2026-12-10 · Task: T-005

## Context
The plugin needs type-safe calls from Dart to native code and high-rate native-to-Dart event streams
(scan results, notifications, connection state). PLAN.md §3 chose Pigeon.

## Spike a (throwaway code in `spikes/a_round_trip/`)
Pigeon 30.0.4: one `@HostApi` (`echo`, `startTicks`) and one `@EventChannelApi` stream (`Tick{index, payload}`).
Native side produces events on a background thread and posts them to the main thread.

| Check | Android emulator (Pixel_10_Pro AVD, Android 17, debug, local) | iOS simulator (iPhone 16 Pro, Xcode 16.4, debug, CI run 48435630100) |
|---|---|---|
| 1,000 sequential host calls | pass, 1,569 ms | pass, 493 ms |
| 1,000 events × 20 B, order + content | pass, 885 ms | pass, 65 ms |
| 200 events × 512 B | pass, 188 ms | pass, 20 ms |
| Re-listen after end-of-stream | pass | pass |

Timings are debug-mode (JIT) and an emulator: indicative only, not a performance baseline.

## Decision
- Use Pigeon `@HostApi` for Dart→native calls and Pigeon `@EventChannelApi` for native→Dart streams.
- Deliver events on the platform main thread (Android `Handler(Looper.getMainLooper())`, iOS `DispatchQueue.main`),
  as Flutter's platform-channel threading docs require (https://docs.flutter.dev/platform-integration/platform-channels#channels-and-platform-threading).
  The spike used this pattern; it did not test what happens off-main.
- Generated code is committed (already implemented in T-002: `tool/verify` fails when it is stale).

## Consequences
- Native events sent before Dart listens are dropped (the sink is null). The plugin must subscribe before starting
  a producer, or buffer on the native side, and must define this in `behavior.md`.
- Keep one sink per subscription; a shared mutable sink lets a late `onCancel` clear a newer listener.
- One generated file per platform package; schema changes are visible in review.
