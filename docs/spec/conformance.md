# Conformance scenarios

Status: **approved at G1 (2026-12-10)** · Task: T-105 · Implements PLAN.md §5 layer L2.

One shared suite (`packages/conformance`) runs the same scenarios against every backend. Each
scenario names the `behavior.md` rules it checks, where it runs, and in which phase it must pass.
A scenario passes on a platform, or is marked "not supported by platform" and must then throw the
`BleNotSupported` it names.

## Scope

L2 covers public API that reaches a backend. Pure-Dart value types and helpers — `BleUuid`
(`parse`, `short`, `fromBytes`, `toBytes`, `value`, `shortValue`), option/filter constructors,
the advertisement parser, beacon parsers, `ByteReader`/`ByteWriter` and profile codecs — are covered
by L1 unit tests and are exempt from L2.

## Setup

**Targets.** F = fake backend (CI, fake time). E = Android emulator + Bumble peer over netsim (CI).
P = real phone + Bumble on a USB dongle (bench). PP = phone ↔ phone. M = manual check (L7).
E* = stretch target, pending a spike that proves the emulator can advertise and serve GATT to a
Bumble central over netsim; until then P is required for those scenarios.
"iOS" / "Android" in a scenario means the P target on that OS, and on F the fake running with that
platform's capability profile.

**F fixture.** F runs against a `VirtualPeripheral` (`one_ble_connect_testing`) that mirrors the
peer's `OBC-CONF` service and control point attribute for attribute, plus a scripted virtual central
for the peripheral scenarios. The fake adapter scripts adapter state, permissions, native error codes
and the capability profile (Android API level or iOS), so F covers both platforms' branches.
Time is fake: timeouts, backoff and throttle windows are checked exactly.

**E image.** Android emulator system image API ≥ 31 (spike b used API 35 `google_apis`; pin the
exact image in the CI workflow). Exception: `adapter.locationOff` also runs on an API 30 image.

Exact UUIDs, properties, advertising payload and control-point bytes: `docs/spec/obc-conf.md` (single source for the virtual and the Bumble peer).

**Peer.** The Bumble conformance peer (PLAN Appendix C): service `OBC-CONF` with static read, echo,
512-byte long value, write-without-response sink with counter, notify counter, indicate, encrypted
characteristic, descriptors, control point, L2CAP echo. Extra requirements from this suite (Phase 3
builds them into the peer; PLAN.md is not changed here):
1. Two characteristics with the **same UUID** in `OBC-CONF` (for the `index` check in
   `gatt.discover.full`), and one included service.
2. A writable user descriptor (0x2901 or a vendor descriptor) next to the read-only ones.
3. Control point commands: disconnect now (with a chosen HCI reason); reject the next request with a
   chosen ATT error (e.g. 0x80); delay the next response; add/remove a service (services changed);
   restart advertising with different data; send a notification while a read is pending;
   reject connections (accept the link, then terminate it — see `connect.failure`).
4. Advertises on a **public** address (needed by `scan.filter.address`), connectable, legacy and
   (on request) extended.
5. Advertisement payload (legacy, 31 bytes max each). Advertising data: flags; complete list of
   128-bit service UUIDs = `OBC-CONF`; manufacturer data, company id 0xFFFF (reserved for testing)
   + bytes `01 02`; tx power level. Scan response: complete local name `OBC-CONF`; service data for
   16-bit UUID 0xFFF0 + bytes `AA BB`; 16-bit solicited service UUID 0xFFF1. Conformance scans are
   active, so filters and `scan.advertisement.parse` see both parts.
6. Multiple peers (`connect.multi`, `peripheral.notify` with `to:`): E runs three Bumble instances on
   netsim. P uses several advertising sets/addresses on one dongle if Bumble and the controller
   support it, else one dongle per peer. The bench has **0 dongles** today (STATUS "Blocked").
7. Central-role scripts (for `peripheral.*`): active scan + advertisement check; connect, discover,
   read (incl. long), write (incl. prepared long write and a multi-attribute prepared-write batch for
   `peripheral.iosBatch`), write without response; subscribe and record notifications/indications
   (with confirmation); pair (just works); L2CAP client to a published PSM; connect/disconnect on
   command (for `peripheral.centralConnections`).
8. Subscribe-mode characteristics: one supporting **both notify and indicate** and one
   **indicate-only** (for `gatt.subscribe.mode` and `gatt.subscribe.iosExplicitIndicate`).

**Capability-gated scenarios** (marked ⚑ with the capability). The bench and CI config record the
expected value of that capability for every target device. A scenario may skip only when the
recorded expectation is `false`; if the device reports a different value than recorded, or the
scenario skips while the expectation is `true`, it fails. A skip can never pass silently.

**Phase column.** `2 · n`: the F variant must pass in Phase 2; the E/P/PP/M targets in Phase n
(PLAN §6: 4 central essentials, 5 central advanced, 6 peripheral). A single number means the
scenario has only those targets.

## Harness assertions

Checked by the harness around **every** scenario on every target, not by one scenario. `errors.noLeak` sees only errors that escape the scenario (thrown or unhandled); an error the scenario catches it must assert by type — catching without asserting the type is a review reject.

| Id | Assertion | Rules | Targets | Phase |
|---|---|---|---|---|
| errors.noLeak | every error a scenario observes (future, stream, callback) is a `BleException`; no other exception type (sole exception: the Dart `StateError` in `scan.secondListen`) and no unhandled async error | B-ER-1 | F E P | 2 · 4 |
| harness.cleanup | after each scenario: no open sessions, no running scan, no advertising, `isScanning` last value `false` | B-CN-8, B-PS-7 | F E P | 2 · 4 |

---

## adapter
| Id | Scenario | Rules | Targets | Phase |
|---|---|---|---|---|
| adapter.state.initial | `states` emits current state first to each listener, then changes, de-duplicated | B-AD-1 | F E P | 2 · 4 |
| adapter.state.getter | `state` returns the current state without waiting for a change | B-AD-1 | F E P | 2 · 4 |
| adapter.state.iosResetting | iOS native `resetting` → `unknown` | B-AD-1 | F | 2 |
| adapter.state.unknownWait | op during `unknown` waits ≤ 2 s then fails `BlePoweredOff` (fake time: exactly 2 s) | B-AD-2 | F | 2 |
| adapter.state.unknownUnauthorized | op during `unknown`, state then becomes `unauthorized` → `BlePermissionDenied` | B-AD-2 | F | 2 |
| adapter.off.teardown | power off: scan errors `BlePoweredOff` and closes; `none` session → `closed`; `backoff` and `system` sessions → `reconnecting`; advertising `stopped(adapterOff)`; `serverStates` → `reset`, services cleared; open L2CAP channels close (on E only once E L2CAP works; F and M cover it until then) | B-AD-3 | F E M | 2 · 4 |
| adapter.prepare.misconfigured | missing permission / Info.plist key / target < 31 → `misconfigured`; other calls throw `BleMisconfigured` | B-AD-4 | F | 2 |
| adapter.prepare.ready | permissions granted, radio on → `ready` | B-AD-4 | F E P | 2 · 4 |
| adapter.prepare.states | scripted states → `permissionDenied`, `permissionPermanentlyDenied`, `poweredOff`, `unsupported`; `prepare()` never throws for them | B-AD-4 | F | 2 |
| adapter.permissions.details | `checkPermissions`/`requestPermissions` map scripted native states to `details` (native names, e.g. `BLUETOOTH_SCAN`) and `overall`, per role | B-AD-4 | F | 2 |
| adapter.permissions.androidDialog | Android `requestPermissions` shows the runtime dialog; grant → `granted` in `details`; deny twice → `permanentlyDenied` | — | M | 4 |
| adapter.permission.iosPrompt | iOS first request shows prompt and resolves | B-AD-5 | M | 4 |
| adapter.locationOff | Android 24–30 location off → `prepare()` `locationServicesOff`; `scan()` `BlePermissionDenied(['LOCATION_SERVICES'])` | B-AD-6 | F E(API 30) M | 2 · 4 |
| adapter.locationOff.scanForLocation | Android 31+ with `scanForLocation: true` and location off → same results as above; `false` → unaffected | B-AD-6 | F | 2 |
| adapter.capabilities.refresh | capabilities recomputed on poweredOn | B-LC-4 | F | 2 |
| adapter.capabilities.values | every reported capability equals the expected record for the target (F: the profile; E/P: the bench config record) | B-LC-4 | F E P | 2 · 4 |
| adapter.requestEnable | Android: system dialog, `true` if on afterwards (M); iOS → `BleNotSupported` (F, P) | B-ER-2 | F P M | 2 · 4 |
| adapter.openSettings | each `BleSettingsPage` opens the matching system screen (M); F: reaches the fake with the page, no error | — | F M | 2 · 4 |

## scan
| Id | Scenario | Rules | Targets | Phase |
|---|---|---|---|---|
| scan.single | second concurrent scan errors `BleScanInProgress`; restart after cancel | B-SC-1 | F E P | 2 · 4 |
| scan.secondListen | listening twice to the same `scan()` stream → `StateError` (Dart single-subscription contract; the one non-`BleException` the harness allows) | B-SC-2 | F | 2 |
| scan.timeout | stream closes normally at timeout | B-SC-2 | F E | 2 · 4 |
| scan.isScanning | `isScanning` emits the current value first; `true` when a scan starts, `false` after cancel and after timeout | B-SC-1, B-SC-2 | F E P | 2 · 4 |
| scan.filter.service | only devices with the service | B-SC-3 | F E P | 2 · 4 |
| scan.filter.name | exact name | B-SC-3 | F E P | 2 · 4 |
| scan.filter.namePrefix | name prefix | B-SC-3 | F E P | 2 · 4 |
| scan.filter.manufacturer | id, data prefix, mask | B-SC-3 | F E P | 2 · 4 |
| scan.filter.serviceData | value match and presence-only | B-SC-3 | F E P | 2 · 4 |
| scan.filter.deviceIds | only listed ids | B-SC-3 | F E P | 2 · 4 |
| scan.filter.or | two filters OR'd | B-SC-3 | F E | 2 · 4 |
| scan.filter.address | Android match on the peer's **public** address; iOS `BleNotSupported` | B-SC-8 | F E P | 2 · 4 |
| scan.duplicates | once per device; again on data change / after window; all with allowDuplicates | B-SC-4 | F E P | 2 · 4 |
| scan.iosBackgroundDuplicates | iOS in the background coalesces duplicates itself even with `allowDuplicates: true` | B-SC-4 | M | 4 |
| scan.throttle.wait | 6th start in 30 s: stream stays open and empty, native start delayed until allowed | B-SC-5 | F E | 2 · 4 |
| scan.throttle.fail | 6th start in 30 s with `fail` → `BleScanThrottled(retryAfter)`, close | B-SC-5 | F E | 2 · 4 |
| scan.throttle.native | native `SCAN_FAILED_SCANNING_TOO_FREQUENTLY` → `BleScanThrottled`, close. F only: Android usually throttles silently (no error, no results), so E/P cannot provoke it reliably | B-SC-5 | F | 2 |
| scan.nativeFailure | native error → one error event, close | B-SC-6 | F | 2 |
| scan.unsupportedOption | `legacyOnly`/`phy` where unsupported → `BleNotSupported` | B-SC-8 | F P | 2 · 4 |
| scan.mode.hint | every `ScanMode` is accepted on both profiles (hint, never an error) | B-SC-8 | F | 2 |
| scan.advertisement.parse | name, service and solicited UUIDs, manufacturer/service data, tx power, connectable match the peer; `rssi` in −127..+20; `timestamp` within the test window and non-decreasing; `rawBytes` equals the air bytes where `rawAdvertisementBytes`, else `null`; legacy advertisement → `primaryPhy` `le1M` and `secondaryPhy` `none` (api.md `AdvertisementPhy.none`); where the platform reports no PHYs (iOS, Android < 26) both `unknown` | — | F E P | 2 · 4 |
| scan.extended | ⚑ `extendedAdvertisingScan` — peer advertises extended → found | — | E P | 5 |
| scan.iosBackgroundPause | unfiltered foreground scan pauses in background, resumes | B-SC-7 | M | 4 |

## central (system devices)
| Id | Scenario | Rules | Targets | Phase |
|---|---|---|---|---|
| central.sessions | `sessions` lists open sessions; a session leaves the list when it reaches `closed` | B-CN-1, B-CN-5 | F E P | 2 · 4 |
| central.systemConnected | peer connected → `systemConnectedDevices` includes it (iOS with `withServices: [OBC-CONF]`); iOS with empty `withServices` → `BleInvalidArgument` | — | F E P | 2 · 5 |
| central.knownDevices | after the peer was seen, `knownDevices([peer, unknownId])` returns only the peer; no scan starts (`isScanning` stays `false`) | — | F E P | 2 · 5 |
| central.systemConnectionEvents | iOS: connect/disconnect events for the peer (filter by service and by id); Android without a CDM association → error event `BleNotSupported`, then close | B-ER-2 | F E P | 2 · 5 |
| central.systemConnectionEvents.oneFilter | two calls with the same filter share one native registration and both get the events; a call with another filter while it is active → error event `BleInvalidState`, then close, no native call; the last cancel stops native once | B-CN-11 | F | 2 · 5 |

## connect
| Id | Scenario | Rules | Targets | Phase |
|---|---|---|---|---|
| connect.basic | connect → connected, MTU + discovery done | B-CN-2 | F E P | 2 · 4 |
| connect.options | `discover: false` → connect completes after the link, `gatt` is `null`, a later `discover()` works; `requestMtu: false` → Android `mtu` stays 23 (iOS: `mtu` per its formula, no request) | B-CN-2 | F E P | 2 · 4 |
| connect.states | `states`: `connecting → connected → disconnecting → closed` on `disconnect()`; `connected → reconnecting → connected` and `→ closed` on peer drop; `states` completes right after `closed` | B-CN-5 | F E P | 2 · 4 |
| connect.sameId | repeated/concurrent connect returns one session; first call's options win | B-CN-1 | F E | 2 · 4 |
| connect.timeout | peer not advertising → `BleTimeout(connect)`, also with `backoff` and `system` policies (the initial attempt always uses `timeout`); F: exactly at `timeout`; E/P: after ≥ `timeout` and ≤ `timeout` + 1 s | B-CN-3 | F E P | 2 · 4 |
| connect.cancel | `cancelConnect` → `BleCancelled` | B-CN-4 | F E | 2 · 4 |
| connect.cancelNoop | `cancelConnect(id)` with nothing pending → completes, no error, no native call | B-CN-4 | F | 2 |
| connect.failure | any link drop before `connect()` completes → `BleConnectionFailed` with `nativeCode` set (value recorded, not pinned); no session in `sessions`. Peer script `reject-connection`: Bumble accepts the link and terminates it within 100 ms with HCI reason 0x13, before the ATT MTU exchange. Refines B-CN-3 (G1 Q1) | B-CN-3 | F E | 2 · 4 |
| connect.mtuFailureNonFatal | MTU request fails → still connected | B-CN-2 | F | 2 |
| connect.discoveryFailure | discovery fails → connect fails, link closed | B-CN-2 | F | 2 |
| connect.disconnect.idempotent | disconnect twice → one `closed` | B-CN-8 | F E P | 2 · 4 |
| connect.peerDisconnect | control point "disconnect now" → `closed`, pending ops `BleDisconnected` in order | B-CN-6, B-Q-4 | F E P | 2 · 4 |
| connect.multi | three peers at once (see Peer: multiple peers), independent queues | B-CN-10 | F E P | 2 · 4 |
| connect.androidGattClosed | every `BluetoothGatt` opened is closed exactly once: a counter exposed only in debug builds (opened, closed, double-close) is read by the test after connect/disconnect/peer-drop/reconnect cycles | B-CN-9 | E | 4 |
| connect.hotRestart | hot restart closes native links | B-LC-3 | M | 4 |

## reconnect
| Id | Scenario | Rules | Targets | Phase |
|---|---|---|---|---|
| reconnect.backoff | peer drops; attempt n starts after a delay within [0.8, 1.2] × min(`initialDelay` × `factor`^n, `maxDelay`) (F: seeded RNG, exact); reconnect restores subs + handles; no native attempt after `disconnect()` | B-CN-6, B-GD-2, B-NT-4 | F E P | 2 · 5 |
| reconnect.backoff.maxAttempts | gives up → `closed` | B-CN-6 | F | 2 |
| reconnect.system | OS pending connect; peer returns later → connected | B-CN-6 | E P | 5 |
| reconnect.queuedOps | ops issued while reconnecting run after reconnect; an op queued longer than its timeout still succeeds (timeout starts when it runs) | B-CN-7 | F E | 2 · 5 |
| reconnect.queuedOps.closed | ops queued while reconnecting fail `BleDisconnected` when the session closes (`maxAttempts` reached or `disconnect()`) | B-CN-7 | F | 2 |
| reconnect.adapterCycle | adapter off/on with backoff session → reconnects | B-AD-3 | F M | 2 · 5 |

## queue
| Id | Scenario | Rules | Targets | Phase |
|---|---|---|---|---|
| queue.fifo | 50 mixed ops complete in call order | B-Q-1 | F E P | 2 · 4 |
| queue.timeoutDisconnects | peer delays a read past timeout → `BleTimeout`; queued ops fail `BleDisconnected` in order; session disconnects | B-Q-2, B-Q-4 | F E P | 2 · 4 |
| queue.timeoutPerChunk | `writeLarge` and `reliableWrite` whose total time exceeds the timeout succeed (timeout is per chunk/step); one delayed chunk → `BleWriteIncomplete(cause: BleTimeout)` and the session disconnects | B-Q-2, B-WL-1 | F | 2 |
| queue.timeoutOverride | per-call `timeout` overrides `operationTimeout` both ways (shorter call timeout fires; longer one lets a delayed response through) | B-Q-2 | F E P | 2 · 4 |
| queue.timeoutExceptions | MTU / bond timeout fails only the call | B-Q-2 | F | 2 |
| queue.failureContinues | GATT error does not block next op | B-Q-3 | F E P | 2 · 4 |
| queue.busyRetry | busy retried 3× (10, 50, 200 ms) then `BleBusy` | B-Q-5 | F | 2 |
| queue.holdDuringLarge | ops after writeLarge wait for it | B-Q-6 | F E P | 2 · 4 |

## gatt
| Id | Scenario | Rules | Targets | Phase |
|---|---|---|---|---|
| gatt.discover.full | database matches the peer: included service, descriptors, and the two same-UUID characteristics with `index` 0 and 1; `service(uuid, index: 1)` finds a second same-UUID service (F only: the peer has none), a missing uuid/index → `null`; `characteristic(service:, id:)` for a missing one → `BleGattNotFound` | B-GD-1, B-GD-2 | F E P | 2 · 4 |
| gatt.discover.concurrent | two discover() share one | B-GD-1 | F | 2 |
| gatt.handle.stale | handle after close → `BleGattNotFound` | B-GD-2 | F E | 2 · 4 |
| gatt.servicesChanged | control point changes services → event, stale ops fail, rediscover works | B-GD-3 | F E P | 2 · 5 |
| gatt.servicesChanged.queued | ops queued on a removed attribute when services change fail `BleGattNotFound`; ops on kept attributes run | B-GD-3 | F | 2 |
| gatt.servicesChanged.unsupported | `capabilities.servicesChangedEvent` false (Android API 30 profile) → `servicesChanged` emits `BleNotSupported`, then closes | B-ER-2 | F | 2 |
| gatt.read.static | static value read (fake: from the virtual peripheral) | — | F | 2 |
| gatt.read.static.device | static value read from the peer | B-GR-1 | E P | 4 |
| gatt.read.long | 512-byte value returned whole (fake) | — | F | 2 |
| gatt.read.long.device | 512-byte value returned whole, long read done by the OS | B-GR-1 | E P | 4 |
| gatt.read.notifyRace | iOS: read pending on a subscribed characteristic while the peer notifies → read completes with **either** the read or the notified value, and the subscriber still receives the notified value | B-GR-2 | P | 4 |
| gatt.write.withResponse | echo round trip | B-GW-1 | F E P | 2 · 4 |
| gatt.write.long | value > MTU via long write, echoed whole | B-GW-1 | F E P | 2 · 4 |
| gatt.write.withoutResponse.tooLong | → `BleInvalidArgument` | B-GW-2 | F | 2 |
| gatt.error.status | control point: reject next write with ATT 0x80 → `BleGattError` with `status == GattStatus.application(0x80)`, `isSecurity` false, `nativeCode` set | B-ER-1, B-Q-3 | F E P | 2 · 4 |
| gatt.writeLarge.integrity | 64 KiB to sink in chunks of `maxWriteLength`, and again with an explicit `chunkSize` (chunks of exactly that size, last one shorter); order kept, progress monotonic and ends at total | B-WL-1 | F | 2 |
| gatt.writeLarge.integrity.device | 64 KiB to sink both write types; sink counter and checksum match; progress monotonic; throughput **recorded** (no threshold in 1.0) | B-WL-1, B-WL-2 | E P | 4 |
| gatt.writeLarge.cancel | cancellation between chunks → `BleWriteIncomplete(cause: BleCancelled)` | B-WL-1 | F E | 2 · 4 |
| gatt.subscribe.notify | 1,000 counter values at the peer's max rate: received sequence equals the peer's sent counter log, in order, none lost | B-NT-1, B-NT-3 | F E P | 2 · 4 |
| gatt.subscribe.beforeCccd | values the peer sends before the CCCD write completes are not delivered to `values` | B-NT-1 | F | 2 |
| gatt.subscribe.indicate | indicate characteristic | B-NT-2 | F E P | 2 · 4 |
| gatt.subscribe.mode | `BleSubscription.mode` reports the effective mode: `auto` → `notify` on a notify+indicate characteristic, `indicate` on an indicate-only one | B-NT-2 | F E P | 2 · 4 |
| gatt.subscribe.iosExplicitIndicate | iOS: explicit `indicate` on a notify+indicate characteristic → `BleNotSupported` | B-NT-2 | F P | 2 · 4 |
| gatt.subscribe.shared | two subscriptions share CCCD; CCCD off after last cancel | B-NT-1 | F E | 2 · 4 |
| gatt.subscribe.modeConflict | different mode → `BleInvalidArgument` | B-NT-2 | F | 2 |
| gatt.subscribe.disconnect | policy `none`, peer drops → `values` emits `BleDisconnected` and closes | B-NT-4 | F E P | 2 · 4 |
| gatt.subscribe.invalid | char without notify → `BleInvalidArgument` | B-NT-5 | F | 2 |
| gatt.descriptor.rw | read/write user descriptor; CCCD write rejected | — | F E P | 2 · 4 |
| gatt.reliableWrite | Android commit and abort; iOS `BleNotSupported` before `body` runs | B-RW-1 | F E P | 2 · 5 |
| gatt.reliableWrite.misuse | Android: a session call other than `tx` inside `body` → `BleInvalidState`; `body` throws → abort, same error rethrown | B-RW-1 | F E | 2 · 5 |

## link
| Id | Scenario | Rules | Targets | Phase |
|---|---|---|---|---|
| link.mtu | `mtu` starts at 23, changes only via `mtuChanges`. Android < 34: `requestMtu` returns the negotiated value. Android 34+: 517 is negotiated once, a later `requestMtu` returns the current value without a new exchange. iOS: `mtu` == `maxWriteLength(withoutResponse)` + 3 and `requestMtu` returns it without a request | B-MTU-1 | F E P | 2 · 4 |
| link.maxWriteLength | `maxWriteLength(withoutResponse)` == `mtu` − 3 after negotiation; `withResponse` ≥ it; a write of exactly that length succeeds | B-MTU-1, B-GW-2 | F E P | 2 · 4 |
| link.rssi | readRssi returns an int in −127..+20 | B-RS-1 | F E P | 2 · 4 |
| link.priority | Android accepted; iOS `BleNotSupported` | B-PR-1 | F E P | 2 · 5 |
| link.phy | ⚑ `phy2M` — Android `setPreferredPhy` 2M then `readPhy` reports it; iOS `BleNotSupported`. F also: `BlePhy.unknown` as input → `BleInvalidArgument`; `leCoded` or `CodedPhyOption.s2`/`s8` where `phyCoded` is false → `BleNotSupported` | B-PR-1, B-ER-2 | F E P | 2 · 5 |

## security
| Id | Scenario | Rules | Targets | Phase |
|---|---|---|---|---|
| security.bond | Android: peer bonds → `bond()` completes `bonded`; bonding falls back to none → `BleGattError(isSecurity, insufficientAuthentication)`; no answer → `BleTimeout(bond)`, session kept | B-SE-1 | F | 2 |
| security.bond.android | bond → bonded; encrypted char readable after | B-SE-1 | P M | 5 |
| security.bondState | `bondStates` emits current first; Android `none → bonding → bonded`; `bondState` matches; iOS always `unknown` | — | F P | 2 · 5 |
| security.removeBond | Android: `removeBond()` → `none`, peer gone from `bondedDevices`; iOS → `BleNotSupported` | — | F P | 2 · 5 |
| security.insufficientAuth | F: peer answers insufficient authentication → `BleGattError(isSecurity)`, exactly one native read (no core retry). Android (E/P; the harness accepts the pairing consent dialog via UiAutomator, else the case moves to M): either `BleGattError(isSecurity)` or the OS starts pairing itself and the read then succeeds; both pass, a hang past the op timeout fails. iOS (P/M): OS starts pairing; accepted → read succeeds, refused → `BleGattError(isSecurity)` | B-SE-2 | F E P M | 2 · 5 |
| security.bondedList | Android list contains peer; iOS `BleNotSupported` | — | F P | 2 · 5 |

## l2cap
| Id | Scenario | Rules | Targets | Phase |
|---|---|---|---|---|
| l2cap.echo | open to peer PSM, echo 1 MiB in order | B-L2-1 | P | 5 |
| l2cap.closeWithSession | disconnect closes channel | B-L2-2 | F P | 2 · 5 |
| l2cap.publish | `publishL2cap` → PSM; virtual central connects; `close()` of the server closes its channels | B-L2-2 | F | 2 |
| l2cap.publish.device | phone publishes, peer connects, echo 1 MiB in order | B-L2-1 | P PP | 6 |

L2CAP has no E target yet (E* stretch once netsim CoC support is confirmed); P is required.

## peripheral
| Id | Scenario | Rules | Targets | Phase |
|---|---|---|---|---|
| peripheral.addService | services visible to the Bumble central | B-PS-1 | F E* P | 2 · 6 |
| peripheral.addService.serial | concurrent `addService` calls are serialised: one native add at a time, completions in call order | B-PS-1 | F | 2 |
| peripheral.includedServices | a service with an included service → the central sees the inclusion | B-PS-1 | F E* P | 2 · 6 |
| peripheral.staticValue | characteristic with `staticValue` → central reads it; no `readRequests` event | — | F E* P | 2 · 6 |
| peripheral.removeService | `removeService` → central sees the change (service gone after rediscovery); `clearServices` → none left | B-PS-1 | F E* P | 2 · 6 |
| peripheral.serverStates | `serverStates` emits `active`; adapter off → `reset`, services cleared; re-add after `active` works | B-AD-3 | F E* M | 2 · 6 |
| peripheral.read | read request answered; long read served by offsets | B-PS-2, B-PS-3 | F E* P | 2 · 6 |
| peripheral.write | write + prepared long write delivered whole; write-without-response → `responseNeeded` false, needs no `respond`, no 25 s `unlikelyError` path | B-PS-2, B-PS-3 | F E* P | 2 · 6 |
| peripheral.encrypted | `encryptedRead`/`encryptedWrite`: unpaired central gets insufficient authentication/encryption, pairs, then read/write work | — | F P M | 2 · 6 |
| peripheral.noListener | no listener → requestNotSupported | B-PS-2 | F | 2 |
| peripheral.doubleRespond | second respond → `BleInvalidState`; no answer → unlikelyError after 25 s | B-PS-2 | F | 2 |
| peripheral.iosBatch | iOS multi-attribute write batch: one request per attribute with shared `batch`; one OS answer after all are answered — first `fail` status, else success | B-PS-4 | F P | 2 · 6 |
| peripheral.notify | 1,000 notifications in order, never dropped; `to:` with one of two subscribed centrals → only that one receives; too long → `BleInvalidArgument` | B-PS-5 | F E* P | 2 · 6 |
| peripheral.indicate.confirm | Android confirm:true waits for the confirmation; iOS `BleNotSupported` | B-PS-5 | F E* P | 2 · 6 |
| peripheral.subscriptions | subscribe/unsubscribe events and `subscribers()` | — | F E* P | 2 · 6 |
| peripheral.iosLimits | iOS before any OS call → `BleNotSupported`: manufacturer/service data, a non-null option it cannot honour, a scan response, a second advertising set, reserved services, descriptors other than 0x2901/0x2904 | B-PS-6 | F P | 2 · 6 |
| peripheral.advertise | peer sees name/UUIDs/manufacturer data; stop idempotent; `stopped` reason | B-PS-7 | F E* P | 2 · 6 |
| peripheral.advertise.options | Android: `connectable: false` seen as non-connectable by the peer; `txPower` + `AdvertiseData.includeTxPower` → peer sees a tx power level; every non-null option is accepted or throws `BleNotSupported` exactly per its capability flag | B-PS-6, B-ER-2 | F E* P | 2 · 6 |
| peripheral.advertise.update | `AdvertisingSet.update` → `stopped` does not complete and the peer sees the new data within 2 s (iOS restarts advertising internally) | — | F E* P | 2 · 6 |
| peripheral.advertise.timeout | `AdvertiseOptions.timeout` → `stopped` completes `timeout` (Android: OS timeout; iOS: core timer stops it — G1 Q3) | B-PS-7 | F E* P | 2 · 6 |
| peripheral.advertise.scanResponse | Android: peer's active scan sees the scan response data; iOS `BleNotSupported` | B-PS-6 | F E* P | 2 · 6 |
| peripheral.advertise.multipleSets | Android: a second concurrent set is seen by the peer, or `BleResourceExhausted` once `maxAdvertisingSets` is reached; iOS `BleNotSupported` | B-PS-6 | F E* P | 2 · 6 |
| peripheral.advertise.tooLarge | data over the legacy/extended limit → `BleAdvertiseDataTooLarge(maxBytes)` | — | F E* P | 2 · 6 |
| peripheral.advertise.extended | ⚑ `extendedAdvertising`, `periodicAdvertising` — Android extended + periodic seen by the peer | — | E* P | 6 |
| peripheral.centralConnections | Android connect/disconnect events; iOS error event `BleNotSupported`, then close | B-ER-2 | F E* P | 2 · 6 |
| peripheral.phoneToPhone | phone A peripheral, phone B central: full read/write/notify loop | — | PP | 6 |

## background, accessory
| Id | Scenario | Rules | Targets | Phase |
|---|---|---|---|---|
| background.scan | filter with the peer's service: callback runs in a background isolate with the peer's results — with the app in the foreground and in the background (Android also after the process was killed); those results never appear on a `scan()` stream and `isScanning` stays `false` | B-BG-2 | P M | 5 |
| background.stopScan | `stopScan()` → callback no longer invoked; F: native registration removed | — | F P M | 2 · 5 |
| background.startScan.iosFilter | iOS: a filter without a service UUID → `BleInvalidArgument` before any native call | B-BG-4 | F | 2 |
| background.restoration | iOS relaunch restores session + subscription | B-BG-1 | M | 5 |
| background.disableRestoration | after `disableRestoration()` the next launch creates managers lazily and `restored` replays nothing | — | F M | 2 · 5 |
| background.fgs | Android FGS keeps session alive with screen off 10 min | B-BG-3 | M | 5 |
| background.startForegroundService | F plumbing: config reaches native, second call is a no-op; iOS: start and stop throw `BleNotSupported` | B-BG-4 | F | 2 |
| background.stopForegroundService | `stopForegroundService()` removes the notification; F: native service stopped; idempotent | — | F M | 2 · 5 |
| accessory.pick | CDM / AccessorySetupKit picker returns device; cancel → null | — | F M | 2 · 5 |
| accessory.listRemove | after a pick, `list()` contains the accessory; `remove()` → no longer listed | — | F M | 2 · 5 |

## cancellation, logs, errors, ordering, lifecycle
| Id | Scenario | Rules | Targets | Phase |
|---|---|---|---|---|
| cancellation.token | `BleCancellation`: `isCancelled` false → true on `cancel()`; `cancel()` idempotent; one token cancels the op it was given | B-WL-1 | F | 2 |
| cancellation.beforeStart | token cancelled before `writeLarge` is called → `BleCancelled`; no native write happens | B-WL-1 | F | 2 |
| logs.level | records only at/above level; off → none | B-LG-1 | F E P | 2 · 4 |
| logs.record | `BleLogRecord`: `time`, `level`, `category` set; `deviceId` set for session records; `error` set for failure records | B-LG-1 | F | 2 |
| errors.unsupportedEarly | unsupported feature fails before native call | B-ER-2 | F E P | 2 · 4 |
| ordering.isolate | peer notify counter at max rate while 50 reads run: every value and completion arrives on the test isolate; notify values strictly increasing; reads complete in call order; the merged event order equals the native-side event log | B-LC-1 | E P | 4 |
| lifecycle.lazyManager | iOS: checkPermissions/states create no manager | B-LC-2 | M | 4 |

---

## Questions for G1 — all answered 2026-12-10: proposals accepted

Resolved: Q1 accepted; Q2 `BleInvalidArgument`; Q3 core timer → `stopped(timeout)`; Q4 `BleNotSupported` on iOS; Q5 L1 exemption accepted; Q6 retags accepted; Q7 peer requirements built in Phase 3.

1. **connect.failure** pins "any link drop before `connect()` completes → `BleConnectionFailed`".
   This refines B-CN-3 ("link-level failure"). Accept, or name another error?
2. **Background scan filter on iOS** without a service UUID: which error? Proposal: `BleInvalidArgument`
   (api.md §8 and B-BG-2 do not say).
3. **`AdvertiseOptions.timeout` on iOS**: the scenario expects the core to run a timer and complete
   `stopped(timeout)`. B-PS-6 could instead read as "cannot honour → `BleNotSupported`". Which?
4. **`startForegroundService` / `stopForegroundService` on iOS**: unspecified. Proposal:
   `BleNotSupported` (STATUS marks it ➖).
5. **Scope**: value types and helpers are covered by L1, not L2 (see Scope). PLAN §5 says "every
   public API covered by at least one conformance scenario"; this reads it as "every API that reaches
   a backend".
6. **Retags in behavior.md** in this PR: B-AD-5, B-LC-2, B-LC-3 changed from [device] to [manual]
   (only checked by `adapter.permission.iosPrompt`, `lifecycle.lazyManager`, `connect.hotRestart`).
7. **Peer requirements** above go beyond PLAN Appendix C (same-UUID characteristics, public address,
   payload, multiple peers, extra control-point commands). Phase 3 builds them; PLAN.md is unchanged.
