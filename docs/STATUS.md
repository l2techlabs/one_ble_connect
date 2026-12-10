# STATUS — one_ble_connect

> Read first, update last. Updated after **every merged task**.

**Stage:** 1 (Android + iOS) · **Phase:** 2 — Pure-Dart core (G1 approved 2026-12-10) · **Last updated:** 2026-12-10
**Progress:** 25 / 119 tasks done (21 %) · Stage 1 · counted from `docs/tasks/T-*.md` headers (`Status: done`).
**Pause point (maintainer, 2026-12-10):** stop at 25 % (30 tasks) — finish T-207 and the next GATT tasks, update this file, stop. Resume with "Continue Stage 1".
**Next action:** T-208a (GATT discovery + logical handles); then T-208b, T-208c, T-209, T-212a until the 25 % pause point.
`main` is protected: both `verify` checks required.

| PR | Task | State |
|---|---|---|
| #1 #2 #3 #9 | T-002, T-003, T-004 | merged |
| #4 | T-006 spike b | merged |
| #5 | T-008 ADRs | merged |
| #6 | T-005 spike a | merged |
| #7 #8 | T-101, T-102 studies | merged |
| #10 | T-103 API + behaviour spec (draft for G1) | merged |
| #11 | T-105 conformance list | merged |
| #12 | T-106 task breakdown (105 tasks) | merged |
| #13 | T-107 G1 approval record | merged |
| #14 | T-201a platform interface + Pigeon bridge | merged |
| #15 | ADR-0008/0009 helpers + testing API | merged |
| #16 | T-202 models + errors | merged |
| #17 | T-203 clock + logging | merged |
| #18 | T-215a central fake | merged |
| #19 | T-216a conformance runner | merged |
| #20 | T-204a BleAdapter | merged |
| #21 | T-204b permissions, prepare | merged |
| #22 | T-205a scanning | merged |
| #23 | T-205b scanning de-dup, throttle guard | merged |
| #24 | T-206a sessions: connect, cancel, state machine | merged |
| #25 | T-206b central: system devices, connection events | merged |
| #26 | T-207 operation queue | merged |
| #27 | STATUS progress tracker | merged |

## Phase 0 tasks

| Task | Title | Status | Evidence |
|---|---|---|---|
| T-001 | Repo bootstrap | done | Names free; repo created; main protected (both verify checks required). |
| T-002 | Workspace skeleton + tool/verify | done | `tool/verify --skip-ios` green 2026-12-10; iOS build not run locally (no iOS platform in Xcode). |
| T-003 | CI | done (#2 via #1) | Green on ubuntu + macos-15; required by branch protection. |
| T-004 | Test-bench Python env | done (#3, #9) | `tool/bench-setup` → bumble 0.0.236 on Python 3.13.18. |
| T-005 | Spike a: native round trip | done (#6) | Android emulator 4/4 pass; iOS simulator 4/4 pass in CI (run 48435630100). ADR-0001 accepted. |
| T-006 | Spike b: Bumble ↔ emulator | done (#4) | Local pass and CI pass on a GitHub-hosted emulator (read 0b1e5a1e via netsim). |
| T-007 | Spike c: Bumble dongle ↔ phone | blocked | No USB Bluetooth dongle connected. |
| T-008 | Baseline ADRs | done (#5) | ADR-0002..0005. |

## Phase 1 tasks

| Task | Title | Status |
|---|---|---|
| T-101 | Android capability study | done (#7) |
| T-102 | iOS capability study | done (#8) |
| T-103 | API spec + behaviour contract | done (#10) |
| T-105 | Conformance scenarios + STATUS board | done (#11) |
| T-106 | Task breakdown Phases 2–9 | done (#12) |
| T-107 | Record G1 approval | done (#13) |

## Phase 2 tasks (index: docs/tasks/README.md)

| Task | Title | Status |
|---|---|---|
| T-201a | Platform interface + Pigeon (central) | done (#14) |
| T-202 | Models, errors, mapping | done (#16) |
| T-203 | Clock, timers, logging | done (#17) |
| T-215a | Testing: central fake (FakeBle, VirtualPeripheral, profiles) | done (#18) |
| T-216a | Conformance runner + `logs.level` [F] | done (#19) |
| T-204a | Core · BleAdapter: states, capabilities, settings | done (#20; `adapter.state.unknownWait` / `unknownUnauthorized` moved to T-205a) |
| T-204b | Core · BleAdapter: permissions, prepare, location | done (#21; scan half of `adapter.locationOff*` moved to T-205a) |
| T-205a | Core · Scanning: single scan, timeout, filters, advertisement | done (#22) |
| T-205b | Core · Scanning: de-dup, throttle guard, failures, options | done (#23) |
| T-206a | Core · Sessions: connect, cancel, state machine | done (#24) |
| T-206b | Core · Central: sessions list, system-connected and known devices, connection events | done (#25; ADR-0011) |
| T-207 | Core · Per-session operation queue | done (#26; queue.* scenarios moved to T-208b) |

## Blocked / needed from the maintainer

| Since | What | Blocks |
|---|---|---|
| 2026-12-10 | USB Bluetooth dongle (Bumble-compatible HCI USB, e.g. a Realtek/CSR/Broadcom USB adapter) | T-007, Phase 3 L6 |
| 2026-12-10 | Android phone(s) connected over USB with USB debugging on (none detected) | Phase 4 device runs |
| 2026-12-10 | Xcode 16.4 has no iOS 18.5 platform (device + simulator) installed — local iOS builds fail with "iOS 18.5 is not installed". Needs go-ahead to install (`xcodebuild -downloadPlatform iOS`, several GB). CI builds and runs iOS simulator tests fine, so this no longer blocks anything. | local iOS builds only |
| 2026-12-10 | iPhone 15 Pro Max is on iOS 27.2.1; Xcode 16.4 (iOS 18.5 SDK) probably cannot deploy to iOS 27 (unverified) — may need a newer Xcode (maintainer decision: it affects other projects). iPhone XS (max iOS 18) should work with Xcode 16.4 once the iOS platform is installed. | real-iPhone runs |

## Test devices (last checked 2026-12-10)

| Device | OS | Connection | Notes |
|---|---|---|---|
| iPhone 15 Pro Max | iOS 27.2.1 | paired, wireless | Developer Mode status unknown |
| iPhone XS | ? | paired | |
| Android phones | — | none connected | |
| Android emulator AVDs | Pixel_10_Pro, Pixel_Tablet | local | |
| USB BT dongle | — | none | |

## Feature × platform board

Legend: ⬜ not started · 🟨 in progress · 🟩 green on fake/emulator · ✅ green on real device · ➖ not supported by platform (throws `BleNotSupported`, documented).
Scenario groups: `docs/spec/conformance.md`.

| Feature (conformance group) | Fake | Android | iOS |
|---|---|---|---|
| Adapter state, permissions (`adapter`) | 🟨 (states, capabilities, settings; permissions T-204b) | ⬜ | ⬜ |
| Request enable (`adapter.requestEnable`) | 🟩 | ⬜ | ➖ |
| Scan with filters (`scan`) | 🟩 (every F scan scenario) | ⬜ | ⬜ (address filter ➖) |
| Extended-advertising scan (`scan.extended`) | — | ⬜ | ⬜ (automatic) |
| System devices and connection events (`central`) | 🟩 (T-206b in review: `central.sessions`, `systemConnected`, `knownDevices`, `systemConnectionEvents`, `systemConnectionEvents.oneFilter`) | ⬜ (events: CDM only) | ⬜ |
| Connect, multi-device (`connect`) | 🟨 (11 F scenarios, T-206a; `peerDisconnect`, `multi` with T-207) | ⬜ | ⬜ |
| Reconnect policies (`reconnect`) | ⬜ | ⬜ | ⬜ |
| Operation queue (`queue`) | ⬜ | ⬜ | ⬜ |
| GATT client (`gatt`) | ⬜ | ⬜ | ⬜ (reliable write ➖) |
| MTU, RSSI, priority, PHY (`link`) | ⬜ | ⬜ | ⬜ (priority, PHY ➖) |
| Bonding, bonded devices (`security`) | ⬜ | ⬜ | ⬜ (bond, bondedDevices, removeBond ➖) |
| L2CAP client (`l2cap`) | ⬜ | ⬜ | ⬜ |
| L2CAP publish (`l2cap.publish`) | ⬜ | ⬜ | ⬜ |
| Background, restoration (`background`) | ⬜ | ⬜ | ⬜ (foreground service ➖) |
| Accessory picker (`accessory`) | ⬜ | ⬜ | ⬜ |
| GATT server (`peripheral`) | ⬜ | ⬜ | ⬜ (indication confirm ➖) |
| Advertising (`peripheral.advertise`) | ⬜ | ⬜ | ⬜ (name + UUIDs only) |
| Scan response (`peripheral.advertise.scanResponse`) | ⬜ | ⬜ | ➖ |
| Multiple advertising sets (`peripheral.advertise.multipleSets`) | ⬜ | ⬜ | ➖ |
| Extended / periodic advertising (`peripheral.advertise.extended`) | — | ⬜ | ➖ |
| Peripheral connection events (`peripheral.centralConnections`) | ⬜ | ⬜ | ➖ |
| Logs, errors, cancellation (`logs`, `errors`, `cancellation`) | 🟨 (`logs.level`, `errors.unsupportedEarly`; `logs.record`) | ⬜ | ⬜ |

Fake "—" = no F scenario (needs a radio). Background and accessory have F scenarios for the API
plumbing only (stop/disable/list/remove); the behaviour itself is checked on P/M.

## Real-phone runs owed before the next gate (automated, need hardware)
Observation items (T-205b review; check during the real-phone runs, once native scanning exists):
1. De-dup (B-SC-4) with a peer whose reports alternate ADV and SCAN_RSP: does the core see the
   data change on every report (and emit each one)? If so, de-dup needs to merge ADV + SCAN_RSP.
2. Android OS scan throttle vs the D-7 default guard (5 starts / 30 s): does a 6th start made
   just after the guard allows it ever get `SCAN_FAILED_SCANNING_TOO_FREQUENTLY` (margin too thin)?

## Manual checks for the maintainer (batched per pre-release gate)
_None yet._
