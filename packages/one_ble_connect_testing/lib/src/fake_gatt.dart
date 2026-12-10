part of 'fake.dart';

/// GATT client and link parameters.
mixin _Gatt on _FakeState {
  // ---------------------------------------------------------------------------------------------
  // GATT client.

  static int _propertyBits(CharacteristicProperties p) =>
      (p.read ? 0x02 : 0) |
      (p.writeWithoutResponse ? 0x04 : 0) |
      (p.write ? 0x08 : 0) |
      (p.notify ? 0x10 : 0) |
      (p.indicate ? 0x20 : 0);

  @override
  Future<List<PlatformService>> discoverServices(String deviceId) =>
      _onLink('discoverServices', deviceId, const [], (link) {
        final all = <VirtualService>[];
        void visit(VirtualService s) {
          if (all.any((x) => identical(x, s))) return;
          all.add(s);
          s.included.forEach(visit);
        }

        link.peripheral.services.forEach(visit);
        return [
          for (final s in all)
            PlatformService(
              uuid: s.uuid.value,
              handle: link.handle(s),
              isPrimary: s.primary,
              characteristics: [
                for (final c in s.characteristics)
                  PlatformCharacteristic(
                    uuid: c.uuid.value,
                    handle: link.handle(c),
                    properties: _propertyBits(c.properties),
                    descriptors: [
                      for (final d in c.descriptors)
                        PlatformDescriptor(uuid: d.uuid.value, handle: link.handle(d)),
                    ],
                  ),
              ],
              includedServiceHandles: [for (final i in s.included) link.handle(i)],
            ),
        ];
      });

  void _servicesChanged(VirtualPeripheral p) {
    final link = _links[p.id.value];
    if (link == null) return;
    // Like Android after onServiceChanged: the next discovery issues new handles for every
    // attribute (the counter keeps running, so numbers are never reused); every earlier handle
    // fails notFound.
    link.handleOf.clear();
    link.attributeAt.clear();
    if (_has('servicesChangedEvent')) {
      _gatt.add(
        PlatformGattEvent(deviceId: p.id.value, kind: PlatformGattEventKind.servicesChanged),
      );
    }
  }

  /// Control point "reject next" / "delay next": applied to the next ATT request of [p].
  Future<void> _peerRequest(VirtualPeripheral p) async {
    final delay = p._delayNext;
    p._delayNext = null;
    if (delay != null) await _sleep(delay);
    final reject = p._rejectNext;
    p._rejectNext = null;
    if (reject != null) throw _att(reject);
  }

  Future<Uint8List> _readValue(VirtualPeripheral p, VirtualCharacteristic c) async {
    await _peerRequest(p);
    final perm = c.permissions;
    if (!c.properties.read || !(perm.read || perm.encryptedRead)) {
      throw _att(GattStatus.readNotPermitted.code);
    }
    if (perm.encryptedRead && !p.bonded) throw _att(GattStatus.insufficientAuthentication.code);
    final List<int> value;
    try {
      value = await (c.onRead?.call() ?? c.value);
    } on VirtualAttError catch (e) {
      throw _att(e.status.code);
    }
    if (value.length > 512) throw _att(GattStatus.invalidAttributeLength.code);
    return Uint8List.fromList(value);
  }

  void _emitNotification(_Link link, VirtualCharacteristic c, Uint8List value) {
    final handle = link.handleOf[c];
    if (handle == null || c.subscription == null || link.closed) return;
    _gatt.add(
      PlatformGattEvent(
        deviceId: link.peripheral.id.value,
        kind: PlatformGattEventKind.notification,
        characteristicHandle: handle,
        value: value,
      ),
    );
  }

  void _notify(VirtualPeripheral p, VirtualCharacteristic c, Uint8List value) {
    final link = _links[p.id.value];
    if (link == null) return;
    if (profile.readCompletesWithNotification) {
      for (final read in link.pendingReads.remove(c) ?? const <Completer<Uint8List>>[]) {
        if (!read.isCompleted) read.complete(value);
      }
    }
    _emitNotification(link, c, value);
  }

  @override
  Future<Uint8List> readCharacteristic(String deviceId, int characteristicHandle) =>
      _onLink('readCharacteristic', deviceId, [characteristicHandle], (link) {
        final c = _attribute<VirtualCharacteristic>(link, characteristicHandle);
        final p = link.peripheral;
        final read = Completer<Uint8List>();
        final reads = link.pendingReads.putIfAbsent(c, () => [])..add(read);
        if (p._notifyDuringNextRead && c.subscription != null) {
          p._notifyDuringNextRead = false;
          c.notify();
        }
        unawaited(
          _readValue(p, c).then(
            (value) {
              reads.remove(read);
              if (read.isCompleted) {
                // The read was answered by a notification (B-GR-2): the response arrives as one.
                _emitNotification(link, c, value);
              } else {
                read.complete(value);
                // iOS cannot tell a read response from a notification on a subscribed value.
                if (_ios) _emitNotification(link, c, value);
              }
            },
            onError: (Object e, StackTrace s) {
              reads.remove(read);
              if (!read.isCompleted) read.completeError(e, s);
            },
          ),
        );
        return read.future;
      });

  /// Checks a characteristic write as the peer would; throws the ATT error.
  void _checkWrite(VirtualPeripheral p, VirtualCharacteristic c, Uint8List value, bool response) {
    final perm = c.permissions;
    final allowed = response ? c.properties.write : c.properties.writeWithoutResponse;
    if (!allowed || !(perm.write || perm.encryptedWrite)) {
      throw _att(GattStatus.writeNotPermitted.code);
    }
    if (value.length > 512) throw _att(GattStatus.invalidAttributeLength.code);
    if (perm.encryptedWrite && !p.bonded) throw _att(GattStatus.insufficientAuthentication.code);
  }

  Future<void> _applyWrite(VirtualCharacteristic c, Uint8List value, bool response) async {
    try {
      final onWrite = c.onWrite;
      if (onWrite == null) {
        c.value = Uint8List.fromList(value);
      } else {
        await onWrite(Uint8List.fromList(value), response);
      }
    } on VirtualAttError catch (e) {
      throw _att(e.status.code);
    }
  }

  @override
  Future<void> writeCharacteristic(
    String deviceId,
    int characteristicHandle,
    Uint8List value,
    PlatformWriteType type,
  ) => _onLink('writeCharacteristic', deviceId, [characteristicHandle, value, type], (link) async {
    final c = _attribute<VirtualCharacteristic>(link, characteristicHandle);
    final p = link.peripheral;
    final response = type == PlatformWriteType.withResponse;
    // The OS sends at most mtu − 3 bytes in a write command; it refuses longer values locally.
    if (!response && value.length > link.mtu - 3) {
      throw _error(PlatformErrorCode.invalidArgument, 'write without response over mtu − 3');
    }
    try {
      // A write command is not a request: the control point's reject/delay apply to requests.
      if (response) await _peerRequest(p);
      _checkWrite(p, c, value, response);
      final reliable = link.reliable;
      if (reliable != null && response) {
        reliable.add((c, Uint8List.fromList(value)));
      } else {
        await _applyWrite(c, value, response);
      }
    } on PlatformException {
      if (response) rethrow; // a write without response gets no answer, so no error either
    }
  });

  @override
  Future<Uint8List> readDescriptor(String deviceId, int descriptorHandle) =>
      _onLink('readDescriptor', deviceId, [descriptorHandle], (link) async {
        final d = _attribute<VirtualDescriptor>(link, descriptorHandle);
        final p = link.peripheral;
        await _peerRequest(p);
        if (!(d.permissions.read || d.permissions.encryptedRead)) {
          throw _att(GattStatus.readNotPermitted.code);
        }
        if (d.permissions.encryptedRead && !p.bonded) {
          throw _att(GattStatus.insufficientAuthentication.code);
        }
        final owner = d._owner;
        if (d.uuid == _cccdUuid && owner != null) {
          return Uint8List.fromList([_cccdBits(owner.subscription), 0]);
        }
        return Uint8List.fromList(d.value);
      });

  static int _cccdBits(SubscribeMode? mode) => switch (mode) {
    SubscribeMode.notify => 1,
    SubscribeMode.indicate => 2,
    _ => 0,
  };

  @override
  Future<void> writeDescriptor(String deviceId, int descriptorHandle, Uint8List value) =>
      _onLink('writeDescriptor', deviceId, [descriptorHandle, value], (link) async {
        final d = _attribute<VirtualDescriptor>(link, descriptorHandle);
        final p = link.peripheral;
        final owner = d._owner;
        if (d.uuid == _cccdUuid && owner != null) {
          // CoreBluetooth refuses CCCD writes; Android writes it like any descriptor.
          if (_ios) throw _notSupported('writing the CCCD');
          final mode = value.isEmpty
              ? null
              : value[0] & 1 != 0
              ? SubscribeMode.notify
              : value[0] & 2 != 0
              ? SubscribeMode.indicate
              : null;
          return _writeCccd(p, owner, mode);
        }
        await _peerRequest(p);
        if (!(d.permissions.write || d.permissions.encryptedWrite)) {
          throw _att(GattStatus.writeNotPermitted.code);
        }
        if (value.length > 512) throw _att(GattStatus.invalidAttributeLength.code);
        if (d.permissions.encryptedWrite && !p.bonded) {
          throw _att(GattStatus.insufficientAuthentication.code);
        }
        d.value = Uint8List.fromList(value);
      });

  Future<void> _writeCccd(VirtualPeripheral p, VirtualCharacteristic c, SubscribeMode? mode) async {
    await _peerRequest(p);
    if (mode == SubscribeMode.notify && !c.properties.notify ||
        mode == SubscribeMode.indicate && !c.properties.indicate) {
      throw _att(0xfd); // CCCD improperly configured
    }
    final before = c._subscription;
    c._subscription = mode;
    try {
      await c.onCccdWrite?.call(mode);
    } on VirtualAttError catch (e) {
      c._subscription = before;
      throw _att(e.status.code);
    }
  }

  @override
  Future<void> setNotifyMode(String deviceId, int characteristicHandle, PlatformNotifyMode mode) =>
      _onLink('setNotifyMode', deviceId, [characteristicHandle, mode], (link) {
        final c = _attribute<VirtualCharacteristic>(link, characteristicHandle);
        if (!c.properties.notify && !c.properties.indicate) {
          throw _error(PlatformErrorCode.notFound, 'characteristic has no CCCD');
        }
        var m = switch (mode) {
          PlatformNotifyMode.off => null,
          PlatformNotifyMode.notify => SubscribeMode.notify,
          PlatformNotifyMode.indicate => SubscribeMode.indicate,
        };
        // CoreBluetooth's setNotifyValue picks notify whenever the characteristic supports it.
        if (_ios && m != null) {
          m = c.properties.notify ? SubscribeMode.notify : SubscribeMode.indicate;
        }
        return _writeCccd(link.peripheral, c, m);
      });

  @override
  Future<void> beginReliableWrite(String deviceId) =>
      _onLink('beginReliableWrite', deviceId, const [], (link) {
        if (!_has('reliableWrite')) throw _notSupported('reliableWrite');
        link.reliable = [];
      });

  @override
  Future<void> executeReliableWrite(String deviceId) =>
      _onLink('executeReliableWrite', deviceId, const [], (link) async {
        if (!_has('reliableWrite')) throw _notSupported('reliableWrite');
        final writes = link.reliable;
        link.reliable = null;
        if (writes == null) {
          throw _error(PlatformErrorCode.gattError, 'no reliable write', nativeDomain: 'gattStack');
        }
        for (final (c, value) in writes) {
          await _applyWrite(c, value, true);
        }
      });

  @override
  Future<void> abortReliableWrite(String deviceId) =>
      _onLink('abortReliableWrite', deviceId, const [], (link) {
        if (!_has('reliableWrite')) throw _notSupported('reliableWrite');
        link.reliable = null;
      });

  // ---------------------------------------------------------------------------------------------
  // Link.

  @override
  void _setMtu(_Link link, int mtu) {
    if (mtu == link.mtu) return;
    link.mtu = mtu;
    _gatt.add(
      PlatformGattEvent(
        deviceId: link.peripheral.id.value,
        kind: PlatformGattEventKind.mtuChanged,
        mtu: mtu,
      ),
    );
  }

  @override
  Future<int> getMtu(String deviceId) => _onLink('getMtu', deviceId, const [], (l) => l.mtu);

  @override
  Future<int> maxWriteLength(String deviceId, PlatformWriteType type) =>
      _onLink('maxWriteLength', deviceId, [type], (link) {
        return type == PlatformWriteType.withoutResponse ? link.mtu - 3 : 512;
      });

  @override
  Future<int> requestMtu(String deviceId, int desired) =>
      _onLink('requestMtu', deviceId, [desired], (link) {
        final peer = min(profile.osMaxMtu, link.peripheral.maxMtu);
        final mtu = switch (profile.mtuBehaviour) {
          FakeMtuBehaviour.perRequest => max(23, min(desired, peer)),
          FakeMtuBehaviour.android34Once => link.mtuExchanged ? link.mtu : max(23, min(517, peer)),
          FakeMtuBehaviour.iosAutomatic => link.mtu,
        };
        link.mtuExchanged = true;
        _setMtu(link, mtu);
        return mtu;
      });

  @override
  Future<int> readRssi(String deviceId) => _onLink('readRssi', deviceId, const [], (link) {
    if (!_has('connectionRssi')) throw _notSupported('readRssi');
    return link.peripheral.rssi;
  });

  @override
  Future<void> requestConnectionPriority(String deviceId, PlatformConnectionPriority priority) =>
      _onLink('requestConnectionPriority', deviceId, [priority], (_) {
        if (!_has('connectionPriority')) throw _notSupported('requestConnectionPriority');
      });

  void _requirePhy() {
    if (_ios || _api < 26) throw _notSupported('PHY');
  }

  @override
  Future<PlatformPhyInfo> setPreferredPhy(
    String deviceId,
    List<PlatformPhy> tx,
    List<PlatformPhy> rx,
    PlatformCodedPhyOption coded,
  ) => _onLink('setPreferredPhy', deviceId, [tx, rx, coded], (link) {
    _requirePhy();
    PlatformPhy pick(List<PlatformPhy> wanted) {
      if (wanted.contains(PlatformPhy.le2M) && _has('phy2M')) return PlatformPhy.le2M;
      if (wanted.contains(PlatformPhy.leCoded) && _has('phyCoded')) return PlatformPhy.leCoded;
      return PlatformPhy.le1M;
    }

    return link.phy = PlatformPhyInfo(tx: pick(tx), rx: pick(rx));
  });

  @override
  Future<PlatformPhyInfo> readPhy(String deviceId) =>
      _onLink('readPhy', deviceId, const [], (link) {
        _requirePhy();
        return link.phy;
      });
}
