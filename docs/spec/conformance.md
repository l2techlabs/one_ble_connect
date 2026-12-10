# Conformance scenarios

Status: **draft for G1** · Task: T-105 · Implements PLAN.md §5 layer L2.

One shared suite (`packages/conformance`) runs the same scenarios against every backend. Each
scenario names the `behavior.md` rules it checks and where it runs. A scenario passes on a platform
or is marked "not supported by platform" with the `BleNotSupported` it must throw instead.

**Targets.** F = fake backend (CI, fake time). E = Android emulator + Bumble peer over netsim (CI).
P = real phone + Bumble on USB dongle (bench). PP = phone ↔ phone. M = manual check.
**Peer**: the Bumble conformance peer (PLAN Appendix C): service `OBC-CONF` with static read,
echo, 512-byte long value, write-without-response sink with counter, notify counter, indicate,
encrypted characteristic, descriptors, control point, L2CAP echo.

| Phase | Group |
|---|---|
| 2 | Everything on F |
| 4 | adapter, scan, connect, gatt, mtu on E + P (Android) and P (iOS) |
| 5 | reconnect, security, phy, background, l2cap, accessory on E/P |
| 6 | peripheral on F, E (Bumble as central), PP |

---

## adapter
| Id | Scenario | Rules | Targets |
|---|---|---|---|
| adapter.state.initial | `states` emits current state first to each listener | B-AD-1 | F E P |
| adapter.state.unknownWait | op during `unknown` waits ≤ 2 s then fails `BlePoweredOff` | B-AD-2 | F |
| adapter.off.teardown | power off: scan errors, `none` session closes, backoff session → reconnecting, advertising stopped(adapterOff), server reset + services cleared | B-AD-3 | F E M |
| adapter.prepare.misconfigured | missing permission / Info.plist key / target < 31 → `misconfigured`; other calls throw `BleMisconfigured` | B-AD-4 | F |
| adapter.prepare.ready | permissions granted, radio on → `ready` | B-AD-4 | F E P |
| adapter.permission.iosPrompt | iOS first request shows prompt and resolves | B-AD-5 | M |
| adapter.locationOff | Android 24–30 location off → `locationServicesOff`; scan error | B-AD-6 | F M |
| adapter.capabilities.refresh | capabilities recomputed on poweredOn | B-LC-4 | F |
| adapter.requestEnable | Android dialog; iOS `BleNotSupported` | — | F M |

## scan
| Id | Scenario | Rules | Targets |
|---|---|---|---|
| scan.single | second concurrent scan errors `BleScanInProgress`; restart after cancel | B-SC-1 | F E P |
| scan.timeout | stream closes normally at timeout | B-SC-2 | F E |
| scan.filter.service | only devices with the service | B-SC-3 | F E P |
| scan.filter.name / namePrefix | exact and prefix | B-SC-3 | F E P |
| scan.filter.manufacturer | id, data prefix, mask | B-SC-3 | F E P |
| scan.filter.serviceData | value match and presence-only | B-SC-3 | F E P |
| scan.filter.deviceIds | only listed ids | B-SC-3 | F E P |
| scan.filter.or | two filters OR'd | B-SC-3 | F E |
| scan.filter.address | Android match; iOS `BleNotSupported` | B-SC-8 | F E P |
| scan.duplicates | once per device; again on data change / after window; all with allowDuplicates | B-SC-4 | F E P |
| scan.throttle.wait / fail | 6th start in 30 s waits or errors `BleScanThrottled` | B-SC-5 | F E |
| scan.nativeFailure | native error → one error event, close | B-SC-6 | F |
| scan.unsupportedOption | `legacyOnly`/`phy` where unsupported → `BleNotSupported` | B-SC-8 | F P |
| scan.advertisement.parse | name, UUIDs, manufacturer/service data, tx power, connectable match the peer | — | F E P |
| scan.extended | peer advertises extended → found (Android 26+, iOS if supported) | — | E P |
| scan.iosBackgroundPause | unfiltered foreground scan pauses in background, resumes | B-SC-7 | M |

## connect
| Id | Scenario | Rules | Targets |
|---|---|---|---|
| connect.basic | connect → connected, MTU + discovery done | B-CN-2, B-CN-5 | F E P |
| connect.sameId | repeated/concurrent connect returns one session | B-CN-1 | F E |
| connect.timeout | unreachable device → `BleTimeout(connect)` within timeout + tolerance | B-CN-3 | F E P |
| connect.cancel | `cancelConnect` → `BleCancelled` | B-CN-4 | F E |
| connect.failure | peer rejects → `BleConnectionFailed` with nativeCode | B-CN-3 | F E |
| connect.mtuFailureNonFatal | MTU request fails → still connected | B-CN-2 | F |
| connect.discoveryFailure | discovery fails → connect fails, link closed | B-CN-2 | F |
| connect.disconnect.idempotent | disconnect twice → one `closed` | B-CN-8 | F E P |
| connect.peerDisconnect | control point "disconnect now" → `closed`, pending ops `BleDisconnected` | B-CN-6, B-Q-4 | F E P |
| connect.multi | three peers at once, independent queues | B-CN-10 | F E P |
| connect.androidGattClosed | every BluetoothGatt closed once (native test) | B-CN-9 | E |
| connect.hotRestart | hot restart closes native links | B-LC-3 | M |

## reconnect
| Id | Scenario | Rules | Targets |
|---|---|---|---|
| reconnect.backoff | peer drops; attempts follow backoff schedule; reconnect restores subs + handles | B-CN-6, B-GD-2, B-NT-4 | F E P |
| reconnect.backoff.maxAttempts | gives up → `closed` | B-CN-6 | F |
| reconnect.system | OS pending connect; peer returns later → connected | B-CN-6 | E P |
| reconnect.queuedOps | ops issued while reconnecting run after reconnect | B-CN-7 | F E |
| reconnect.adapterCycle | adapter off/on with backoff session → reconnects | B-AD-3 | F M |

## queue
| Id | Scenario | Rules | Targets |
|---|---|---|---|
| queue.fifo | 50 mixed ops complete in call order | B-Q-1 | F E P |
| queue.timeoutDisconnects | peer delays a read past timeout → `BleTimeout`, session disconnects | B-Q-2 | F E P |
| queue.timeoutExceptions | MTU / bond timeout fails only the call | B-Q-2 | F |
| queue.failureContinues | GATT error does not block next op | B-Q-3 | F E P |
| queue.busyRetry | busy retried 3× then `BleBusy` | B-Q-5 | F |
| queue.holdDuringLarge | ops after writeLarge wait for it | B-Q-6 | F E |

## gatt
| Id | Scenario | Rules | Targets |
|---|---|---|---|
| gatt.discover.full | database matches the peer (incl. included services, descriptors) | B-GD-1 | F E P |
| gatt.discover.concurrent | two discover() share one | B-GD-1 | F |
| gatt.handle.stale | handle after close → `BleGattNotFound` | B-GD-2 | F E |
| gatt.servicesChanged | control point changes services → event, stale ops fail, rediscover works | B-GD-3 | F E P |
| gatt.read.static / long | static value; 512-byte value read whole | B-GR-1 | F E P |
| gatt.read.notifyRace | iOS read pending while subscribed (tolerated) | B-GR-2 | P |
| gatt.write.withResponse / long | echo round trip; > MTU value via long write | B-GW-1 | F E P |
| gatt.write.withoutResponse.tooLong | → `BleInvalidArgument` | B-GW-2 | F |
| gatt.writeLarge.throughput | 64 KiB to sink, counter matches, progress monotonic | B-WL-1, B-WL-2 | F E P |
| gatt.writeLarge.cancel | cancellation → `BleWriteIncomplete(cause: BleCancelled)` | B-WL-1 | F E |
| gatt.subscribe.notify | counter values in order, none lost | B-NT-1, B-NT-3 | F E P |
| gatt.subscribe.indicate | indicate characteristic | B-NT-2 | F E P |
| gatt.subscribe.shared | two subscriptions share CCCD; CCCD off after last cancel | B-NT-1 | F E |
| gatt.subscribe.modeConflict | different mode → `BleInvalidArgument` | B-NT-2 | F |
| gatt.subscribe.invalid | char without notify → `BleInvalidArgument` | B-NT-5 | F |
| gatt.descriptor.rw | read/write user descriptor; CCCD write rejected | — | F E P |
| gatt.reliableWrite | Android commit and abort; iOS `BleNotSupported` | B-RW-1 | F E P |

## link
| Id | Scenario | Rules | Targets |
|---|---|---|---|
| link.mtu | requestMtu returns negotiated; `mtu`/`mtuChanges` consistent | B-MTU-1 | F E P |
| link.rssi | readRssi returns a plausible value | B-RS-1 | F E P |
| link.priority | Android accepted; iOS `BleNotSupported` | B-PR-1 | F E P |
| link.phy | set/read PHY on Android where supported | B-PR-1 | E P |

## security
| Id | Scenario | Rules | Targets |
|---|---|---|---|
| security.bond.android | bond → bonded; encrypted char readable after | B-SE-1 | P M |
| security.insufficientAuth | encrypted char without bond → `BleGattError(isSecurity)` (iOS triggers OS pairing) | B-SE-2 | F P M |
| security.bondedList | Android list contains peer; iOS `BleNotSupported` | — | P |

## l2cap
| Id | Scenario | Rules | Targets |
|---|---|---|---|
| l2cap.echo | open to peer PSM, echo 1 MiB in order | B-L2-1 | P |
| l2cap.closeWithSession | disconnect closes channel | B-L2-2 | F P |
| l2cap.publish | phone publishes, peer connects, echo | B-L2-1 | P PP |

## peripheral
| Id | Scenario | Rules | Targets |
|---|---|---|---|
| peripheral.addService | services visible to the Bumble central | B-PS-1 | F E P |
| peripheral.read | read request answered; long read served by offsets | B-PS-2, B-PS-3 | F E P |
| peripheral.write | write + prepared long write delivered whole | B-PS-3 | F E P |
| peripheral.noListener | no listener → requestNotSupported | B-PS-2 | F |
| peripheral.doubleRespond | second respond → `BleInvalidState`; no answer → unlikelyError after 25 s | B-PS-2 | F |
| peripheral.iosBatch | iOS batch answered once | B-PS-4 | P |
| peripheral.notify | 1,000 notifications in order, never dropped; too long → `BleInvalidArgument` | B-PS-5 | F E P |
| peripheral.indicate.confirm | Android confirm:true waits; iOS `BleNotSupported` | B-PS-5 | F P |
| peripheral.subscriptions | subscribe/unsubscribe events and `subscribers()` | — | F E P |
| peripheral.iosLimits | forbidden advertise fields / descriptors → `BleNotSupported` | B-PS-6 | F P |
| peripheral.advertise | peer sees name/UUIDs/manufacturer data; stop idempotent; `stopped` reason | B-PS-7 | F E P |
| peripheral.advertise.extended | Android extended + periodic where supported | — | E P |
| peripheral.centralConnections | Android connect/disconnect events | — | E P |
| peripheral.phoneToPhone | phone A peripheral, phone B central: full read/write/notify loop | — | PP |

## background, accessory, logs, errors
| Id | Scenario | Rules | Targets |
|---|---|---|---|
| background.scan | PendingIntent / iOS background scan wakes callback isolate | B-BG-2 | M P |
| background.restoration | iOS relaunch restores session + subscription | B-BG-1 | M |
| background.fgs | Android FGS keeps session alive with screen off 10 min | B-BG-3 | M |
| accessory.pick | CDM / AccessorySetupKit picker returns device; cancel → null | — | M |
| logs.level | records only at/above level; off → none | B-LG-1 | F |
| errors.noLeak | every scenario failure is a `BleException` | B-ER-1 | F E P |
| errors.unsupportedEarly | unsupported feature fails before native call | B-ER-2 | F |
| ordering.isolate | events in native order on the calling isolate | B-LC-1 | E P |
| lifecycle.lazyManager | iOS: checkPermissions/states create no manager | B-LC-2 | M |
