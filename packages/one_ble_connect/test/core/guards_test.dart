import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect/src/core/guards.dart';

void main() {
  test(
    'requireSupported throws BleNotSupported(feature) when the capability is false (B-ER-2)',
    () {
      var nativeCalls = 0;
      Future<void> guarded(bool supported) async {
        requireSupported(supported, 'reliableWrite');
        nativeCalls++; // stands in for the platform call
      }

      expect(
        guarded(false),
        throwsA(isA<BleNotSupported>().having((e) => e.feature, 'feature', 'reliableWrite')),
      );
      expect(nativeCalls, 0);
    },
  );

  test('requireSupported does nothing when supported', () async {
    expect(() => requireSupported(true, 'reliableWrite'), returnsNormally);
  });
}
