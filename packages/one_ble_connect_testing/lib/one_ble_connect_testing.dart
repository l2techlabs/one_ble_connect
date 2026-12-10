/// Fake backend and scripted virtual devices for unit-testing apps that use one_ble_connect
/// (api.md §10.2, ADR-0009): central side. Peripheral-role, L2CAP, background and accessory fakes
/// follow in T-215b.
library;

export 'src/fake.dart'
    show
        FakeBle,
        FakeBondOutcome,
        FakeCall,
        FakeErrorKind,
        VirtualAdvertisement,
        VirtualAttError,
        VirtualCharacteristic,
        VirtualDescriptor,
        VirtualPeripheral,
        VirtualService;
export 'src/fake_profile.dart' show FakeMtuBehaviour, FakeProfile, FakeScanThrottle;
