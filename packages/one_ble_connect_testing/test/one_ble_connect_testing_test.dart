import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('exposes no public API before its spec is approved (T-215a)', () {
    final source = File('lib/one_ble_connect_testing.dart').readAsStringSync();
    expect(source, isNot(contains('export ')));
  });
}
