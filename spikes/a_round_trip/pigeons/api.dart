import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(PigeonOptions(
  dartOut: 'lib/api.g.dart',
  kotlinOut: 'android/app/src/main/kotlin/com/l2techlabs/spike/spike_a/Api.g.kt',
  kotlinOptions: KotlinOptions(package: 'com.l2techlabs.spike.spike_a'),
  swiftOut: 'ios/Runner/Api.g.swift',
))
class Tick {
  Tick({required this.index, required this.payload});
  int index;
  Uint8List payload;
}

@HostApi()
abstract class SpikeHostApi {
  String echo(String value);

  /// Starts emitting [count] ticks of [size] bytes on the tick stream.
  void startTicks(int count, int size);
}

@EventChannelApi()
abstract class SpikeEvents {
  Tick ticks();
}
