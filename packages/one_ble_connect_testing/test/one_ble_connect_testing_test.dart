import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

void main() {
  test('install registers the fake and reports the given version', () async {
    final fake = FakeOneBleConnectPlatform.install(hostPlatformVersion: 'v9');
    expect(OneBleConnectPlatform.instance, same(fake));
    expect(await OneBleConnectPlatform.instance.hostPlatformVersion(), 'v9');
  });
}
