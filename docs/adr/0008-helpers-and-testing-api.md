# ADR-0008 · Public API of the helpers library and the testing package

Status: **proposed — awaiting maintainer approval** · Date: 2026-12-10 · Tasks: T-215a/b, T-217, T-218, T-219

## Context
G1 approved api.md §0–§9 and §11–§13 and left the helpers library and `one_ble_connect_testing`
(§10) for Phase 2. After G1, every public API addition needs an ADR and approval.

## Decision (proposed)
Adopt api.md §10.1 (helpers) and §10.2 (testing) as written. Key choices:
1. Helpers are a separate library (`helpers.dart`), so apps that don't import it pay nothing (checked by
   an AOT size test in `tool/verify`).
2. Codecs: `decode` everywhere, `encode` where a client writes or a peripheral sends the value. The ten
   profiles listed in T-219.
3. The fake is driven through the real `BlePlatform` interface, so app tests exercise the real core
   (queue, timeouts, errors) and see the same `BleException`s as devices.
4. `FakeProfile` constants per Android API level / iOS version reproduce platform limits.
5. `VirtualPeripheral.conformancePeer` is the same OBC-CONF the Bumble peer serves.

## Open questions for the maintainer
- **Q-a SIG names source.** `sigName` needs the Bluetooth SIG Assigned Numbers. Proposal: generate the
  table from the SIG's published assigned-numbers files at build time and check their license terms
  before committing the generated table; fallback: hand-write names for the UUIDs in `BleUuids` only.
- **Q-b iBeacon.** The iBeacon format is Apple's (licensed under Apple's program). Proposal: keep a
  parser for the publicly documented frame layout (manufacturer data 0x004C, type 0x02, length 0x15)
  for Android scans only, and drop it if you prefer to avoid any Apple-licensed format.
