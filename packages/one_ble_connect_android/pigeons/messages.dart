// Pigeon schema for the Android host API. Regenerate with `tool/codegen`.
// Phase 0 placeholder; replaced by the real schema in Phase 2.
import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/src/messages.g.dart',
    dartPackageName: 'one_ble_connect_android',
    kotlinOut: 'android/src/main/kotlin/com/l2techlabs/one_ble_connect/Messages.g.kt',
    kotlinOptions: KotlinOptions(package: 'com.l2techlabs.one_ble_connect'),
    copyrightHeader: 'pigeons/copyright.txt',
  ),
)
@HostApi()
abstract class OneBleConnectHostApi {
  String hostPlatformVersion();
}
