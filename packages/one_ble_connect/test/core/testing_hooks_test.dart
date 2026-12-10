import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/src/core/clock.dart';
import 'package:one_ble_connect/src/core/random.dart';
import 'package:one_ble_connect/src/testing_hooks.dart';

void main() {
  tearDown(resetCore);

  test('setCoreClock replaces CoreClock.now; null restores the system clock', () {
    setCoreClock(() => DateTime.utc(2000));
    expect(CoreClock.now(), DateTime.utc(2000));
    setCoreClock(null);
    expect(CoreClock.now().year, greaterThan(2025));
  });

  test('setCoreRandom replaces CoreRandom.instance; null restores an unseeded one', () {
    final seeded = Random(7);
    setCoreRandom(seeded);
    expect(CoreRandom.instance, same(seeded));
    setCoreRandom(null);
    expect(CoreRandom.instance, isNot(same(seeded)));
  });

  test('resetCore restores clock and random', () {
    final seeded = Random(1);
    setCoreClock(() => DateTime.utc(2000));
    setCoreRandom(seeded);
    resetCore();
    expect(CoreClock.now().year, greaterThan(2025));
    expect(CoreRandom.instance, isNot(same(seeded)));
  });

  test('the hooks are not exported by the public libraries', () {
    expect(
      [
        'lib/one_ble_connect.dart',
        'lib/helpers.dart',
      ].map((f) => File(f).readAsStringSync()).join(),
      isNot(contains('testing_hooks')),
    );
  });
}
