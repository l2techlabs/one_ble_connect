import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';

/// An in-memory [OneBleConnectPlatform] for tests. No hardware needed.
final class FakeOneBleConnectPlatform extends OneBleConnectPlatform {
  /// Creates a fake that reports [hostPlatformVersion].
  FakeOneBleConnectPlatform({this.hostPlatformVersionValue = 'fake'});

  /// Creates a fake, registers it as the active platform and returns it.
  factory FakeOneBleConnectPlatform.install({String hostPlatformVersion = 'fake'}) {
    final fake = FakeOneBleConnectPlatform(hostPlatformVersionValue: hostPlatformVersion);
    OneBleConnectPlatform.instance = fake;
    return fake;
  }

  /// The value returned by [hostPlatformVersion].
  final String hostPlatformVersionValue;

  @override
  Future<String> hostPlatformVersion() async => hostPlatformVersionValue;
}
