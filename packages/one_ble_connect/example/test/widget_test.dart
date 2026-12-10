import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect_example/main.dart';

void main() {
  testWidgets('shows the placeholder home screen', (tester) async {
    await tester.pumpWidget(const ExampleApp());
    expect(find.text('Example screens arrive in Phase 2.'), findsOneWidget);
  });
}
