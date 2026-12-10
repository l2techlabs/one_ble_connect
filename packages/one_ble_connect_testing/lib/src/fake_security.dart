part of 'fake.dart';

/// Bonding.
mixin _Security on _FakeState {
  // ---------------------------------------------------------------------------------------------
  // Security.

  void _bondEvent(String deviceId, PlatformBondState state) => _gatt.add(
    PlatformGattEvent(
      deviceId: deviceId,
      kind: PlatformGattEventKind.bondStateChanged,
      bondState: state,
    ),
  );

  @override
  Future<PlatformBondState> getBondState(String deviceId) =>
      _run('getBondState', [deviceId], deviceId: deviceId, () {
        if (!_has('bondStateKnown')) return PlatformBondState.unknown;
        final p = _peripherals[deviceId];
        if (p == null) return PlatformBondState.none;
        if (p.bonded) return PlatformBondState.bonded;
        return p._bonding ? PlatformBondState.bonding : PlatformBondState.none;
      });

  @override
  Future<PlatformBondState> createBond(String deviceId) =>
      _run('createBond', [deviceId], deviceId: deviceId, () {
        if (!_has('bond')) throw _notSupported('createBond');
        final p = _peripherals[deviceId];
        if (p == null) throw _error(PlatformErrorCode.notFound, 'unknown device $deviceId');
        if (p.bonded) return PlatformBondState.bonded;
        if (p._bonding) return PlatformBondState.bonding;
        p._bonding = true;
        _bondEvent(deviceId, PlatformBondState.bonding);
        final outcome = p.bondOutcome;
        if (outcome != FakeBondOutcome.noAnswer) {
          _timer(Duration.zero, () {
            p._bonding = false;
            p.bonded = outcome == FakeBondOutcome.bonded;
            _bondEvent(deviceId, p.bonded ? PlatformBondState.bonded : PlatformBondState.none);
          });
        }
        return PlatformBondState.bonding;
      });

  @override
  Future<void> removeBond(String deviceId) =>
      _run('removeBond', [deviceId], deviceId: deviceId, () {
        if (!_has('removeBond')) throw _notSupported('removeBond');
        final p = _peripherals[deviceId];
        if (p == null || !p.bonded) return;
        p.bonded = false;
        _bondEvent(deviceId, PlatformBondState.none);
      });
}
