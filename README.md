# one_ble_connect

A free, complete Bluetooth Low Energy plugin for Flutter, with central and peripheral roles. BSD-3-Clause.

> **Status: Phase 0 (setup). Nothing is published or functional yet.** Android and iOS ship first as `1.0.0`;
> macOS, Web, Windows and Linux follow as `1.1.0`–`1.4.0`. See [PLAN.md](PLAN.md) and [docs/STATUS.md](docs/STATUS.md).

## Repository layout

| Path | What |
|---|---|
| `packages/one_ble_connect` | Public API and core logic (what apps import), with `example/` |
| `packages/one_ble_connect_platform_interface` | Platform interface |
| `packages/one_ble_connect_android` | Android implementation (Kotlin) |
| `packages/one_ble_connect_darwin` | iOS implementation (Swift; SwiftPM + CocoaPods) |
| `packages/one_ble_connect_testing` | Fake backend for testing apps without hardware |
| `packages/conformance` | Shared behaviour test suite (internal) |
| `test_bench/` | Independent BLE test peer (Python + Bumble) |
| `tool/verify` | The single check; CI runs it |

## Contributing

Run `tool/verify` before opening a pull request. Code must be original: designed from official platform documentation,
never copied or adapted from other BLE plugins.

## License

[BSD-3-Clause](LICENSE).
