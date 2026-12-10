import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect_android/one_ble_connect_android.dart';
import 'package:one_ble_connect_android/src/messages.g.dart';
import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';

final class _FakeHostApi extends OneBleConnectHostApi {
  @override
  Future<String> hostPlatformVersion() async => 'Android 15';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('registerWith installs the Android implementation', () {
    OneBleConnectAndroid.registerWith();
    expect(OneBleConnectPlatform.instance, isA<OneBleConnectAndroid>());
  });

  test('hostPlatformVersion forwards to the host API', () async {
    final platform = OneBleConnectAndroid(api: _FakeHostApi());
    expect(await platform.hostPlatformVersion(), 'Android 15');
  });
}
