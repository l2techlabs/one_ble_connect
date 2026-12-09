# STATUS — one_ble_connect

> Read first, update last. Updated after **every merged task**.

**Stage:** 1 (Android + iOS) · **Phase:** 0 — Setup and spikes · **Last updated:** 2026-12-10
**Next action:** merge the Phase 0 PR stack once CI is green and reviews are clean, in this order:
#2 (T-003 CI → into #1's branch) → #1 (T-002 → main) → then retarget #3, #5, #6 to main; #4 after #3.
Then set branch protection on `main` (require `verify (ubuntu-latest)`, `verify (macos-15)`).

| PR | Task | Base | Review | CI |
|---|---|---|---|---|
| #1 | T-002 skeleton | main | approved (fixes applied) | runs once #2 merges into it |
| #2 | T-003 CI | t-002 | approved (fixes applied) | green 2026-12-10 (re-running after fixes) |
| #3 | T-004 bench Python | t-002 | approved after fixes (applied) | needs ci.yml from main |
| #4 | T-006 spike b | t-004 | changes applied; waiting for spike-b CI | spike-b: re-running |
| #5 | T-008 ADRs | t-002 | changes applied | needs ci.yml from main |
| #6 | T-005 spike a | t-002 | not reviewed yet | needs ci.yml from main |

## Phase 0 tasks

| Task | Title | Status | Evidence |
|---|---|---|---|
| T-001 | Repo bootstrap | in progress | Names free; repo created; main pushed 2026-12-10. Branch protection pending (after CI merges). |
| T-002 | Workspace skeleton + tool/verify | done | `tool/verify --skip-ios` green 2026-12-10; iOS build not run locally (no iOS platform in Xcode). |
| T-003 | CI | in review (#2) | Green on ubuntu + macos-15 incl. first iOS build (run 48429790893). |
| T-004 | Test-bench Python env | in review (#3) | `tool/bench-setup` → bumble 0.0.236 on Python 3.13.18. |
| T-005 | Spike a: native round trip | in review (#6) | Android emulator 4/4 pass; iOS blocked (no iOS platform in Xcode). |
| T-006 | Spike b: Bumble ↔ emulator | in review (#4) | Local pass (read 0b1e5a1e via netsim); CI pending. |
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
