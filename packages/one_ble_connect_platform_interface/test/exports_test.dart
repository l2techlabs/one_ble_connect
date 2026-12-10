import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The interface package exposes only BlePlatform and its data types. The Pigeon host API and the
/// raw event-channel functions stay internal; endorsed implementations use pigeon_platform.dart.
void main() {
  test('the main library hides the Pigeon host API and stream functions', () {
    final source = File('lib/one_ble_connect_platform_interface.dart').readAsStringSync();
    final exportLine = RegExp(
      r"export 'src/pigeon/ble_api\.g\.dart'[^;]*;",
    ).firstMatch(source)?.group(0);
    expect(exportLine, isNotNull);
    for (final internal in [
      'BleHostApi',
      'adapterStates',
      'scanEvents',
      'connectionEvents',
      'gattEvents',
      'systemConnectionEvents',
      'nativeLogs',
    ]) {
      expect(exportLine, contains(internal), reason: '$internal must be hidden');
    }
    expect(source, isNot(contains('pigeon_ble_platform.dart')));
  });
}
