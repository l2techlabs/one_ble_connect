"""Throwaway spike b: Bumble peripheral on the Android emulator's virtual radio (netsim).

Advertises name OBC-SPIKE with one service holding a readable characteristic.
Usage: test_bench/.venv/bin/python spikes/b_bumble_emulator/peripheral.py [transport]
"""
import asyncio
import sys

from bumble.core import AdvertisingData
from bumble.device import Device
from bumble.gatt import Characteristic, Service
from bumble.hci import Address
from bumble.transport import open_transport

SERVICE = "6E400000-0B1E-4C0A-9E0C-00000000A001"
CHAR = "6E400001-0B1E-4C0A-9E0C-00000000A001"
VALUE = bytes.fromhex("0B1E5A1E")


async def main(transport: str) -> None:
    async with await open_transport(transport) as (source, sink):
        device = Device.with_hci("OBC-SPIKE", Address("F0:F1:F2:F3:F4:F5"), source, sink)
        device.add_service(
            Service(SERVICE, [Characteristic(CHAR, Characteristic.Properties.READ, Characteristic.READABLE, VALUE)])
        )
        device.on("connection", lambda c: print(f"SPIKE_B connected {c.peer_address}", flush=True))
        await device.power_on()
        adv = bytes(AdvertisingData([(AdvertisingData.COMPLETE_LOCAL_NAME, b"OBC-SPIKE")]))
        await device.start_advertising(advertising_data=adv, auto_restart=True)
        print("SPIKE_B advertising", flush=True)
        await asyncio.get_running_loop().create_future()


if __name__ == "__main__":
    asyncio.run(main(sys.argv[1] if len(sys.argv) > 1 else "android-netsim"))
