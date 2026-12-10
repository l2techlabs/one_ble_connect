## 1.0.0-alpha.0

- Unpublished. Central-side fake (T-215a, api.md §10.2): `FakeBle` (every central bridge method and event, scripted adapter, permissions, native errors, latency), `FakeProfile` (Android 24–36, iOS 13–18), `VirtualPeripheral` with `VirtualPeripheral.conformancePeer()`. Peripheral-role, L2CAP, background and accessory fakes follow in T-215b. Must be used with the exactly matching `one_ble_connect` version.
- T-205a: the native scan-throttle window timers are tracked for the conformance F target's cleanup check (not exported; no API change).
- T-205b: iOS profiles without duplicates report a device again when its advertisement changes (ios.md), not only once per scan.
- T-206a: a link drop sends the `disconnected` event before the operations in flight fail, as native orders events and replies (ble_api.dart).
