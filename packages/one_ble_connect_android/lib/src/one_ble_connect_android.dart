import 'package:meta/meta.dart';
import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';

import 'messages.g.dart';

/// The Android implementation of [OneBleConnectPlatform].
final class OneBleConnectAndroid extends OneBleConnectPlatform {
  /// Creates the implementation. [api] is replaceable in tests.
  OneBleConnectAndroid({@visibleForTesting OneBleConnectHostApi? api})
    : _api = api ?? OneBleConnectHostApi();

  final OneBleConnectHostApi _api;

  /// Registers this class as the platform implementation. Called by Flutter.
  static void registerWith() {
    OneBleConnectPlatform.instance = OneBleConnectAndroid();
  }

  @override
  Future<String> hostPlatformVersion() => _api.hostPlatformVersion();
}
