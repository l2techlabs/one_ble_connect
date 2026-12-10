import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';
import 'package:one_ble_connect_platform_interface/pigeon_platform.dart';

/// The Darwin implementation of [BlePlatform], backed by the Pigeon bridge (ADR-0007).
final class OneBleConnectDarwin extends PigeonBlePlatform {
  /// Creates the implementation.
  OneBleConnectDarwin();

  /// Registers this class as the platform implementation. Called by Flutter.
  static void registerWith() {
    BlePlatform.instance = OneBleConnectDarwin();
  }
}
