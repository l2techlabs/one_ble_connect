import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

final class _Impl extends OneBleConnectPlatform {
  @override
  Future<String> hostPlatformVersion() async => 'test 1';
}

final class _Mock extends OneBleConnectPlatform with MockPlatformInterfaceMixin {
  @override
  Future<String> hostPlatformVersion() async => 'mock 1';
}

final class _Impostor implements OneBleConnectPlatform {
  @override
  Future<String> hostPlatformVersion() async => 'impostor';
}

void main() {
  final original = OneBleConnectPlatform.instance;
  tearDown(() => OneBleConnectPlatform.instance = original);

  test('default instance fails with UnsupportedError', () {
    expect(original.hostPlatformVersion(), throwsUnsupportedError);
  });

  test('a subclass can be registered and is returned', () async {
    final impl = _Impl();
    OneBleConnectPlatform.instance = impl;
    expect(OneBleConnectPlatform.instance, same(impl));
    expect(await OneBleConnectPlatform.instance.hostPlatformVersion(), 'test 1');
  });

  test('a mock using MockPlatformInterfaceMixin can be registered', () {
    final mock = _Mock();
    OneBleConnectPlatform.instance = mock;
    expect(OneBleConnectPlatform.instance, same(mock));
  });

  test('an implementation that does not extend the interface is rejected', () {
    expect(() => OneBleConnectPlatform.instance = _Impostor(), throwsA(isA<AssertionError>()));
  });
}
