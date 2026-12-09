import 'package:meta/meta.dart';
import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';

import 'messages.g.dart';

/// The Darwin (iOS) implementation of [OneBleConnectPlatform].
final class OneBleConnectDarwin extends OneBleConnectPlatform {
  /// Creates the implementation. [api] is replaceable in tests.
  OneBleConnectDarwin({@visibleForTesting OneBleConnectHostApi? api})
    : _api = api ?? OneBleConnectHostApi();

  final OneBleConnectHostApi _api;

  /// Registers this class as the platform implementation. Called by Flutter.
  static void registerWith() {
    OneBleConnectPlatform.instance = OneBleConnectDarwin();
  }

  @override
  Future<String> hostPlatformVersion() => _api.hostPlatformVersion();
}
