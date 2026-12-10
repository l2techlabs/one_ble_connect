# STATUS — one_ble_connect

> Read first, update last. Updated after **every merged task**.

**Stage:** 1 (Android + iOS) · **Phase:** 0 — Setup and spikes · **Last updated:** 2026-12-10
**Next action:** merge #1 (T-002 → main) when its CI is green, then retarget #3, #5, #6, #7, #8 to main (#4 after #3) and merge each when CI + review are clean.
Then set branch protection on `main` (require `verify (ubuntu-latest)`, `verify (macos-15)`).
Phase 1 (specs) has started in parallel: capability studies #7 (Android) and #8 (iOS).

| PR | Task | Base | Review | CI |
|---|---|---|---|---|
| #1 | T-002 skeleton | main | approved; doc follow-ups applied | running (48434711882) |
| #2 | T-003 CI | — | approved | **merged** into #1's branch 2026-12-10 (green: 48431806579) |
| #3 | T-004 bench Python | t-002 | approved after fixes (applied) | gets `CI` after retarget to main |
| #4 | T-006 spike b | t-004 | fixes applied | spike-b green (48431971885, 48432001588) |
| #5 | T-008 ADRs | t-002 | fixes applied | gets `CI` after retarget |
| #6 | T-005 spike a | t-002 | fixes applied (iOS simulator job added) | spike-a running (48433036585) |
| #7 | T-101 Android study | t-002 | changes requested → author fixing | docs only |
| #8 | T-102 iOS study | t-002 | changes requested → author fixing | docs only |

## Phase 0 tasks

| Task | Title | Status | Evidence |
|---|---|---|---|
| T-001 | Repo bootstrap | in progress | Names free; repo created; main pushed 2026-12-10. Branch protection pending (after CI merges). |
| T-002 | Workspace skeleton + tool/verify | done | `tool/verify --skip-ios` green 2026-12-10; iOS build not run locally (no iOS platform in Xcode). |
| T-003 | CI | merged into #1; branch protection pending | Green on ubuntu + macos-15 incl. iOS no-codesign build (48429790893, 48431806579). |
| T-004 | Test-bench Python env | in review (#3) | `tool/bench-setup` → bumble 0.0.236 on Python 3.13.18. |
| T-005 | Spike a: native round trip | in review (#6) | Android emulator 4/4 pass; iOS simulator run in CI (spike-a) pending. |
| T-006 | Spike b: Bumble ↔ emulator | in review (#4) | Local pass and CI pass on a GitHub-hosted emulator (read 0b1e5a1e via netsim). |
| T-007 | Spike c: Bumble dongle ↔ phone | blocked | No USB Bluetooth dongle connected. |
| T-008 | Baseline ADRs | in review (#5) | ADR-0002..0005. |

## Blocked / needed from the maintainer

| Since | What | Blocks |
|---|---|---|
| 2026-12-10 | USB Bluetooth dongle (Bumble-compatible HCI USB, e.g. a Realtek/CSR/Broadcom USB adapter) | T-007, Phase 3 L6 |
| 2026-12-10 | Android phone(s) connected over USB with USB debugging on (none detected) | Phase 4 device runs |
| 2026-12-10 | Xcode 16.4 has no iOS 18.5 platform (device + simulator) installed — local iOS builds fail with "iOS 18.5 is not installed". Needs go-ahead to install (`xcodebuild -downloadPlatform iOS`, several GB). CI builds iOS fine. | T-005 iOS half, local iOS builds |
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
| Adapter state, permissions (`adapter`) | ⬜ | ⬜ | ⬜ |
| Request enable (`adapter.requestEnable`) | ⬜ | ⬜ | ➖ |
| Scan with filters (`scan`) | ⬜ | ⬜ | ⬜ (address filter ➖) |
| Extended-advertising scan (`scan.extended`) | — | ⬜ | ⬜ (automatic) |
| System devices and connection events (`central`) | ⬜ | ⬜ (events: CDM only) | ⬜ |
| Connect, multi-device (`connect`) | ⬜ | ⬜ | ⬜ |
| Reconnect policies (`reconnect`) | ⬜ | ⬜ | ⬜ |
| Operation queue (`queue`) | ⬜ | ⬜ | ⬜ |
| GATT client (`gatt`) | ⬜ | ⬜ | ⬜ (reliable write ➖) |
| MTU, RSSI, priority, PHY (`link`) | ⬜ | ⬜ | ⬜ (priority, PHY ➖) |
| Bonding, bonded devices (`security`) | ⬜ | ⬜ | ⬜ (bond, bondedDevices, removeBond ➖) |
| L2CAP client (`l2cap`) | ⬜ | ⬜ | ⬜ |
| L2CAP publish (`l2cap.publish`) | ⬜ | ⬜ | ⬜ |
| Background, restoration (`background`) | ⬜ | ⬜ | ⬜ |
| Accessory picker (`accessory`) | ⬜ | ⬜ | ⬜ |
| GATT server (`peripheral`) | ⬜ | ⬜ | ⬜ |
| Advertising (`peripheral.advertise`) | ⬜ | ⬜ | ⬜ (name + UUIDs only) |
| Scan response (`peripheral.advertise.scanResponse`) | ⬜ | ⬜ | ➖ |
| Multiple advertising sets (`peripheral.advertise.multipleSets`) | ⬜ | ⬜ | ➖ |
| Extended / periodic advertising (`peripheral.advertise.extended`) | — | ⬜ | ➖ |
| Peripheral connection events (`peripheral.centralConnections`) | ⬜ | ⬜ | ➖ |
| Logs, errors, cancellation (`logs`, `errors`, `cancellation`) | ⬜ | ⬜ | ⬜ |

Fake "—" = no F scenario (needs a radio). Background and accessory have F scenarios for the API
plumbing only (stop/disable/list/remove); the behaviour itself is checked on P/M.

## Real-phone runs owed before the next gate (automated, need hardware)
_None yet._

## Manual checks for the maintainer (batched per pre-release gate)
_None yet._
