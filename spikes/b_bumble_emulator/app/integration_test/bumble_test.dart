import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

// Requires spikes/b_bumble_emulator/peripheral.py running against the emulator's netsim.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('scan, connect and read the Bumble peripheral', (tester) async {
    const channel = MethodChannel('spike_b');
    final result = await channel.invokeMapMethod<String, Object?>('scanConnectRead', {
      'name': 'OBC-SPIKE',
      'service': '6e400000-0b1e-4c0a-9e0c-00000000a001',
      'characteristic': '6e400001-0b1e-4c0a-9e0c-00000000a001',
    });
    // ignore: avoid_print
    print('SPIKE_B result $result');
    expect(result!['value'], '0b1e5a1e');
  });
}
