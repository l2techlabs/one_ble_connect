# conformance

Internal. Shared behaviour scenarios run against the fake backend and every real platform implementation. Never published.

The scenario list and the rules each one checks: [`docs/spec/conformance.md`](../../docs/spec/conformance.md).

## Running

`tool/verify` runs the suite on F (fake backend, fake time) with `flutter test` in this package.

```sh
cd packages/conformance
flutter test                              # runner self-tests + every scenario on F
flutter test --plain-name 'F logs.'       # one id or id prefix
```

In code: `runConformance(target, select: 'logs')` runs the registered scenarios for that target whose
id is `logs` or starts with `logs.`, and returns a report with pass / fail / skip per scenario.
Targets implement `ConformanceTarget`: F lives in `test/f_target.dart`; E and P arrive with
T-303 / T-304.

## What the harness checks around every scenario

- **errors.noLeak** — an error that escapes the scenario (thrown out of it, or unhandled in its zone)
  fails it. A non-`BleException` is reported as `errors.noLeak`; only a scenario declared with
  `allowsStateError: true` (`scan.secondListen`) is exempt for `StateError`, and that only changes
  the failure wording. **The harness sees escaped errors only.** An error the scenario catches, it
  must assert by type itself (`await expectLater(f, throwsA(isA<BleTimeout>()))`); catching an
  error without asserting its type is a review reject.
- **harness.cleanup** — on every target, checked by the runner through the public API right
  after the body (also when it threw): `isScanning` last value `false` and no open session in
  `BleCentral.sessions` (one still connecting counts: a session is listed from its `connect` call
  until `closed`). On F the target adds: no peripheral still connected and no pending timer (a
  running scan reports on a timer); the fake's native scan-throttle windows (30 s per scan start)
  do not count. Advertising joins the runner's checks when the core has it (T-215b).
  `isScanning` turns `true` only once the native start completed, so a scan the body left
  listening but still starting (waiting for the radio, location or an earlier stop) reads
  `false` here and is not reported by this check; on F the pending-timer check may still catch
  it (e.g. a pending `timeout`). The runner checks through the public API only, so it does not
  look at the core's scan slot.
- **⚑ capability gate** — a scenario with `capabilities: [...]` runs when the target's recorded
  expectation is `true`, is skipped when it is `false`, and fails when the device reports a
  different value, no expectation is recorded or the name is not an api.md §2.1 capability. On F
  the record is the fake's profile.
- A body that never completes fails (F: nothing left that could finish it, one day of fake time,
  or 100 000 timer steps).

## Adding a scenario

1. Add one file under `lib/src/scenarios/`, e.g. `scan_single.dart`:

   ```dart
   final Scenario scanSingle = Scenario(
     id: 'scan.single',                    // exactly the conformance.md id
     rules: const ['B-SC-1'],
     targets: const {TargetKind.f, TargetKind.e, TargetKind.p},
     run: (ctx) async {
       // Drive the public API; assert with expect; leave nothing running.
       // ctx.fake is the installed FakeBle (F only) with the OBC-CONF peer already added.
     },
   );
   ```

2. Register it: one line in `lib/src/scenarios.dart`.

That is all: `test/conformance_test.dart` runs every registered scenario on F and checks the id is
a row of conformance.md and every ⚑ name is an api.md §2.1 field.

Rules for scenario bodies:
- **Always `await expectLater(...)` for async matchers** (`throwsA` on a future, `emits`,
  `completion`, …). Never use them with a bare `expect`: the check then runs after the body has
  finished, outside the harness, and hangs or fails the outer test instead of the scenario.
- Use `Future.delayed` for waits; on F it runs on fake time.
- Leave nothing running: cancel subscriptions, stop scans, disconnect.
