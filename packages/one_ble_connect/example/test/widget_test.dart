import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect_example/main.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

void main() {
  testWidgets('shows the platform version from the active platform', (tester) async {
    FakeOneBleConnectPlatform.install(hostPlatformVersion: 'Demo 1.0');
    await tester.pumpWidget(const ExampleApp());
    await tester.pumpAndSettle();
    expect(find.text('Running on: Demo 1.0'), findsOneWidget);
  });
}
