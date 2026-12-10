import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

final class _Impl extends BlePlatform {
  @override
  Future<PlatformAdapterState> getAdapterState() async => PlatformAdapterState.poweredOn;
}

final class _Mock extends BlePlatform with MockPlatformInterfaceMixin {}

final class _Impostor implements BlePlatform {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final original = BlePlatform.instance;
  tearDown(() => BlePlatform.instance = original);

  test('the default instance fails every call with UnimplementedError', () {
    expect(original.getAdapterState(), throwsUnimplementedError);
    expect(
      original.connect('id', PlatformConnectOptions(autoConnect: false)),
      throwsUnimplementedError,
    );
    expect(() => original.adapterStates, throwsUnimplementedError);
  });

  test('an implementation that only overrides some methods still compiles and runs', () async {
    final impl = _Impl();
    BlePlatform.instance = impl;
    expect(await BlePlatform.instance.getAdapterState(), PlatformAdapterState.poweredOn);
    expect(BlePlatform.instance.readRssi('id'), throwsUnimplementedError);
  });

  test('a mock using MockPlatformInterfaceMixin can be registered', () {
    final mock = _Mock();
    BlePlatform.instance = mock;
    expect(BlePlatform.instance, same(mock));
  });

  test('an implementation that does not extend BlePlatform is rejected', () {
    expect(() => BlePlatform.instance = _Impostor(), throwsA(isA<AssertionError>()));
  });
}
