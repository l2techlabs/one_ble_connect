part of 'fake.dart';

/// Connections.
mixin _Connections on _FakeState {
  // ---------------------------------------------------------------------------------------------
  // Connections.

  void _connectionEvent(String id, PlatformConnectionState state, [PlatformErrorDetails? error]) =>
      _connection.add(PlatformConnectionEvent(deviceId: id, state: state, error: error));

  @override
  Future<void> connect(String deviceId, PlatformConnectOptions options) {
    _record('connect', [deviceId, options], deviceId: deviceId);
    try {
      _requirePoweredOn();
      _requirePermissions([
        if (_ios) 'CBManagerAuthorization' else if (_api >= 31) 'BLUETOOTH_CONNECT',
      ]);
    } on PlatformException catch (e) {
      return Future.error(e);
    }
    if (_links.containsKey(deviceId)) return Future.value();
    final existing = _pending[deviceId];
    if (existing != null) return existing.done.future;
    final pending = _pending[deviceId] = _PendingConnect();
    _connectionEvent(deviceId, PlatformConnectionState.connecting);
    final failure = _takeFailure('connect', deviceId);
    _timer(_delayFor('connect', deviceId), () {
      if (_pending[deviceId] != pending) return; // cancelled meanwhile
      if (failure != null) {
        _pending.remove(deviceId);
        pending.done.completeError(failure);
        _connectionEvent(
          deviceId,
          PlatformConnectionState.disconnected,
          failure.details as PlatformErrorDetails,
        );
        return;
      }
      pending.ready = true;
      _retryConnect(deviceId);
    });
    return pending.done.future;
  }

  /// Completes a pending connect once its peripheral is added, advertising and connectable.
  @override
  void _retryConnect(String deviceId) {
    final pending = _pending[deviceId];
    final p = _peripherals[deviceId];
    if (pending == null || !pending.ready || p == null) return;
    if (!p.advertising || !p.advertisement.connectable) return;
    _pending.remove(deviceId);
    final link = _links[deviceId] = _Link(p);
    _connectionEvent(deviceId, PlatformConnectionState.connected);
    pending.done.complete();
    if (p._rejectConnections > 0) {
      // Accepted, then terminated before the ATT MTU exchange (connect.failure).
      p._rejectConnections--;
      link.doomed = true;
      _timer(const Duration(milliseconds: 50), () {
        if (_links[deviceId] == link) _dropLink(deviceId, 0x13);
      });
    } else if (profile.mtuBehaviour == FakeMtuBehaviour.iosAutomatic) {
      _setMtu(link, min(profile.osMaxMtu, p.maxMtu));
    }
  }

  @override
  Future<void> disconnect(String deviceId) =>
      _run('disconnect', [deviceId], deviceId: deviceId, () {
        final pending = _pending.remove(deviceId);
        if (pending != null) {
          pending.done.completeError(_error(PlatformErrorCode.cancelled, 'connect cancelled'));
          _connectionEvent(deviceId, PlatformConnectionState.disconnected);
        }
        final link = _links[deviceId];
        if (link != null) {
          _connectionEvent(deviceId, PlatformConnectionState.disconnecting);
          _closeLink(link);
          _connectionEvent(deviceId, PlatformConnectionState.disconnected);
        }
      });

  @override
  void _closeLink(_Link link) {
    link.closed = true;
    if (!link.lost.isCompleted) link.lost.complete();
    _links.remove(link.peripheral.id.value);
    _resetSubscriptions(link.peripheral);
    final error = _error(PlatformErrorCode.disconnected, 'link lost');
    for (final reads in link.pendingReads.values) {
      for (final c in reads) {
        if (!c.isCompleted) c.completeError(error);
      }
    }
  }

  @override
  void _resetSubscriptions(VirtualPeripheral p) {
    void visit(VirtualService s) {
      for (final c in s.characteristics) {
        c._subscription = null;
      }
      s.included.forEach(visit);
    }

    p.services.forEach(visit);
  }

  /// Link lost with HCI [reason] (peer drop, out of range, radio off). The `disconnected` event is
  /// sent before operations in flight fail, as native sends events and replies from one serial
  /// queue in order (ble_api.dart).
  @override
  void _dropLink(String deviceId, int reason) {
    final link = _links[deviceId];
    if (link == null) return;
    _connectionEvent(
      deviceId,
      PlatformConnectionState.disconnected,
      // Android reports the HCI reason as the GATT status; CoreBluetooth reports its own CBError
      // (supervision timeout → connectionTimeout, anything else → peripheralDisconnected).
      _ios
          ? PlatformErrorDetails(
              code: PlatformErrorCode.disconnected,
              nativeCode: reason == 0x08 ? 6 : 7,
              nativeName: reason == 0x08
                  ? 'CBErrorConnectionTimeout'
                  : 'CBErrorPeripheralDisconnected',
              nativeDomain: 'CBErrorDomain',
            )
          : PlatformErrorDetails(
              code: PlatformErrorCode.disconnected,
              nativeCode: reason,
              nativeDomain: 'gattStack',
            ),
    );
    _closeLink(link);
  }
}
