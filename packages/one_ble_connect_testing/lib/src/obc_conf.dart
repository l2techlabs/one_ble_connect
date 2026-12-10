import 'package:one_ble_connect/one_ble_connect.dart';

import 'fake.dart' show VirtualAdvertisement;

// Dart copy of docs/spec/obc-conf.md, the single language-neutral definition of the conformance
// peer (UUIDs, advertisement, control-point encoding). test/obc_conf_drift_test.dart parses that
// file and fails on any difference. Not exported.

BleUuid _obc(int n) =>
    BleUuid.parse('4f424300-0000-4000-8000-${n.toRadixString(16).padLeft(12, '0')}');

/// The OBC-CONF layout and control-point encoding shared by the virtual and the Bumble peer.
abstract final class ObcConf {
  /// GAP name and complete local name.
  static const String name = 'OBC-CONF';

  /// The OBC-CONF primary service.
  static final BleUuid service = _obc(0x0001);

  /// Secondary service included by OBC-CONF (Peer item 1).
  static final BleUuid includedService = _obc(0x0002);

  /// Primary service added / removed by the control point (services changed).
  static final BleUuid extraService = _obc(0x0003);

  /// Static read value (Appendix C).
  static final BleUuid staticRead = _obc(0x0101);

  /// Read/write echo (Appendix C); carries a read-only 0x2901 and a writable vendor descriptor.
  static final BleUuid echo = _obc(0x0102);

  /// 512-byte value for long reads and writes (Appendix C).
  static final BleUuid longValue = _obc(0x0103);

  /// Write-without-response sink (Appendix C).
  static final BleUuid sink = _obc(0x0104);

  /// Sink counter: packets and bytes received, uint32 LE each.
  static final BleUuid sinkCounter = _obc(0x0105);

  /// Notify counter (Appendix C); rate set with [cmdNotifyPeriod].
  static final BleUuid notifyCounter = _obc(0x0106);

  /// Indicate-only characteristic (Peer item 8); a write is indicated back.
  static final BleUuid indicate = _obc(0x0107);

  /// Notify + indicate characteristic (Peer item 8); a write is sent back to subscribers.
  static final BleUuid notifyIndicate = _obc(0x0108);

  /// Characteristic that needs an encrypted (bonded) link (Appendix C).
  static final BleUuid encrypted = _obc(0x0109);

  /// UUID of the two same-UUID characteristics (Peer item 1); values 01 and 02.
  static final BleUuid sameUuid = _obc(0x010a);

  /// Control point (Appendix C, Peer item 3).
  static final BleUuid controlPoint = _obc(0x01ff);

  /// Writable vendor descriptor on [echo] (Peer item 2).
  static final BleUuid writableDescriptor = _obc(0x0201);

  /// Characteristic of [includedService].
  static final BleUuid includedValue = _obc(0x0301);

  /// Characteristic of [extraService].
  static final BleUuid extraValue = _obc(0x0302);

  /// Value of [staticRead].
  static const List<int> staticValue = [0x4f, 0x42, 0x43, 0x01];

  /// Peer item 4: the public address the peer advertises on (test value).
  static const String address = '02:0B:C0:00:00:01';

  /// Value of the tx power AD.
  static const int txPowerLevel = 0;

  /// Default notify counter period: off.
  static const Duration defaultNotifyPeriod = Duration.zero;

  /// `01 rr`: disconnect now with HCI reason rr.
  static const int cmdDisconnect = 0x01;

  /// `02 ee`: reject the next ATT request with ATT error ee.
  static const int cmdRejectNext = 0x02;

  /// `03 lo hi`: delay the next ATT response by a uint16 LE number of milliseconds.
  static const int cmdDelayNext = 0x03;

  /// `04`: add [extraService] (services changed).
  static const int cmdAddService = 0x04;

  /// `05`: remove [extraService] (services changed).
  static const int cmdRemoveService = 0x05;

  /// `06 vv`: restart advertising with variant vv (see [advertisement]).
  static const int cmdRestartAdvertising = 0x06;

  /// `07`: the next read of a subscribed characteristic is preceded by a notification.
  static const int cmdNotifyDuringRead = 0x07;

  /// `08 nn`: accept the next nn connections and terminate each within 100 ms (HCI 0x13), before
  /// the ATT MTU exchange.
  static const int cmdRejectConnections = 0x08;

  /// `09 lo hi`: notify counter period, uint16 LE milliseconds (0 = off).
  static const int cmdNotifyPeriod = 0x09;

  /// Peer item 5. Variant 0: the default payload (legacy, connectable, scannable); 1: manufacturer
  /// data `03 04`; 2: extended, connectable, non-scannable, both parts in the advertising data.
  static VirtualAdvertisement advertisement({int variant = 0}) {
    final manufacturer = {
      0xffff: variant == 1 ? const [0x03, 0x04] : const [0x01, 0x02],
    };
    final serviceData = {
      BleUuid.short(0xfff0): const [0xaa, 0xbb],
    };
    final extended = variant == 2;
    return VirtualAdvertisement(
      advertisingData: AdvertiseData(
        serviceUuids: [service],
        manufacturerData: manufacturer,
        includeTxPower: true,
        localName: extended ? name : null,
        serviceData: extended ? serviceData : const {},
      ),
      scanResponse: extended ? null : AdvertiseData(localName: name, serviceData: serviceData),
      solicitedServiceUuids: [BleUuid.short(0xfff1)],
      txPowerLevel: txPowerLevel,
      extended: extended,
      secondaryPhy: extended ? AdvertisementPhy.le1M : AdvertisementPhy.none,
      address: address,
    );
  }
}
