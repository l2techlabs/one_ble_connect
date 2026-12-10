import 'package:conformance/conformance.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('scenario ids are unique', () {
    final ids = scenarios.map((s) => s.id).toList();
    expect(ids.toSet().length, ids.length);
  });
}
