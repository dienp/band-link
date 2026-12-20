"""Interactive Windows Bluetooth pairing for a selected band. Does not unpair."""
import argparse
import asyncio
import ctypes
import re

from bleak import BleakScanner
from winrt.windows.devices.bluetooth import BluetoothLEDevice
from winrt.windows.devices.enumeration import DeviceInformation, DevicePairingKinds, DevicePairingProtectionLevel


def pairing_request(_, request):
    # The user approved the selected device locally. Never accept a PIN challenge.
    if request.pairing_kind == DevicePairingKinds.CONFIRM_ONLY:
        request.accept()

async def pair(address):
    text = (f"Start Windows pairing with the band ending in {address[-5:]}?\n\n"
            "Keep the band nearby and your phone's Bluetooth off. "
            "Windows will save an encrypted pairing without comparing codes. "
            "No QR scan is needed for this test.")
    if ctypes.windll.user32.MessageBoxW(None, text, "Band Link", 0x40124) != 6:
        raise SystemExit("Cancelled before pairing.")
    target = await BleakScanner.find_device_by_address(address, timeout=20)
    if not target:
        raise SystemExit("No matching advertisement.")
    device = await BluetoothLEDevice.from_bluetooth_address_async(int(address.replace(":", ""), 16))
    if not device:
        raise SystemExit("Windows could not open the device.")
    try:
        info = await DeviceInformation.create_from_id_async(device.device_information.id)
        if info.pairing.is_paired:
            print("Already paired.")
            return
        if not info.pairing.can_pair:
            raise SystemExit("Pairing is unavailable.")
        custom = info.pairing.custom
        token = custom.add_pairing_requested(pairing_request)
        try:
            print("Starting Windows pairing.", flush=True)
            result = await custom.pair_with_protection_level_async(
                DevicePairingKinds.CONFIRM_ONLY, DevicePairingProtectionLevel.ENCRYPTION
            )
            print("Windows pairing result", result.status.name, flush=True)
        finally:
            custom.remove_pairing_requested(token)
        updated = await DeviceInformation.create_from_id_async(info.id)
        if not updated.pairing.is_paired:
            raise SystemExit("Windows did not retain a pairing.")
        print("Confirmed Windows pairing.")
    finally:
        device.close()


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("address")
    address = parser.parse_args().address.upper()
    if not re.fullmatch(r"([0-9A-F]{2}:){5}[0-9A-F]{2}", address):
        parser.error("Expected an address like AA:BB:CC:DD:EE:FF")
    asyncio.run(pair(address))
