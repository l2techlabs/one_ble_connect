import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('native host reports a platform version', (tester) async {
    final version = await hostPlatformVersion();
    expect(version, matches(RegExp(r'^(Android|iOS) \S+')));
  });
}
