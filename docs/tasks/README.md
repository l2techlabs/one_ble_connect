# Task index (Phases 2–9)

Generated from the Phase 1 breakdown (T-106). Each task has a file `T-xxx.md`. Order inside a phase follows Depends.
Android and iOS tasks of one phase may run in parallel worktrees.

| Task | Phase | Area | Title | Depends |
|---|---|---|---|---|
| [T-201](T-201.md) | 2 | Core | Platform interface + Pigeon schemas | T-103 |
| [T-202](T-202.md) | 2 | Core | Models: DeviceId, BleUuid, errors, capabilities, enums | T-201 |
| [T-203](T-203.md) | 2 | Core | Clock, timers and logging | T-202 |
| [T-204](T-204.md) | 2 | Core | BleAdapter: states, permissions, prepare, capabilities | T-203 |
| [T-205](T-205.md) | 2 | Core | Scanning: Dart-side filters, de-dup, throttle guard, single scan | T-204 |
| [T-206](T-206.md) | 2 | Core | Sessions: connect, cancel, state machine, multi-device | T-205 |
| [T-207](T-207.md) | 2 | Core | Per-session operation queue, timeouts, busy retry | T-206 |
| [T-208](T-208.md) | 2 | Core | GATT client: discovery, logical handles, read/write, descriptors, services changed | T-207 |
| [T-209](T-209.md) | 2 | Core | Subscriptions | T-208 |
| [T-210](T-210.md) | 2 | Core | writeLarge, reliableWrite, cancellation | T-209 |
| [T-211](T-211.md) | 2 | Core | Reconnect policies | T-210 |
| [T-212](T-212.md) | 2 | Core | Link parameters and security | T-207 |
| [T-213](T-213.md) | 2 | Core | Peripheral role: server, requests, notify, advertising | T-204 |
| [T-214](T-214.md) | 2 | Core | L2CAP, accessories and background API surface (Dart side) | T-206 |
| [T-215](T-215.md) | 2 | Testing | one_ble_connect_testing: FakeBle, VirtualPeripheral, capability simulation | T-201 |
| [T-216](T-216.md) | 2 | Conformance | Conformance runner; all [F] scenarios green | T-215 |
| [T-217](T-217.md) | 2 | Helpers | SIG UUID names, ByteReader/ByteWriter | T-202 |
| [T-218](T-218.md) | 2 | Helpers | Advertisement parser; iBeacon, Eddystone, AltBeacon | T-217 |
| [T-219](T-219.md) | 2 | Helpers | Profile codecs: Battery, Device Information, Heart Rate, Environmental Sensing, … | T-217 |
| [T-220](T-220.md) | 2 | Example | Example app UI in demo mode (scanner, explorer, peripheral simulator) | T-216 |
| [T-221](T-221.md) | 2 | Infra | Coverage gate >= 90% for core in tool/verify | T-216 |
| [T-301](T-301.md) | 3 | Bench | Bumble conformance peer: peripheral role (Appendix C) | T-004 |
| [T-302](T-302.md) | 3 | Bench | Bumble scripted central role | T-301 |
| [T-303](T-303.md) | 3 | Bench | Emulator harness in CI (tool/bench android-emulator <group>) | T-302, T-006 |
| [T-304](T-304.md) | 3 | Bench | Real-radio harness (USB dongle) + manual checklist template | T-007 |
| [T-305](T-305.md) | 3 | Bench | Bench proof: three injected bugs caught | T-303 |
| [T-401](T-401.md) | 4 | Android | Permissions and adapter state | T-204, T-303 |
| [T-402](T-402.md) | 4 | iOS | Authorization and adapter state | T-204 |
| [T-403](T-403.md) | 4 | Android | Scanning with filters, modes, throttle | T-401 |
| [T-404](T-404.md) | 4 | iOS | Scanning | T-402 |
| [T-405](T-405.md) | 4 | Android | Connect, disconnect, multi-device | T-403 |
| [T-406](T-406.md) | 4 | iOS | Connect, disconnect, multi-device | T-404 |
| [T-407](T-407.md) | 4 | Android | GATT client: discover, read, write, notify, indicate, descriptors | T-405 |
| [T-408](T-408.md) | 4 | iOS | GATT client | T-406 |
| [T-409](T-409.md) | 4 | Android | MTU, RSSI, flow control for large writes | T-407 |
| [T-410](T-410.md) | 4 | iOS | MTU, RSSI, write-without-response flow control | T-408 |
| [T-411](T-411.md) | 4 | Android | Native unit tests (JUnit) with wrapped OS classes | T-409 |
| [T-412](T-412.md) | 4 | iOS | Native unit tests (XCTest) in tool/verify | T-410 |
| [T-413](T-413.md) | 4 | iOS | SwiftPM + CocoaPods packaging check, privacy manifest | T-412 |
| [T-414](T-414.md) | 4 | Example | Scanner and device explorer against real devices | T-409, T-410 |
| [T-415](T-415.md) | 4 | Release | Verified publisher, dry-run, tag-triggered publish workflow | T-414 |
| [T-416](T-416.md) | 4 | Release | Gate G2: 1.0.0-alpha.1 checklist | T-415 |
| [T-501](T-501.md) | 5 | Android | Reconnect (system policy), extended scan, PHY, priority, reliable write, services changed | T-416 |
| [T-502](T-502.md) | 5 | iOS | Reconnect (system policy), services changed, system connection events | T-416 |
| [T-503](T-503.md) | 5 | Android | Bonding, bonded and system-connected devices | T-501 |
| [T-504](T-504.md) | 5 | iOS | System-connected and known devices; OS-driven pairing recipe | T-502 |
| [T-505](T-505.md) | 5 | Android | Background scan (PendingIntent) + headless callback isolate | T-501 |
| [T-506](T-506.md) | 5 | Android | Optional connectedDevice foreground service | T-505 |
| [T-507](T-507.md) | 5 | iOS | Background scan and state restoration | T-502 |
| [T-508](T-508.md) | 5 | Android | L2CAP client | T-501 |
| [T-509](T-509.md) | 5 | iOS | L2CAP client | T-502 |
| [T-510](T-510.md) | 5 | Android | Companion Device Manager picker | T-503 |
| [T-511](T-511.md) | 5 | iOS | AccessorySetupKit picker (iOS 18+) | T-504 |
| [T-512](T-512.md) | 5 | Release | Gate G2: 1.0.0-alpha.2 | T-511 |
| [T-601](T-601.md) | 6 | Android | GATT server | T-512 |
| [T-602](T-602.md) | 6 | iOS | GATT server | T-512 |
| [T-603](T-603.md) | 6 | Android | Advertising: legacy, scan response, extended, periodic, sets | T-601 |
| [T-604](T-604.md) | 6 | iOS | Advertising (name + UUIDs) | T-602 |
| [T-605](T-605.md) | 6 | Android | L2CAP publishing; central connection events | T-603 |
| [T-606](T-606.md) | 6 | iOS | L2CAP publishing | T-604 |
| [T-607](T-607.md) | 6 | Example | Peripheral simulator screen; phone-to-phone test | T-605, T-606 |
| [T-608](T-608.md) | 6 | Release | Gate G2: 1.0.0-alpha.3 | T-607 |
| [T-701](T-701.md) | 7 | Example | Every public API reachable from the example UI | T-608 |
| [T-702](T-702.md) | 7 | Docs | README, Android and iOS setup guides, troubleshooting | T-608 |
| [T-703](T-703.md) | 7 | Docs | Cookbook: 20+ recipes compiled in CI | T-608 |
| [T-704](T-704.md) | 7 | Docs | dartdoc on 100% of the public API | T-608 |
| [T-705](T-705.md) | 7 | Docs | Migration guides (flutter_blue_plus, flutter_reactive_ble, universal_ble) | T-608 |
| [T-706](T-706.md) | 7 | Docs | Compact guide for AI coding assistants | T-702 |
| [T-707](T-707.md) | 7 | Release | Final API review (last chance for breaking changes); Gate G2: 1.0.0-beta.1 | T-701..T-706 |
| [T-801](T-801.md) | 8 | Test | Full conformance matrix on real hardware; soak and performance | T-707 |
| [T-802](T-802.md) | 8 | Test | Interop round with five commercial BLE products | T-707 |
| [T-803](T-803.md) | 8 | Release | Triage pre-release reports | T-707 |
| [T-804](T-804.md) | 8 | Audit | Originality audit + duplicate-code scan | T-707 |
| [T-805](T-805.md) | 8 | Audit | Security review; license and NOTICE check | T-707 |
| [T-806](T-806.md) | 8 | Release | pana full score; dry-run all 5 packages; Gate G2: 1.0.0-rc.1 | T-801..T-805 |
| [T-901](T-901.md) | 9 | Release | Release-candidate period (2 weeks, real calendar time) | T-806 |
| [T-902](T-902.md) | 9 | Release | Gate G3 and publish 1.0.0 | T-901 |
