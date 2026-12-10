## Unreleased

- Conformance runner (T-216a): scenarios by id or id prefix against a target (F now), pass / fail /
  skip report, harness assertions `errors.noLeak` and `harness.cleanup`, ⚑ capability gate.
- First scenario: `logs.level` (B-LG-1); on the public `BleAdapter.logs` / `logLevel` since T-204a.
- T-204a: `adapter.state.initial`, `adapter.state.getter`, `adapter.state.iosResetting`,
  `adapter.capabilities.refresh`, `adapter.capabilities.values`, `adapter.requestEnable`,
  `adapter.openSettings`, `errors.unsupportedEarly`.
- T-205a: `scan.single`, `scan.secondListen`, `scan.timeout`, `scan.isScanning`,
  `scan.filter.service`, `.name`, `.namePrefix`, `.manufacturer`, `.serviceData`, `.deviceIds`,
  `.or`, `.address`, `scan.advertisement.parse`, `adapter.state.unknownWait`,
  `adapter.state.unknownUnauthorized`; the scan half of `adapter.locationOff*`. The runner checks
  `isScanning` last value `false` after every scenario on every target; `ScenarioContext.now`.
- T-205b: `scan.duplicates`, `scan.throttle.wait`, `scan.throttle.fail`, `scan.throttle.native`,
  `scan.nativeFailure`, `scan.unsupportedOption`, `scan.mode.hint`; `scan.single` listens with
  `allowDuplicates: true` (its "still running" check counts repeated reports, which de-dup now drops).
- T-206a: `connect.basic`, `connect.options`, `connect.states`, `connect.sameId`, `connect.timeout`,
  `connect.cancel`, `connect.cancelNoop`, `connect.failure`, `connect.mtuFailureNonFatal`,
  `connect.discoveryFailure`, `connect.disconnect.idempotent`, `logs.record`. `harness.cleanup` in
  the runner also checks that `BleCentral.sessions` is empty after every scenario.

## 1.0.0-alpha.0

- Unpublished Phase 0 skeleton (internal package, never published).
