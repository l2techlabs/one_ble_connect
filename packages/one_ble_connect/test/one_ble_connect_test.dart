import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('endorses the Android and Darwin implementations', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('default_package: one_ble_connect_android'));
    expect(pubspec, contains('default_package: one_ble_connect_darwin'));
  });
}
