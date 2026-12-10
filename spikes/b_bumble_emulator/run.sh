#!/usr/bin/env bash
# Throwaway spike b runner: Bumble peripheral on the emulator's netsim radio, app scans/connects/reads.
# Needs: a booted emulator (adb), test_bench/.venv (tool/bench-setup).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
LOG="${RUNNER_TEMP:-${TMPDIR:-/tmp}}/spike_b_peripheral.log"
"$ROOT/test_bench/.venv/bin/python" "$ROOT/spikes/b_bumble_emulator/peripheral.py" >"$LOG" 2>&1 &
PERIPH=$!
trap 'kill $PERIPH 2>/dev/null || true; echo "--- peripheral log"; grep -v fork_posix "$LOG" || true' EXIT
for _ in $(seq 1 30); do grep -q 'SPIKE_B advertising' "$LOG" && break; sleep 1; done
grep -q 'SPIKE_B advertising' "$LOG" || { echo "peripheral did not start"; exit 1; }
cd "$ROOT/spikes/b_bumble_emulator/app"
flutter pub get
flutter build apk --debug
# Install once with -g to grant the Bluetooth runtime permissions. flutter test reinstalls with the
# same debug key (adb install -r), which keeps the grants.
adb install -r -g build/app/outputs/flutter-apk/app-debug.apk
flutter test integration_test -d "$(adb devices | awk 'NR==2{print $1}')"
