import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect_darwin/one_ble_connect_darwin.dart';
import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';
import 'package:one_ble_connect_platform_interface/pigeon_platform.dart';

void main() {
  test('registerWith installs the Pigeon-backed Darwin implementation', () {
    OneBleConnectDarwin.registerWith();
    expect(BlePlatform.instance, isA<OneBleConnectDarwin>());
    expect(BlePlatform.instance, isA<PigeonBlePlatform>());
  });
}
