# ADR-0009 · Public API of the testing package, central side

Status: **accepted (maintainer, 2026-12-10)** · Date: 2026-12-10 · Tasks: T-215a, T-216a, T-216b ·
Spec: api.md §10.2

## Context
G1 left `one_ble_connect_testing` (§10) for Phase 2; after G1 it needs an ADR and approval. The
conformance suite's F target (conformance.md "F fixture") and app developers' unit tests both need
a fake backend that scripts the adapter, permissions, native errors, timing and the capability
profile, plus a virtual peripheral that mirrors the Bumble peer's `OBC-CONF`. The peripheral role,
L2CAP, background and accessory fakes (T-215b) are not decided here: they get ADR-0010 and
api.md §10.3 before T-215b starts.

## Decision (proposed)
Adopt api.md §10.2. Key choices:
1. **Fake at the bridge.** `FakeBle` implements every central `BlePlatform` method and event of
   T-201a and produces the bridge's own shapes (`PlatformErrorDetails` with code / nativeCode /
   nativeName / nativeDomain / permissions, `PlatformAdapterState`, `misconfiguration`, `scanId`,
   handles). The real core runs on top, so tests exercise the real queue, timeouts and error mapping.
2. **Dependencies**: `one_ble_connect` and `one_ble_connect_platform_interface` only (own packages,
   no third-party dependency).
3. **Clean start and time.** `install({FakeProfile? profile, now, random})` (null profile =
   `android34`) registers the fake and resets the core singletons. Time comes from the core's
   injectable clock and every delay is a `Timer`, so `fake_async` controls fake latencies and core
   timeouts alike; `random` seeds reconnect jitter. Without `now` the clock is `DateTime.now` (not
   faked); the spec gives the `fake_async` clock recipe.
4. **Knobs.** Native adapter state; `simulateIosResetting()` (emits `unknown`, as the iOS plugin
   does); per-permission check state with a separate request outcome; `misconfiguration` text;
   location services (default on); the requestEnable outcome; `failNext(operation, kind:,
   nativeCode:, nativeName:, nativeDomain:, times: 1, permissions:, device:)` (null domain = the
   profile's: "gatt" on Android, "CBATTErrorDomain" on iOS) where operation is a
   `BlePlatform` method name (unknown → `ArgumentError`) and `FakeErrorKind` mirrors
   `PlatformErrorCode`; `failScan` for asynchronous scan failures; `delayNext` and `setLatency`;
   recorded `calls`.
5. **Virtual peripherals.** The advertisement reuses `AdvertiseData` for advertising data and scan
   response, plus solicited UUIDs, PHYs, public address, interval and connectable / extended;
   `rawBytes` are built with the helpers' `encodeAdvertisingData` (ADR-0008). Also `maxMtu`,
   `advertising`, `systemConnected`, per-peripheral `bonded` and `bondOutcome` (bonded /
   fallsBackToNone / noAnswer). Attributes reuse `CharacteristicProperties` and `GattPermissions`;
   handlers throw `VirtualAttError(GattStatus)`; `notify` is on the characteristic; `onCccdWrite`
   lets a test notify before the CCCD write completes. `VirtualPeripheral.conformancePeer()` (id has a
   default) is OBC-CONF with the same control-point command table as the Bumble peer.
6. **Profiles.** `FakeProfile` constants per Android API level / iOS version carry every §2.1
   capability and the OS behaviours listed in api.md §10.2 (MTU rules, native scan throttle,
   location services, iOS explicit indicate and read/notify race, iBeacon withholding, bond support).
   Capability overrides use `copyWith(capabilities: {name: value})` keyed by §2.1 names (unknown name
   or wrong type → `ArgumentError`): a map, so nullable capabilities can be set to `null` and the
   T-201b/c fields need no signature change. Behaviours are typed `copyWith` parameters.

## Consequences
- The core needs an internal (`@internal`, not exported) entry point for the testing package to reset
  its singletons and inject clock and random; T-203 / T-215a add it. Apps never see it.
- A [F] pass proves the core's logic against scripted OS behaviour, not the OS. Native mappings (e.g.
  iOS `resetting` → `unknown`) are tested in the platform packages and on E/P.
- `FakeErrorKind` must track `PlatformErrorCode`; a unit test enforces the one-to-one names.
- `CharacteristicProperties` cannot express broadcast, signed writes or extended properties on a
  virtual characteristic. Accepted: no scenario needs them.
- **[F] scenarios that need the T-215b addendum (ADR-0010)** — checked against every [F] row of
  conformance.md:
  - `adapter.off.teardown`: its advertising, server and L2CAP parts (scan and session parts are
    scriptable now; the scenario is green only after T-215b);
  - `l2cap.closeWithSession`, `l2cap.publish`;
  - every `peripheral.*` [F] scenario: `addService`, `addService.serial`, `includedServices`,
    `staticValue`, `removeService`, `serverStates`, `read`, `write`, `encrypted`, `noListener`,
    `doubleRespond`, `iosBatch`, `notify`, `indicate.confirm`, `subscriptions`, `iosLimits`,
    `advertise`, `advertise.options`, `advertise.update`, `advertise.timeout`,
    `advertise.scanResponse`, `advertise.multipleSets`, `advertise.tooLarge`, `centralConnections`;
  - `background.stopScan`, `background.startScan.iosFilter`, `background.disableRestoration`,
    `background.startForegroundService`, `background.stopForegroundService`;
  - `accessory.pick`, `accessory.listRemove`;
  - `central.systemConnectionEvents` on Android *with* a CDM association (the iOS branch and the
    Android "no association → `BleNotSupported`" branch are scriptable now);
  - `security.removeBond` on Android 36: the "no CDM association → `BleNotSupported`" branch (the
    central fake assumes an association, so only the success branch and iOS are covered on F).

  Every other [F] scenario (adapter, scan, central, connect, reconnect, queue, gatt, link, security,
  cancellation, logs, errors, and both harness assertions) can be scripted with §10.2. T-216a needs
  only this ADR. T-216b already depends on T-213a and T-214, which depend on T-215b, so its full
  sweep runs after ADR-0010 is implemented.

## Open questions for the maintainer
- **Q-a Profile set.** `android24, android30, android31, android33, android34, android36, ios13, ios17,
  ios18`. Add or drop versions?
- **Q-b Determinism defaults.** The iOS read/notify race (B-GR-2) is opt-in (default off), and the
  Android native scan throttle defaults to `silent`. Keep these defaults?
- **Q-c Error-kind enum.** `FakeErrorKind` duplicates the bridge's `PlatformErrorCode` so app tests
  don't import the platform interface. Alternative: re-export `PlatformErrorCode` from the testing
  package. Proposal: keep `FakeErrorKind`.

## Maintainer answers (2026-12-10)
- Approved as written. Q-a profile set, Q-b determinism defaults and Q-c `FakeErrorKind`: keep as proposed.
- 2026-12-10 (PR #18): read-only getters and value equality listed in api.md's amendment above §7 approved.
