import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:spike_a/api.g.dart';
import 'package:spike_a/main.dart' as app;

Future<void> expectTicks(SpikeHostApi api, int count, int size) async {
  final received = <Tick>[];
  final done = ticks().listen(received.add).asFuture<void>();
  final sw = Stopwatch()..start();
  await api.startTicks(count, size);
  await done;
  sw.stop();
  expect(received.length, count);
  for (var i = 0; i < count; i++) {
    expect(received[i].index, i, reason: 'events out of order at $i');
    final expected = Uint8List.fromList(List.generate(size, (j) => (j + i) & 0xff));
    expect(received[i].payload, expected, reason: 'payload mismatch at $i');
  }
  // ignore: avoid_print
  print('SPIKE_A ticks count=$count size=$size took=${sw.elapsedMilliseconds}ms');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('host call round trip', (tester) async {
    app.main();
    final api = SpikeHostApi();
    final sw = Stopwatch()..start();
    for (var i = 0; i < 1000; i++) {
      expect(await api.echo('v$i'), 'v$i');
    }
    // ignore: avoid_print
    print('SPIKE_A echo x1000 took=${sw.elapsedMilliseconds}ms');
  });

  testWidgets('event stream: 1000 small events, in order', (tester) async {
    await expectTicks(SpikeHostApi(), 1000, 20);
  });

  testWidgets('event stream: 200 events of 512 bytes', (tester) async {
    await expectTicks(SpikeHostApi(), 200, 512);
  });

  testWidgets('event stream can be listened to again after it ended', (tester) async {
    await expectTicks(SpikeHostApi(), 10, 4);
  });
}
