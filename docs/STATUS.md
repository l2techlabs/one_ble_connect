# STATUS — one_ble_connect

> Read first, update last. Updated after **every merged task**.

**Stage:** 1 (Android + iOS) · **Phase:** 0 — Setup and spikes · **Last updated:** 2026-12-10
**Next action:** merge the remaining Phase 0/1 PRs as CI + review turn clean (#9, #4, #5, #6, #7); then Phase 1: write `docs/spec/api.md` and `docs/spec/behavior.md`, list conformance scenarios, task files for Phases 2–9 → stop at G1.
`main` is protected: both `verify` checks required (set 2026-12-10).

| PR | Task | State |
|---|---|---|
| #1 | T-002 skeleton | merged |
| #2 | T-003 CI | merged (via #1) |
| #3 | T-004 bench Python | merged; its review fixes land in #9 |
| #4 | T-006 spike b | open → main; spike-b CI green (48438161400) |
| #5 | T-008 ADRs | open → main |
| #6 | T-005 spike a | open → main; Android emulator + iOS simulator green |
| #7 | T-101 Android study | open → main; last review nits fixed |
| #8 | T-102 iOS study | merged |
| #9 | T-004 follow-up + STATUS | open → main |

## Phase 0 tasks

| Task | Title | Status | Evidence |
|---|---|---|---|
| T-001 | Repo bootstrap | done | Names free; repo created; main protected (requires both verify checks) 2026-12-10. |
| T-002 | Workspace skeleton + tool/verify | merged (#1) | `tool/verify --skip-ios` green 2026-12-10; iOS build not run locally (no iOS platform in Xcode). |
| T-003 | CI | merged (#2 via #1) | Green on ubuntu + macos-15 incl. iOS no-codesign build (48429790893, 48431806579). |
| T-004 | Test-bench Python env | merged (#3); review fixes in #9 | `tool/bench-setup` → bumble 0.0.236 on Python 3.13.18. |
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
Filled in Phase 1 (conformance scenarios per feature). Legend: ⬜ not started · 🟨 in progress · ✅ green on real device · ➖ not supported by platform (documented).

## Real-phone runs owed before the next gate (automated, need hardware)
_None yet._

## Manual checks for the maintainer (batched per pre-release gate)
_None yet._
