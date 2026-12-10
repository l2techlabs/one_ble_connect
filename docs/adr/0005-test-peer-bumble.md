# ADR-0005 · Independent test peer on Bumble

Status: accepted (emulator route proven locally and in CI; USB-dongle route pending) · Date: 2026-12-10 · Tasks: T-004, T-006, T-007

## Context
PLAN.md §5: a test peer that does not use our plugin, so a plugin bug cannot hide behind a matching peer bug.

## Decision
- Bumble (Apache-2.0, Python), pinned `bumble[android]==0.0.236` on Python 3.13.18 (`test_bench/mise.toml`).
- Emulator route: Bumble transport `android-netsim` attaches a virtual controller to the Android emulator's netsim radio.
  Spike b (2026-12-10, Pixel_10_Pro AVD, Android 17): the emulator app scanned, connected, discovered and read a Bumble
  peripheral; value correct; about 2.3 s from scan start to read.
- Real-radio route: Bumble on a USB Bluetooth dongle (spike c). Fallback: ESP32 firmware with the same service.

## Open
- Spike b in GitHub Actions: green (run 48438161400, API 35 google_apis emulator; read in 1.8 s).
- Spike c: blocked, no dongle.
