import 'package:conformance/conformance.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

void main() {
  for (final scenario in scenarios) {
    test('fake backend: ${scenario.id}', () async {
      await scenario.run(FakeOneBleConnectPlatform());
    });
  }
}
