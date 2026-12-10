import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

void main() {
  test('hostPlatformVersion delegates to the active platform', () async {
    FakeOneBleConnectPlatform.install(hostPlatformVersion: 'fake 1');
    expect(await hostPlatformVersion(), 'fake 1');
  });
}
