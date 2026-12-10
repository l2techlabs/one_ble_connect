import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';
import 'package:one_ble_connect_platform_interface/pigeon_platform.dart';

/// The Android implementation of [BlePlatform], backed by the Pigeon bridge (ADR-0007).
final class OneBleConnectAndroid extends PigeonBlePlatform {
  /// Creates the implementation.
  OneBleConnectAndroid();

  /// Registers this class as the platform implementation. Called by Flutter.
  static void registerWith() {
    BlePlatform.instance = OneBleConnectAndroid();
  }
}
