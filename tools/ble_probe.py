"""Discover Band 11 devices, inspect services or explicitly test a V2 session."""
import argparse
import asyncio
import re
from bleak import BleakClient, BleakScanner
from probe import has_response, session_request


async def check_session(client):
    chars = {c.uuid[:8]: c for service in client.services
             if service.uuid.startswith("0000fe95") for c in service.characteristics}
    if not {"00000050", "0000005e", "0000005f"} <= chars.keys():
        raise RuntimeError("Missing Xiaomi FE95 session characteristics.")
    received = bytearray()
    ready = asyncio.Event()

    def notify(_, data):
        if len(received) + len(data) > 65536:
            ready.set()
            return
        received.extend(data)
        if has_response(received):
            ready.set()

    await asyncio.wait_for(client.start_notify(chars["0000005e"], notify), 10)
    info = await asyncio.wait_for(client.read_gatt_char(chars["00000050"], use_cached=False), 6)
    print("Xiaomi service descriptor length", len(info))
    await asyncio.wait_for(client.write_gatt_char(chars["0000005f"], session_request(), response=False), 6)
    try:
        await asyncio.wait_for(ready.wait(), 8)
    except TimeoutError:
        raise TimeoutError("No valid Xiaomi session response within 8 seconds.") from None
    if not has_response(received):
        raise RuntimeError("Too much data without a valid Xiaomi session response.")
    print("Valid V2 session response. Closing before authentication.")


async def probe(address, timeout, session):
    if not address:
        devices = await BleakScanner.discover(timeout=timeout, return_adv=True)
        matches = [d for d, a in devices.values() if "band 11" in (a.local_name or d.name or "").lower()
                   or any(key.startswith("0000fe95") for key in a.service_data)]
        for device in matches:
            print(device.name or "Xiaomi candidate", device.address)
        if not matches:
            print("No Band 11 advertisements identified.")
        return
    device = await BleakScanner.find_device_by_address(address, timeout=timeout)
    if device is None:
        raise RuntimeError("No matching advertisement. Scan without an address and check every pair.")
    else:
        adv = device.details.adv or device.details.scan
        print("Received advertisement from target.", device.name,
              "connectable", adv.is_connectable, "directed", adv.is_directed,
              "address type", adv.bluetooth_address_type.name,
              "RSSI", adv.raw_signal_strength_in_dbm)
    async with BleakClient(device, timeout=18, winrt={"use_cached_services": False}) as client:
        print("BLE connection open:", client.is_connected, "MTU:", client.mtu_size)
        for service in client.services:
            print(service.uuid, [(c.uuid[:8], c.properties) for c in service.characteristics])
        for code, name in [("2a24", "Model"), ("2a26", "Firmware"), ("2a19", "Battery")]:
            char = client.services.get_characteristic("0000" + code + "-0000-1000-8000-00805f9b34fb")
            if char and "read" in char.properties:
                try:
                    data = await asyncio.wait_for(client.read_gatt_char(char, use_cached=False), 4)
                    print(name, data[0] if code == "2a19" else data.decode(errors="replace"))
                except Exception as exc:
                    print(name, "unavailable", exc)
        if session:
            await check_session(client)
    print("BLE connection closed:", not client.is_connected)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("address", nargs="?", help="Exact Bluetooth address. Omit to list candidates.")
    parser.add_argument("--session", action="store_true", help="Send a session request and stop before authentication.")
    parser.add_argument("--timeout", type=float, default=15)
    args = parser.parse_args()
    if args.session and not args.address:
        parser.error("--session requires an explicit Bluetooth address")
    if args.address and not re.fullmatch(r"(?i)([0-9a-f]{2}:){5}[0-9a-f]{2}", args.address):
        parser.error("Expected a Bluetooth address like AA:BB:CC:DD:EE:FF")
    try:
        asyncio.run(probe((args.address or "").upper(), args.timeout, args.session))
    except Exception as exc:
        raise SystemExit(f"BLE test failed. {type(exc).__name__} {exc}")
