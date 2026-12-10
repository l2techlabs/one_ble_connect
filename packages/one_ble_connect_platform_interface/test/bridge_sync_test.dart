import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// BlePlatform and PigeonBlePlatform mirror the generated host API 1:1 (ADR-0007). This fails if a
/// schema change is not reflected in both.
void main() {
  final generated = File('lib/src/pigeon/ble_api.g.dart').readAsStringSync();
  final hostApi = generated.substring(
    generated.indexOf('class BleHostApi'),
    generated.indexOf('\nStream<'),
  );
  final methods = RegExp(
    r'^  Future<.+?> (\w+)\(',
    multiLine: true,
  ).allMatches(hostApi).map((m) => m.group(1)!).toSet();
  final streams = RegExp(
    r'^Stream<\w+> (\w+)\(',
    multiLine: true,
  ).allMatches(generated).map((m) => m.group(1)!).toSet();

  test('the host API and streams were found', () {
    expect(methods.length, greaterThan(30));
    expect(streams, hasLength(6));
  });

  for (final file in ['lib/src/ble_platform.dart', 'lib/src/pigeon_ble_platform.dart']) {
    test('$file declares every host method and stream', () {
      final source = File(file).readAsStringSync();
      for (final m in methods) {
        expect(source, matches(RegExp('\\b$m\\(')), reason: 'missing method $m');
      }
      for (final s in streams) {
        expect(source, matches(RegExp('(get|Stream<\\w+>) $s\\b')), reason: 'missing stream $s');
      }
    });
  }
}
