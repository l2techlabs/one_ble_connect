import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect_darwin/one_ble_connect_darwin.dart';
import 'package:one_ble_connect_darwin/src/messages.g.dart';
import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';

final class _FakeHostApi extends OneBleConnectHostApi {
  @override
  Future<String> hostPlatformVersion() async => 'iOS 18.0';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('registerWith installs the Darwin implementation', () {
    OneBleConnectDarwin.registerWith();
    expect(OneBleConnectPlatform.instance, isA<OneBleConnectDarwin>());
  });

  test('hostPlatformVersion forwards to the host API', () async {
    final platform = OneBleConnectDarwin(api: _FakeHostApi());
    expect(await platform.hostPlatformVersion(), 'iOS 18.0');
  });
}
