import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

import '../scenario.dart';

/// errors.unsupportedEarly — an unsupported feature fails with `BleNotSupported` before the native
/// call when the core can know from capabilities (B-ER-2). First instance: `requestEnable` on iOS.
// TODO(T-205a and later): add each feature's early check as it lands.
final Scenario errorsUnsupportedEarly = Scenario(
  id: 'errors.unsupportedEarly',
  rules: const ['B-ER-2'],
  targets: const {TargetKind.f, TargetKind.e, TargetKind.p},
  run: (ctx) async {
    final adapter = BleAdapter.instance;
    final fake = ctx.fake;
    if (fake == null) {
      if (!(await adapter.capabilities()).requestEnable) {
        await expectLater(adapter.requestEnable(), throwsA(isA<BleNotSupported>()));
      }
      return;
    }
    // Had the core reached native, this scripted failure would surface instead.
    fake
      ..profile = FakeProfile.ios18
      ..failNext('requestEnable', kind: FakeErrorKind.unknown);
    await expectLater(
      adapter.requestEnable(),
      throwsA(isA<BleNotSupported>().having((e) => e.feature, 'feature', 'requestEnable')),
    );
    expect(fake.calls.map((c) => c.operation), isNot(contains('requestEnable')));
  },
);
