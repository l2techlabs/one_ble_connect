# one_ble_connect_testing

Fake backend and scripted virtual devices so you can unit-test code that uses [one_ble_connect](https://pub.dev/packages/one_ble_connect) without Bluetooth hardware.

> **Stage: pre-alpha. Central side only** (peripheral role, L2CAP, background and accessory fakes come later).

`FakeBle` replaces the native side, so the real one_ble_connect core (queue, timeouts, error mapping) runs on top of it.

```dart
import 'package:fake_async/fake_async.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

void main() {
  tearDown(FakeBle.uninstall);

  test('reads the heart rate', () {
    fakeAsync((async) {
      final fake = FakeBle.install(
        profile: FakeProfile.ios18,
        now: () => async.getClock(DateTime(2026)).now(), // fully fake time
      );
      fake.addPeripheral(VirtualPeripheral(
        id: const DeviceId('hr-1'),
        services: [
          VirtualService(uuid: BleUuid.short(0x180d), characteristics: [
            VirtualCharacteristic(
              uuid: BleUuid.short(0x2a37),
              properties: const CharacteristicProperties(read: true, notify: true),
              value: const [0, 72],
            ),
          ]),
        ],
      ));
      fake.setLatency('connect', const Duration(milliseconds: 300));
      fake.failNext('readCharacteristic', kind: FakeErrorKind.gattError, nativeCode: 0x05);
      // … exercise your code, then async.elapse(…) and check fake.calls.
    });
  });
}
```

Knobs: `nativeAdapterState`, `simulateIosResetting`, `setPermission`, `misconfiguration`, `locationServicesOn`, `enableRequestAccepted`, `failNext`, `failScan`, `delayNext`, `setLatency`, per-peripheral `advertising`, `systemConnected`, `bonded`, `bondOutcome`, `disconnect(reason:)`, `setServices`. Capability overrides: `FakeProfile.android34.copyWith(capabilities: {'phy2M': false})`.

Not simulated: `autoConnect` (system reconnect is checked on real devices). Location services off makes scans report nothing.

**Versions:** use the same version of `one_ble_connect_testing` as of `one_ble_connect`, exactly (it hooks into the core's internals).

Full API: `docs/spec/api.md` §10.2 in the repository.

BSD-3-Clause.
