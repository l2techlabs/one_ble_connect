# test_bench

The independent BLE test peer (PLAN.md §5, Appendix C), built on [Bumble](https://github.com/google/bumble)
(Google's Python Bluetooth stack, Apache-2.0). It is a test tool only: never a dependency of any published package.
It does not use one_ble_connect, so a bug in the plugin cannot hide a matching bug in the peer.

## Setup

```sh
mise trust test_bench/mise.toml   # once per clone
tool/bench-setup          # creates test_bench/.venv from the pinned Python and requirements.txt
tool/bench-setup --relock # after changing requirements.in
```

- Python is pinned in `mise.toml` (Bumble needs >= 3.11; macOS system Python is 3.9).
- Without mise (CI), the Python on PATH (or `$BENCH_PYTHON`) must match the pinned version exactly.
- `requirements.in` lists direct dependencies; `requirements.txt` is the exact lock.
