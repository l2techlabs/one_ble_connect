# STATUS — one_ble_connect

> Read first, update last. Updated after **every merged task**.

**Stage:** 1 (Android + iOS) · **Phase:** 0 — Setup and spikes · **Last updated:** 2026-12-10
**Next action:** T-003 CI (GitHub Actions running `tool/verify`).

## Phase 0 tasks

| Task | Title | Status | Evidence |
|---|---|---|---|
| T-001 | Repo bootstrap | in progress | Names free on pub.dev (2026-12-10). Repo created. First push pending. |
| T-002 | Workspace skeleton + tool/verify | done | `tool/verify --skip-ios` green 2026-12-10; iOS build not run locally (no iOS platform in Xcode). |
| T-003 | CI | todo | |
| T-004 | Test-bench Python env | done | `tool/bench-setup` → bumble 0.0.236 on Python 3.13.18 (2026-12-10). |
| T-005 | Spike a: native round trip | todo | |
| T-006 | Spike b: Bumble ↔ emulator | todo | |
| T-007 | Spike c: Bumble dongle ↔ phone | blocked | No USB Bluetooth dongle connected. |
| T-008 | Baseline ADRs | todo | |

## Blocked / needed from the maintainer

| Since | What | Blocks |
|---|---|---|
| 2026-12-10 | USB Bluetooth dongle (Bumble-compatible HCI USB, e.g. a Realtek/CSR/Broadcom USB adapter) | T-007, Phase 3 L6 |
| 2026-12-10 | Android phone(s) connected over USB with USB debugging on (none detected) | Phase 4 device runs |
| 2026-12-10 | iOS simulator runtime not installed (Xcode 16.4 has none) — needs go-ahead to install (`xcodebuild -downloadPlatform iOS`, several GB) | T-005 iOS half |
| 2026-12-10 | iPhone 15 Pro Max is on iOS 27.2.1; Xcode 16.4 may not be able to deploy to it (newer Xcode needed) | real-iPhone runs |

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

## Manual checks for the maintainer (batched per pre-release gate)
_None yet._
