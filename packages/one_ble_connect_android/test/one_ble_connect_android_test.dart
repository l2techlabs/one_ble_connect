import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect_android/one_ble_connect_android.dart';
import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';
import 'package:one_ble_connect_platform_interface/pigeon_platform.dart';

void main() {
  test('registerWith installs the Pigeon-backed Android implementation', () {
    OneBleConnectAndroid.registerWith();
    expect(BlePlatform.instance, isA<OneBleConnectAndroid>());
    expect(BlePlatform.instance, isA<PigeonBlePlatform>());
  });
}
