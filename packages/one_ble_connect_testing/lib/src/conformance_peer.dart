part of 'fake.dart';

// OBC-CONF, the conformance peer's service (conformance.md "Peer", PLAN Appendix C), as a virtual
// peripheral. UUIDs and the control-point encoding are in obc_conf.dart (ObcConf).

Uint8List _u32(int v) => Uint8List.fromList([for (var i = 0; i < 4; i++) v >> (8 * i) & 0xff]);

VirtualCharacteristic _readOnly(BleUuid uuid, List<int> value) => VirtualCharacteristic(
  uuid: uuid,
  properties: const CharacteristicProperties(read: true),
  permissions: const GattPermissions(read: true),
  value: value,
);

/// A read/write characteristic whose writes are also sent to subscribers.
VirtualCharacteristic _echoing(BleUuid uuid, CharacteristicProperties properties) {
  late final VirtualCharacteristic c;
  return c = VirtualCharacteristic(
    uuid: uuid,
    properties: properties,
    onWrite: (value, _) {
      c.value = value;
      c.notify();
    },
  );
}

VirtualPeripheral _conformancePeer(DeviceId id) {
  final p = VirtualPeripheral(id: id, name: ObcConf.name, advertisement: ObcConf.advertisement());

  // Write-without-response sink; the counter reads packets and bytes received (uint32 LE each).
  final sinkCounter = _readOnly(ObcConf.sinkCounter, List.filled(8, 0));
  var packets = 0;
  var bytes = 0;
  final sink = VirtualCharacteristic(
    uuid: ObcConf.sink,
    properties: const CharacteristicProperties(writeWithoutResponse: true),
    permissions: const GattPermissions(write: true),
    onWrite: (value, _) {
      packets++;
      bytes += value.length;
      sinkCounter.value = Uint8List.fromList([..._u32(packets), ..._u32(bytes)]);
    },
  );

  // Notify counter: while subscribed, notifies an incrementing uint32 every `period` (set by the
  // control point; zero = off).
  var period = ObcConf.defaultNotifyPeriod;
  var count = 0;
  Timer? ticker;
  late final VirtualCharacteristic counter;
  void restartTicker() {
    ticker?.cancel();
    if (period == Duration.zero || counter.subscription == null) return;
    ticker = p._fake?._peerPeriodic(period, (t) {
      if (counter.subscription == null || !p.connected) return t.cancel();
      counter
        ..value = _u32(++count)
        ..notify();
    });
  }

  counter = VirtualCharacteristic(
    uuid: ObcConf.notifyCounter,
    properties: const CharacteristicProperties(read: true, notify: true),
    permissions: const GattPermissions(read: true),
    value: _u32(0),
    onCccdWrite: (_) => restartTicker(),
  );

  final included = VirtualService(
    uuid: ObcConf.includedService,
    primary: false,
    characteristics: [_readOnly(ObcConf.includedValue, utf8.encode('included'))],
  );
  final extra = VirtualService(
    uuid: ObcConf.extraService,
    characteristics: [_readOnly(ObcConf.extraValue, utf8.encode('extra'))],
  );
  late final VirtualCharacteristic controlPoint;
  final characteristics = [
    _readOnly(ObcConf.staticRead, ObcConf.staticValue),
    VirtualCharacteristic(
      uuid: ObcConf.echo,
      properties: const CharacteristicProperties(read: true, write: true),
      descriptors: [
        VirtualDescriptor(uuid: BleUuid.short(0x2901), value: utf8.encode('Echo')),
        VirtualDescriptor(
          uuid: ObcConf.writableDescriptor,
          permissions: const GattPermissions(read: true, write: true),
          value: const [0],
        ),
      ],
    ),
    VirtualCharacteristic(
      uuid: ObcConf.longValue,
      properties: const CharacteristicProperties(read: true, write: true),
      value: List.generate(512, (i) => i & 0xff),
    ),
    sink,
    sinkCounter,
    counter,
    _echoing(
      ObcConf.indicate,
      const CharacteristicProperties(read: true, write: true, indicate: true),
    ),
    _echoing(
      ObcConf.notifyIndicate,
      const CharacteristicProperties(read: true, write: true, notify: true, indicate: true),
    ),
    VirtualCharacteristic(
      uuid: ObcConf.encrypted,
      properties: const CharacteristicProperties(read: true, write: true),
      permissions: const GattPermissions(encryptedRead: true, encryptedWrite: true),
      value: utf8.encode('secret'),
    ),
    _readOnly(ObcConf.sameUuid, const [1]),
    _readOnly(ObcConf.sameUuid, const [2]),
  ];
  List<VirtualService> database({required bool withExtra}) => [
    VirtualService(
      uuid: ObcConf.service,
      included: [included],
      characteristics: [...characteristics, controlPoint],
    ),
    included,
    if (withExtra) extra,
  ];

  // Control point (conformance.md "Peer" item 3). Effects that change the link or the database
  // start after the write response.
  void command(Uint8List v) {
    if (v.isEmpty) throw const VirtualAttError(GattStatus.invalidAttributeLength);
    final length = switch (v[0]) {
      ObcConf.cmdAddService || ObcConf.cmdRemoveService || ObcConf.cmdNotifyDuringRead => 1,
      ObcConf.cmdDisconnect ||
      ObcConf.cmdRejectNext ||
      ObcConf.cmdRestartAdvertising ||
      ObcConf.cmdRejectConnections => 2,
      ObcConf.cmdDelayNext || ObcConf.cmdNotifyPeriod => 3,
      _ => throw const VirtualAttError(GattStatus.application(0x80)),
    };
    if (v.length != length) throw const VirtualAttError(GattStatus.invalidAttributeLength);
    void later(void Function() f) => p._fake?._timer(Duration.zero, f);
    final u16 = length == 3 ? v[1] | v[2] << 8 : 0;
    switch (v[0]) {
      case ObcConf.cmdDisconnect:
        later(() => p.disconnect(reason: v[1]));
      case ObcConf.cmdRejectNext:
        p._rejectNext = v[1];
      case ObcConf.cmdDelayNext:
        p._delayNext = Duration(milliseconds: u16);
      case ObcConf.cmdAddService:
        later(() => p.setServices(database(withExtra: true)));
      case ObcConf.cmdRemoveService:
        later(() => p.setServices(database(withExtra: false)));
      case ObcConf.cmdRestartAdvertising:
        if (v[1] > 2) throw const VirtualAttError(GattStatus.application(0x80));
        p.advertisement = ObcConf.advertisement(variant: v[1]);
      case ObcConf.cmdNotifyDuringRead:
        p._notifyDuringNextRead = true;
      case ObcConf.cmdRejectConnections:
        p._rejectConnections = v[1];
      case ObcConf.cmdNotifyPeriod:
        period = Duration(milliseconds: u16);
        restartTicker();
    }
  }

  controlPoint = VirtualCharacteristic(
    uuid: ObcConf.controlPoint,
    properties: const CharacteristicProperties(write: true),
    permissions: const GattPermissions(write: true),
    onWrite: (value, _) => command(value),
  );
  p.setServices(database(withExtra: false));
  return p;
}
