# Task index (Phases 2–9)

Generated from the Phase 1 breakdown (T-106). Each task has a file `T-xxx.md`. Order inside a phase follows Depends.
Split tasks keep the original number with a letter suffix (`T-201a`, `T-201b`, …); new tasks at the head of a phase use `T-x00` (`T-400a`–`T-400c`, `T-700`).
Android and iOS tasks of one phase may run in parallel worktrees.

Conventions
- Every Phase 2 feature task adds its own [F] conformance scenarios to the runner from T-216a; T-216b is the final sweep.
- Platform tasks name their E/P/M scenarios. Real-phone runs and manual checks go to the STATUS lists and run in one batch at the phase gate.
- Gates (T-416, T-512, T-608, T-707, T-806, T-902) depend on every task of their phase and share one acceptance: STATUS batch, PLAN §7 checklist with evidence (incl. the duplicate-code scan), stop at G2/G3, publish or push a tag only after the maintainer's go-ahead.
- A phase's head tasks depend on the previous phase's last implementation tasks, not on its gate, so non-publishing work of the next phase can go on while a gate waits for the maintainer. Each gate depends on the previous gate, so publishing stays strictly in gate order.
- The Phase 3 bench proof is T-400c: it runs after T-401 because it breaks a real Android mapping.

| Task | Phase | Area | Title | Depends |
|---|---|---|---|---|
| [T-201a](T-201a.md) | 2 | Core | Platform interface + Pigeon: adapter, scan, central, session, GATT client | T-103 |
| [T-201b](T-201b.md) | 2 | Core | Platform interface + Pigeon: peripheral role (server, advertising) | T-201a |
| [T-201c](T-201c.md) | 2 | Core | Platform interface + Pigeon: L2CAP, background, accessory | T-201a |
| [T-202](T-202.md) | 2 | Core | Models: DeviceId, BleUuid, errors, capabilities, enums | T-201a |
| [T-203](T-203.md) | 2 | Core | Clock, timers and logging | T-202 |
| [T-215a](T-215a.md) | 2 | Testing | one_ble_connect_testing: central fake (FakeBle, VirtualPeripheral, capability profiles) | T-201a, T-202, T-203 |
| [T-215b](T-215b.md) | 2 | Testing | one_ble_connect_testing: virtual central, peripheral-role and L2CAP/background/accessory fakes | T-215a, T-201b, T-201c |
| [T-216a](T-216a.md) | 2 | Conformance | Conformance runner scaffold + first scenario | T-215a |
| [T-204a](T-204a.md) | 2 | Core | BleAdapter: states, capabilities, settings | T-203, T-216a |
| [T-204b](T-204b.md) | 2 | Core | BleAdapter: permissions, prepare, location | T-204a |
| [T-205a](T-205a.md) | 2 | Core | Scanning: single scan, timeout, filters, advertisement | T-204b |
| [T-205b](T-205b.md) | 2 | Core | Scanning: de-dup, throttle guard, failures, options | T-205a |
| [T-206a](T-206a.md) | 2 | Core | Sessions: connect, cancel, state machine | T-205b |
| [T-206b](T-206b.md) | 2 | Core | Central: sessions list, system-connected and known devices, connection events | T-206a |
| [T-207](T-207.md) | 2 | Core | Per-session operation queue, timeouts, busy retry | T-206a |
| [T-208a](T-208a.md) | 2 | Core | GATT client: discovery and logical handles | T-207 |
| [T-208b](T-208b.md) | 2 | Core | GATT client: read, write, descriptors, GATT errors | T-208a |
| [T-208c](T-208c.md) | 2 | Core | GATT client: services changed | T-208b |
| [T-209](T-209.md) | 2 | Core | Subscriptions | T-208c |
| [T-210](T-210.md) | 2 | Core | writeLarge, reliableWrite, cancellation | T-209 |
| [T-211](T-211.md) | 2 | Core | Reconnect policies | T-210 |
| [T-212a](T-212a.md) | 2 | Core | Link parameters: MTU, write length, RSSI, priority, PHY | T-207 |
| [T-212b](T-212b.md) | 2 | Core | Security: bonding, bond states, security errors | T-212a |
| [T-213a](T-213a.md) | 2 | Core | Peripheral role: GATT server and requests | T-204a, T-215b |
| [T-213b](T-213b.md) | 2 | Core | Peripheral role: notify, indicate, subscribers | T-213a |
| [T-213c](T-213c.md) | 2 | Core | Peripheral role: advertising | T-213a |
| [T-214](T-214.md) | 2 | Core | L2CAP, accessories and background API surface (Dart side) | T-206a, T-215b, T-216a |
| [T-217](T-217.md) | 2 | Helpers | SIG UUID names, ByteReader/ByteWriter | T-202 |
| [T-218](T-218.md) | 2 | Helpers | Advertisement parser; iBeacon, Eddystone, AltBeacon | T-217 |
| [T-219](T-219.md) | 2 | Helpers | Profile codecs: Battery, Device Information, Heart Rate, Environmental Sensing, … | T-217 |
| [T-216b](T-216b.md) | 2 | Conformance | Final [F] sweep: every [F] scenario green | T-204a, T-204b, T-205a, T-205b, T-206a, T-206b, T-207, T-208a, T-208b, T-208c, T-209, T-210, T-211, T-212a, T-212b, T-213a, T-213b, T-213c, T-214, T-218 |
| [T-220a](T-220a.md) | 2 | Example | Example app: demo mode + Scanner screen | T-205a, T-206a, T-215a |
| [T-220b](T-220b.md) | 2 | Example | Example app: Device explorer screen (demo mode) | T-220a, T-209, T-210, T-212a |
| [T-220c](T-220c.md) | 2 | Example | Example app: Peripheral simulator screen (demo mode) | T-220a, T-213b, T-213c |
| [T-221](T-221.md) | 2 | Infra | Coverage gate >= 90% for core in tool/verify | T-216b |
| [T-301](T-301.md) | 3 | Bench | Bumble conformance peer: peripheral role (Appendix C) | T-004 |
| [T-302](T-302.md) | 3 | Bench | Bumble scripted central role | T-301 |
| [T-303](T-303.md) | 3 | Bench | Emulator harness in CI (tool/bench android-emulator <group>) | T-302, T-006, T-216a |
| [T-304](T-304.md) | 3 | Bench | Real-radio harness (USB dongle) + manual checklist template | T-007, T-216a |
| [T-400a](T-400a.md) | 4 | Android | Native unit-test harness (JUnit) in tool/verify | T-201a |
| [T-400b](T-400b.md) | 4 | iOS | Native unit-test harness (XCTest) in tool/verify | T-201a |
| [T-401](T-401.md) | 4 | Android | Permissions and adapter state | T-204b, T-303, T-400a |
| [T-400c](T-400c.md) | 4 | Bench | Bench proof: three injected bugs caught | T-303, T-401 |
| [T-402](T-402.md) | 4 | iOS | Authorization and adapter state | T-204b, T-400b |
| [T-403](T-403.md) | 4 | Android | Scanning with filters, modes, throttle | T-401 |
| [T-404](T-404.md) | 4 | iOS | Scanning | T-402 |
| [T-405](T-405.md) | 4 | Android | Connect, disconnect, multi-device | T-403 |
| [T-406](T-406.md) | 4 | iOS | Connect, disconnect, multi-device | T-404 |
| [T-407a](T-407a.md) | 4 | Android | GATT client: discover, read, write, queue | T-405 |
| [T-407b](T-407b.md) | 4 | Android | GATT client: notify, indicate, descriptors | T-407a |
| [T-408a](T-408a.md) | 4 | iOS | GATT client: discover, read, write, queue | T-406 |
| [T-408b](T-408b.md) | 4 | iOS | GATT client: notify, indicate, descriptors | T-408a |
| [T-409](T-409.md) | 4 | Android | MTU, RSSI, flow control for large writes | T-407b |
| [T-410](T-410.md) | 4 | iOS | MTU, RSSI, write-without-response flow control; unsupported link calls | T-408b |
| [T-411](T-411.md) | 4 | Android | Remaining native unit-test coverage (JUnit) | T-409 |
| [T-412](T-412.md) | 4 | iOS | Remaining native unit-test coverage (XCTest) | T-410 |
| [T-413](T-413.md) | 4 | iOS | SwiftPM + CocoaPods packaging check, privacy manifest | T-400b |
| [T-414](T-414.md) | 4 | Example | Scanner and device explorer against real devices | T-409, T-410, T-220b |
| [T-415](T-415.md) | 4 | Release | Publish pipeline: dry-run, tag-triggered workflow (first publish manual) | T-413, T-414 |
| [T-416](T-416.md) | 4 | Release | Gate G2: `1.0.0-alpha.1` | T-400a, T-400b, T-400c, T-401, T-402, T-403, T-404, T-405, T-406, T-407a, T-407b, T-408a, T-408b, T-409, T-410, T-411, T-412, T-413, T-414, T-415, T-216b, T-219, T-220c, T-221, T-304, T-400c |
| [T-501a](T-501a.md) | 5 | Android | System reconnect and services changed | T-411 |
| [T-501b](T-501b.md) | 5 | Android | PHY, connection priority, extended-advertising scan | T-411 |
| [T-501c](T-501c.md) | 5 | Android | Reliable write | T-411 |
| [T-502](T-502.md) | 5 | iOS | System reconnect, services changed, system connection events | T-412 |
| [T-503](T-503.md) | 5 | Android | Bonding, bonded and system-connected devices | T-501a |
| [T-504](T-504.md) | 5 | iOS | System-connected and known devices; OS-driven pairing recipe | T-502 |
| [T-505a](T-505a.md) | 5 | Android | Background scan registration (PendingIntent) | T-501a |
| [T-505b](T-505b.md) | 5 | Android | Headless callback isolate for background scan results | T-505a |
| [T-506](T-506.md) | 5 | Android | Optional connectedDevice foreground service | T-505a |
| [T-507a](T-507a.md) | 5 | iOS | Background scan | T-502 |
| [T-507b](T-507b.md) | 5 | iOS | State restoration | T-507a |
| [T-508](T-508.md) | 5 | Android | L2CAP client | T-501a |
| [T-509](T-509.md) | 5 | iOS | L2CAP client | T-502 |
| [T-510](T-510.md) | 5 | Android | Companion Device Manager picker | T-503 |
| [T-511](T-511.md) | 5 | iOS | AccessorySetupKit picker (iOS 18+) | T-504 |
| [T-512](T-512.md) | 5 | Release | Gate G2: `1.0.0-alpha.2` | T-416, T-501a, T-501b, T-501c, T-502, T-503, T-504, T-505a, T-505b, T-506, T-507a, T-507b, T-508, T-509, T-510, T-511 |
| [T-601](T-601.md) | 6 | Android | GATT server | T-501b, T-501c, T-503, T-505b, T-506, T-508, T-510 |
| [T-602](T-602.md) | 6 | iOS | GATT server | T-504, T-507b, T-509, T-511 |
| [T-603a](T-603a.md) | 6 | Android | Advertising: legacy and scan response | T-601 |
| [T-603b](T-603b.md) | 6 | Android | Advertising: extended, periodic, multiple sets | T-603a |
| [T-604](T-604.md) | 6 | iOS | Advertising (name + UUIDs); peripheral connection events | T-602 |
| [T-605](T-605.md) | 6 | Android | L2CAP publishing; central connection events | T-603a |
| [T-606](T-606.md) | 6 | iOS | L2CAP publishing | T-604 |
| [T-607](T-607.md) | 6 | Example | Peripheral simulator on real devices; phone-to-phone test | T-603b, T-605, T-606, T-220c |
| [T-608](T-608.md) | 6 | Release | Gate G2: `1.0.0-alpha.3` | T-512, T-601, T-602, T-603a, T-603b, T-604, T-605, T-606, T-607 |
| [T-700](T-700.md) | 7 | Spec | API review: last naming and consistency pass | T-607 |
| [T-701](T-701.md) | 7 | Example | Every public API reachable from the example UI | T-700 |
| [T-702](T-702.md) | 7 | Docs | README, Android and iOS setup guides, troubleshooting | T-700 |
| [T-703a](T-703a.md) | 7 | Docs | Cookbook infrastructure + recipes 1–7 | T-700 |
| [T-703b](T-703b.md) | 7 | Docs | Cookbook recipes 8–14 | T-703a |
| [T-703c](T-703c.md) | 7 | Docs | Cookbook recipes 15–21 | T-703b |
| [T-704](T-704.md) | 7 | Docs | dartdoc on 100% of the public API | T-700 |
| [T-705a](T-705a.md) | 7 | Docs | Migration guide from flutter_blue_plus | T-700 |
| [T-705b](T-705b.md) | 7 | Docs | Migration guide from flutter_reactive_ble | T-700 |
| [T-705c](T-705c.md) | 7 | Docs | Migration guide from universal_ble | T-700 |
| [T-706](T-706.md) | 7 | Docs | Compact guide for AI coding assistants | T-702 |
| [T-707](T-707.md) | 7 | Release | Gate G2: `1.0.0-beta.1` | T-608, T-700, T-701, T-702, T-703a, T-703b, T-703c, T-704, T-705a, T-705b, T-705c, T-706 |
| [T-801](T-801.md) | 8 | Test | Full conformance matrix on real hardware; soak and performance | T-701, T-703c, T-704, T-705a, T-705b, T-705c, T-706 |
| [T-802](T-802.md) | 8 | Test | Interop round with five commercial BLE products | T-701, T-703c, T-704, T-705a, T-705b, T-705c, T-706 |
| [T-803](T-803.md) | 8 | Release | Triage pre-release reports | T-701, T-703c, T-704, T-705a, T-705b, T-705c, T-706 |
| [T-804](T-804.md) | 8 | Audit | Originality audit + duplicate-code scan | T-701, T-703c, T-704, T-705a, T-705b, T-705c, T-706 |
| [T-805](T-805.md) | 8 | Audit | Security review; license and NOTICE check | T-701, T-703c, T-704, T-705a, T-705b, T-705c, T-706 |
| [T-806](T-806.md) | 8 | Release | Gate G2: `1.0.0-rc.1` | T-707, T-801, T-802, T-803, T-804, T-805 |
| [T-901](T-901.md) | 9 | Release | Release-candidate period (2 weeks, real calendar time) | T-806 |
| [T-902](T-902.md) | 9 | Release | Gate G3: `1.0.0` | T-806, T-901 |
