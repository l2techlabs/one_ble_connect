import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_testing/src/fake_profile.dart';

final Map<String, FakeProfile> profiles = {
  'android 24': FakeProfile.android24,
  'android 30': FakeProfile.android30,
  'android 31': FakeProfile.android31,
  'android 33': FakeProfile.android33,
  'android 34': FakeProfile.android34,
  'android 36': FakeProfile.android36,
  'ios 13.0': FakeProfile.ios13,
  'ios 17.0': FakeProfile.ios17,
  'ios 18.0': FakeProfile.ios18,
};

/// The field names of the api.md §2.1 table.
List<String> specCapabilityNames() {
  final api = File('../../docs/spec/api.md').readAsStringSync();
  final table = api.substring(api.indexOf('### 2.1'), api.indexOf('## 3.'));
  return [
    for (final line
        in table.split('\n').where((l) => l.startsWith('| ') && !l.startsWith('| Group')))
      for (final m in RegExp(r'`(\w+)`').allMatches(line.split('|')[2])) m.group(1)!,
  ];
}

void main() {
  test('profile set and identity (ADR-0009 Q-a)', () {
    for (final MapEntry(key: os, value: p) in profiles.entries) {
      expect(p.osVersion, os);
      expect(p.isAndroid, os.startsWith('android'));
      expect(p.isIos, os.startsWith('ios'));
      expect(p.androidApi, p.isAndroid ? int.parse(os.split(' ')[1]) : null);
      expect(p.iosVersion, p.isIos ? os.split(' ')[1] : null);
    }
  });

  test('every profile carries exactly the §2.1 capabilities', () {
    expect(capabilityNames, specCapabilityNames());
    for (final p in profiles.values) {
      for (final name in capabilityNames) {
        expect(() => p.capability(name), returnsNormally, reason: name);
      }
    }
  });

  test('capability values follow android.md §7 and ios.md §7', () {
    expect(FakeProfile.android30.capability('servicesChangedEvent'), isFalse);
    expect(FakeProfile.android31.capability('servicesChangedEvent'), isTrue);
    expect(FakeProfile.android24.capability('phy2M'), isFalse);
    expect(FakeProfile.android33.capability('phy2M'), isTrue);
    expect(FakeProfile.android34.capability('removeBond'), isFalse);
    expect(FakeProfile.android36.capability('removeBond'), isTrue);
    expect(FakeProfile.android34.capability('rawAdvertisementBytes'), isTrue);
    expect(FakeProfile.android34.capability('maxConnections'), isNull);
    for (final ios in [FakeProfile.ios13, FakeProfile.ios17, FakeProfile.ios18]) {
      expect(ios.capability('mtuRequest'), isFalse);
      expect(ios.capability('bond'), isFalse);
      expect(ios.capability('bondStateKnown'), isFalse);
      expect(ios.capability('reliableWrite'), isFalse);
      expect(ios.capability('rawAdvertisementBytes'), isFalse);
      expect(ios.capability('requestEnable'), isFalse);
      expect(ios.capability('serverDescriptorTypes'), {
        BleUuid.short(0x2901),
        BleUuid.short(0x2904),
      });
    }
    expect(FakeProfile.ios13.capability('systemAutoReconnect'), isFalse);
    expect(FakeProfile.ios17.capability('systemAutoReconnect'), isTrue);
    expect(FakeProfile.ios17.capability('accessoryPicker'), isFalse);
    expect(FakeProfile.ios18.capability('accessoryPicker'), isTrue);
  });

  test('OS behaviours per profile (api.md §10.2 table)', () {
    for (final p in profiles.values) {
      final api = p.androidApi;
      expect(
        p.mtuBehaviour,
        api == null
            ? FakeMtuBehaviour.iosAutomatic
            : api >= 34
            ? FakeMtuBehaviour.android34Once
            : FakeMtuBehaviour.perRequest,
      );
      expect(p.nativeScanThrottle, p.isAndroid ? FakeScanThrottle.silent : FakeScanThrottle.none);
      expect(p.readCompletesWithNotification, isFalse);
      expect(p.osMaxMtu, p.isAndroid ? 517 : 185);
    }
  });

  test('capability with an unknown name → ArgumentError', () {
    expect(() => FakeProfile.android34.capability('warpDrive'), throwsArgumentError);
  });

  group('copyWith', () {
    test('overrides capabilities by §2.1 name, including null', () {
      final p = FakeProfile.android34.copyWith(
        capabilities: {'phy2M': false, 'maxConnections': 7, 'maxAdvertisingSets': null},
      );
      expect(p.capability('phy2M'), isFalse);
      expect(p.capability('maxConnections'), 7);
      expect(p.capability('maxAdvertisingSets'), isNull);
      expect(p.capability('phyCoded'), isTrue);
      expect(FakeProfile.android34.capability('phy2M'), isTrue, reason: 'original unchanged');
      expect(p.osVersion, 'android 34');
    });

    test('unknown key or wrong type → ArgumentError', () {
      expect(
        () => FakeProfile.android34.copyWith(capabilities: {'warpDrive': true}),
        throwsArgumentError,
      );
      expect(() => FakeProfile.android34.copyWith(capabilities: {'phy2M': 1}), throwsArgumentError);
      expect(
        () => FakeProfile.android34.copyWith(capabilities: {'phy2M': null}),
        throwsArgumentError,
      );
      expect(
        () => FakeProfile.android34.copyWith(
          capabilities: {'maxLegacyAdvertisingPayloadBytes': null},
        ),
        throwsArgumentError,
      );
      expect(
        () => FakeProfile.ios18.copyWith(capabilities: {'serverDescriptorTypes': <String>{}}),
        throwsArgumentError,
      );
    });

    test('behaviours are typed parameters', () {
      final p = FakeProfile.ios18.copyWith(
        mtuBehaviour: FakeMtuBehaviour.perRequest,
        osMaxMtu: 247,
        nativeScanThrottle: FakeScanThrottle.error,
        readCompletesWithNotification: true,
      );
      expect(p.mtuBehaviour, FakeMtuBehaviour.perRequest);
      expect(p.osMaxMtu, 247);
      expect(p.nativeScanThrottle, FakeScanThrottle.error);
      expect(p.readCompletesWithNotification, isTrue);
      expect(p.isIos, isTrue);
    });
  });
}
