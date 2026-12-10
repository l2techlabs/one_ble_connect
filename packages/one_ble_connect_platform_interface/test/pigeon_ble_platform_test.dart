import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';
import 'package:one_ble_connect_platform_interface/pigeon_platform.dart';
import 'package:one_ble_connect_platform_interface/src/pigeon/ble_api.g.dart'
    show BleHostApi, pigeonMethodCodec;

/// Records every host call and answers through [respond].
final class _FakeHost implements BleHostApi {
  final List<Invocation> calls = [];
  Object? Function(Invocation call) respond = (_) => null;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    calls.add(invocation);
    final result = respond(invocation);
    return result is Future ? result : Future<Object?>.value(result);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _FakeHost host;
  late PigeonBlePlatform platform;

  setUp(() {
    host = _FakeHost();
    platform = PigeonBlePlatform(api: host);
  });

  test('getAdapterState forwards and returns the native value', () async {
    host.respond = (_) => Future.value(PlatformAdapterState.poweredOff);
    expect(await platform.getAdapterState(), PlatformAdapterState.poweredOff);
    expect(host.calls.single.memberName, #getAdapterState);
  });

  test('connect forwards the device id and options', () async {
    host.respond = (_) => Future<void>.value();
    await platform.connect('AA:BB', PlatformConnectOptions(autoConnect: true));
    final call = host.calls.single;
    expect(call.memberName, #connect);
    expect(call.positionalArguments[0], 'AA:BB');
    expect((call.positionalArguments[1] as PlatformConnectOptions).autoConnect, isTrue);
  });

  test('startScan forwards filters and settings', () async {
    host.respond = (_) => Future<void>.value();
    await platform.startScan(
      42,
      [
        PlatformScanFilter(serviceUuids: ['0000180d-0000-1000-8000-00805f9b34fb'], name: 'HR'),
      ],
      PlatformScanSettings(
        mode: PlatformScanMode.lowLatency,
        allowDuplicates: false,
        legacyOnly: false,
        phy: PlatformScanPhy.all,
      ),
    );
    final call = host.calls.single;
    expect(call.positionalArguments[0], 42);
    final filters = (call.positionalArguments[1] as List).cast<PlatformScanFilter>();
    expect(filters.single.serviceUuids.single, '0000180d-0000-1000-8000-00805f9b34fb');
    expect(filters.single.name, 'HR');
    expect((call.positionalArguments[2] as PlatformScanSettings).mode, PlatformScanMode.lowLatency);
  });

  test('writeCharacteristic forwards bytes and write type; read returns bytes', () async {
    host.respond = (call) => call.memberName == #readCharacteristic
        ? Future.value(Uint8List.fromList([1, 2, 3]))
        : Future<void>.value();
    await platform.writeCharacteristic(
      'd',
      7,
      Uint8List.fromList([9, 8]),
      PlatformWriteType.withoutResponse,
    );
    expect(await platform.readCharacteristic('d', 7), [1, 2, 3]);
    final write = host.calls.first;
    expect(write.positionalArguments.sublist(0, 2), ['d', 7]);
    expect(write.positionalArguments[2], [9, 8]);
    expect(write.positionalArguments[3], PlatformWriteType.withoutResponse);
  });

  test('discoverServices returns the native database with handles', () async {
    host.respond = (_) => Future.value([
      PlatformService(
        uuid: 's',
        handle: 1,
        isPrimary: true,
        includedServiceHandles: [],
        characteristics: [
          PlatformCharacteristic(
            uuid: 'c',
            handle: 2,
            properties: 0x12,
            descriptors: [PlatformDescriptor(uuid: '2902', handle: 3)],
          ),
        ],
      ),
    ]);
    final services = await platform.discoverServices('d');
    expect(services.single.characteristics.single.descriptors.single.handle, 3);
    expect(services.single.characteristics.single.properties, 0x12);
  });

  test(
    'error details survive the Pigeon codec with code, raw native code and name (B-ER-1 input)',
    () {
      const codec = BleHostApi.pigeonChannelCodec;
      final envelope = <Object?>[
        PlatformErrorCode.gattError.name,
        'insufficient authentication',
        PlatformErrorDetails(
          code: PlatformErrorCode.gattError,
          nativeCode: 5,
          nativeName: 'GATT_INSUFFICIENT_AUTHENTICATION',
          nativeDomain: 'gatt',
          permissions: ['BLUETOOTH_CONNECT'],
        ),
      ];
      final decoded = codec.decodeMessage(codec.encodeMessage(envelope)) as List<Object?>;
      final details = decoded[2] as PlatformErrorDetails;
      expect(decoded[0], 'gattError');
      expect(details.code, PlatformErrorCode.gattError);
      expect(details.nativeCode, 5);
      expect(details.nativeName, 'GATT_INSUFFICIENT_AUTHENTICATION');
      expect(details.nativeDomain, 'gatt');
      expect(details.permissions, ['BLUETOOTH_CONNECT']);
    },
  );

  test('initialize is forwarded (B-LC-3 reset on a new isolate)', () async {
    host.respond = (_) => Future<void>.value();
    await platform.initialize();
    expect(host.calls.single.memberName, #initialize);
  });

  test(
    'without a native implementation a call fails with a PlatformException, not a crash',
    () async {
      await expectLater(PigeonBlePlatform().getAdapterState(), throwsA(isA<PlatformException>()));
    },
  );

  group('event streams', () {
    const channel = EventChannel(
      'dev.flutter.pigeon.one_ble_connect_platform_interface.BleEventApi.adapterStates',
      pigeonMethodCodec,
    );
    late int listens;
    late int cancels;
    late MockStreamHandlerEventSink sink;

    setUp(() {
      listens = 0;
      cancels = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockStreamHandler(
        channel,
        MockStreamHandler.inline(
          onListen: (arguments, events) {
            listens++;
            sink = events;
          },
          onCancel: (arguments) => cancels++,
        ),
      );
    });
    tearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockStreamHandler(
        channel,
        null,
      ),
    );

    test('the same stream instance is returned every time', () {
      expect(identical(platform.adapterStates, platform.adapterStates), isTrue);
    });

    test('two listeners share one native subscription; cancelling one keeps the other', () async {
      final a = <PlatformAdapterState>[];
      final b = <PlatformAdapterState>[];
      final subA = platform.adapterStates.listen(a.add);
      final subB = platform.adapterStates.listen(b.add);
      await pumpEventQueue();
      expect(listens, 1);

      sink.success(PlatformAdapterState.poweredOn);
      await pumpEventQueue();
      expect(a, [PlatformAdapterState.poweredOn]);
      expect(b, [PlatformAdapterState.poweredOn]);

      await subA.cancel();
      sink.success(PlatformAdapterState.poweredOff);
      await pumpEventQueue();
      expect(cancels, 0);
      expect(b, [PlatformAdapterState.poweredOn, PlatformAdapterState.poweredOff]);

      await subB.cancel();
      await pumpEventQueue();
      expect(cancels, 1);
    });
  });
}
