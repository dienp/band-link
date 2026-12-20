"""Test a Xiaomi V2 authentication and encrypted read over Windows Bluetooth."""
import argparse
import asyncio
import hashlib
import hmac
import os
import re
import select
import struct

from bleak import BleakClient, BleakScanner
from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
from cryptography.hazmat.primitives.ciphers.aead import AESCCM
from cryptography.hazmat.primitives.kdf.hkdf import HKDF

from probe import connect_spp, crc, session_request


class ProtocolError(Exception):
    pass


# Minimal protobuf wire format for WearPacket, Account and System.
def varint(n):
    result = bytearray()
    while n >= 128:
        result.append(128 | (n & 127))
        n >>= 7
    result.append(n)
    return bytes(result)


def field(number, value):
    if isinstance(value, int):
        return varint(number << 3) + varint(value)
    return varint((number << 3) | 2) + varint(len(value)) + value


def field_items(data):
    if not isinstance(data, bytes):
        raise ProtocolError("Missing protobuf data.")
    pos = 0

    def integer():
        nonlocal pos
        value = 0
        for shift in range(0, 64, 7):
            if pos == len(data):
                break
            byte = data[pos]
            pos += 1
            value |= (byte & 127) << shift
            if byte < 128 and value < 1 << 64:
                return value
        raise ProtocolError("Invalid protobuf integer.")

    while pos < len(data):
        tag = integer()
        number, kind = tag >> 3, tag & 7
        if not number or kind not in (0, 1, 2, 5):
            raise ProtocolError("Invalid protobuf field.")
        if kind == 0:
            yield number, integer()
        else:
            length = integer() if kind == 2 else {1: 8, 5: 4}[kind]
            if length > len(data) - pos:
                raise ProtocolError("Truncated protobuf field.")
            yield number, data[pos:pos + length]
            pos += length


def fields(data):
    return dict(field_items(data))


def frame(kind, seq, payload=b""):
    return struct.pack("<HBBHH", 0xa5a5, kind, seq, len(payload), crc(payload)) + payload


def crypt(key, data):
    # Xiaomi V2 uses the session direction key as the initial CTR block.
    cipher = Cipher(algorithms.AES(key), modes.CTR(key)).encryptor()
    return cipher.update(data) + cipher.finalize()


def confirm(key, phone, challenge, *, serial=False):
    watch, signature = challenge.get(1), challenge.get(2)
    if not isinstance(watch, bytes) or len(watch) != 16 or not isinstance(signature, bytes):
        raise ProtocolError("Invalid device challenge.")
    material = HKDF(algorithm=hashes.SHA256(), length=64, salt=phone + watch,
                    info=b"miwear-auth").derive(key)
    rx, tx = material[:16], material[16:32]
    expected = hmac.digest(rx, watch + phone, hashlib.sha256)
    if not hmac.compare_digest(expected, signature):
        raise ProtocolError("Band proof did not match the supplied key. No client proof sent.")
    # The band accepted OTHER over SPP but never answered System queries.
    # Use the Android-compatible serial profile and its fixed32 API version.
    if serial:
        companion = (field(1, 0) + b"\x15" + struct.pack("<f", 34.0)
                     + field(3, b"Band Link") + field(4, 224))
    else:
        companion = field(1, 15) + field(3, b"Band Link")
    nonce = material[36:40] + bytes(8)
    sealed = AESCCM(tx, tag_length=4).encrypt(nonce, companion, None)
    proof = field(1, hmac.digest(tx, phone + watch, hashlib.sha256)) + field(2, sealed)
    return rx, tx, proof


class Link:
    def __init__(self, client):
        self.client = client
        self.queue = asyncio.Queue(maxsize=64)
        self.buffer = bytearray()
        self.overflow = False
        self.trace = False

    def notify(self, _, chunk):
        if self.queue.full():
            self.overflow = True
        else:
            self.queue.put_nowait(bytes(chunk))

    async def write(self, data):
        if len(data) > self.client.mtu_size - 3:
            raise ProtocolError("BLE MTU too small for a single authentication frame.")
        await asyncio.wait_for(self.client.write_gatt_char(self.tx, data, response=False), 6)

    async def receive(self):
        return await self.queue.get()

    async def read(self):
        while True:
            if self.overflow:
                raise ProtocolError("BLE notification queue overflow.")
            if len(self.buffer) >= 8:
                marker, kind, seq, size, checksum = struct.unpack_from("<HBBHH", self.buffer)
                if marker != 0xa5a5:
                    raise ProtocolError("Unexpected V2 frame header.")
                if len(self.buffer) >= 8 + size:
                    payload = bytes(self.buffer[8:8 + size])
                    del self.buffer[:8 + size]
                    if crc(payload) != checksum:
                        raise ProtocolError("Bad V2 checksum.")
                    kind &= 15
                    self.received_seq = seq
                    if self.trace:
                        print(f"Frame type {kind}, sequence {seq}, {size} bytes.", flush=True)
                    if kind == 3:
                        await self.write(frame(1, seq))
                    return kind, payload
            self.buffer.extend(await self.receive())

    async def start(self):
        chars = {c.uuid[:8]: c for s in self.client.services if s.uuid.startswith("0000fe95")
                 for c in s.characteristics}
        if not {"00000050", "0000005e", "0000005f"} <= chars.keys():
            raise ProtocolError("Missing Xiaomi FE95 characteristics.")
        self.tx = chars["0000005f"]
        await self.client.start_notify(chars["0000005e"], self.notify)
        await self.client.read_gatt_char(chars["00000050"], use_cached=False)
        await self.start_session()

    async def start_session(self):
        await self.write(session_request())
        kind, body = await self.read()
        if kind != 2 or body[:1] != b"\x02":
            raise ProtocolError("Expected a V2 session response.")

    async def exchange(self, seq, service, command, body=b"", tx=None, rx=None):
        packet = field(1, service) + field(2, command) + body
        payload = b"\x01\x02" + crypt(tx, packet) if tx else b"\x01\x01" + packet
        await self.write(frame(3, seq, payload))
        while True:
            kind, payload = await self.read()
            if kind == 0:
                raise ProtocolError("Band rejected the transport frame.")
            if kind == 2:
                raise ProtocolError("Band reset the session.")
            if kind != 3 or len(payload) < 2 or payload[0] & 15 != 1:
                continue
            opcode, data = payload[1], payload[2:]
            if opcode == 2 and rx:
                data = crypt(rx, data)
            elif opcode != 1:
                continue
            reply = fields(data)
            if self.trace and all(isinstance(reply.get(i), int) for i in (1, 2)):
                print(f"Reply service {reply[1]}, command {reply[2]}, opcode {opcode}.", flush=True)
            if reply.get(1) != service:
                continue
            if reply.get(2) != command:
                # Some firmware identifies a System report by its payload variant.
                if not (service == 2 and command == 62 and opcode == 2
                        and 4 in reply and 44 in fields(reply[4])):
                    continue
            if 100 in reply:
                raise ProtocolError("Band returned a service error.")
            if tx and opcode != 2:
                raise ProtocolError("Refusing an unencrypted storage reply.")
            return fields(reply.get(3 if service == 1 else 4))


class SerialLink(Link):
    """Windows RFCOMM uses the same V2 messages after a serial greeting."""

    async def write(self, data):
        await asyncio.to_thread(self.client.sendall, data)

    async def receive(self):
        # Cancelling a blocking recv in a worker can silently consume the next
        # reply. Poll for readability first, so a timed-out query can be followed
        # by another read on the same socket.
        while not (await asyncio.to_thread(select.select, [self.client], [], [], 0.2))[0]:
            pass
        data = await asyncio.to_thread(self.client.recv, 4096)
        if not data:
            raise ProtocolError("Band closed the serial connection.")
        return data

    async def start(self):
        self.client.settimeout(15)
        await self.write(bytes.fromhex("badcfe00c00300000100ef"))
        await self.start_session()


def account(reply, expected):
    if isinstance(reply.get(3), int):
        raise ProtocolError(f"Band returned account error {reply[3]}.")
    return fields(reply.get(expected))


async def open_session(client, key, transport=Link, trace=False, report=print):
    link = transport(client)
    link.trace = trace
    report("Opening V2 session.")
    await asyncio.wait_for(link.start(), 20)
    phone = os.urandom(16)
    report("Verifying the band.")
    request = field(3, field(30, field(1, phone)))
    reply = await asyncio.wait_for(link.exchange(0, 1, 26, request), 10)
    rx, tx, proof = confirm(key, phone, account(reply, 31), serial=isinstance(link, SerialLink))
    report("Waiting for authentication.")
    request = field(3, field(32, proof))
    reply = await asyncio.wait_for(link.exchange(1, 1, 27, request, rx=rx), 20)
    if account(reply, 33).get(1) != 1:
        raise ProtocolError("Band declined authentication.")
    if isinstance(link, SerialLink):
        await asyncio.sleep(1)
    return link, tx, rx


async def authenticate(client, key, transport=Link, trace=False):
    link, tx, rx = await open_session(client, key, transport, trace)
    print("Band confirmed authentication. Requesting encrypted storage info.", flush=True)
    try:
        system = await asyncio.wait_for(link.exchange(2, 2, 62, tx=tx, rx=rx), 10)
    except TimeoutError:
        print("Storage timed out. Checking encrypted battery status.", flush=True)
        status = await asyncio.wait_for(link.exchange(3, 2, 1, tx=tx, rx=rx), 10)
        capacity = fields(fields(status.get(2)).get(1)).get(1)
        if not isinstance(capacity, int) or not 0 <= capacity <= 100:
            raise ProtocolError("Invalid battery reading.")
        print(f"Encrypted battery reply received. Charge {capacity}%.", flush=True)
        return None
    storage = fields(system.get(44))
    used, total = storage.get(1), storage.get(2)
    if not (isinstance(used, int) and isinstance(total, int) and 0 <= used <= total and total):
        raise ProtocolError("Invalid storage data.")
    return used, total


def prompt_key():
    import tkinter as tk
    from tkinter import simpledialog
    root = tk.Tk()
    root.withdraw()
    root.attributes("-topmost", True)
    try:
        value = simpledialog.askstring(
            "Band Link", "Enter the 32-digit hexadecimal Band 11 AuthKey.\n"
            "Used locally once for authentication and a storage read.",
            show="*", parent=root)
    finally:
        root.destroy()
    if value is None:
        raise SystemExit("Cancelled before connecting.")
    if not re.fullmatch(r"(?:0[xX])?[0-9a-fA-F]{32}", value.strip()):
        raise SystemExit("Invalid AuthKey format. No connection made.")
    return bytes.fromhex(value.strip()[-32:])


async def run(address, key, serial=False, trace=False):
    if serial:
        print("Opening Windows Bluetooth serial service.", flush=True)
        with await asyncio.to_thread(connect_spp, address) as sock:
            result = await authenticate(sock, key, SerialLink, trace)
            if result:
                print(f"Encrypted storage reply received. Used {result[0]}, total {result[1]}.")
        print("Disconnected.")
        return
    print("Waiting for your band.", flush=True)
    device = await BleakScanner.find_device_by_address(address, timeout=45)
    if device is None:
        raise ProtocolError("Band not advertising. Check the phone connection and band screen.")
    async with BleakClient(device, timeout=20, winrt={"use_cached_services": False}) as client:
        result = await authenticate(client, key, trace=trace)
        if result:
            print(f"Encrypted storage reply received. Used {result[0]}, total {result[1]}.")
    print("Disconnected.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("address")
    parser.add_argument("--serial", action="store_true", help="Use paired Windows Bluetooth Classic instead of BLE.")
    parser.add_argument("--trace", action="store_true", help="Show frame metadata only.")
    args = parser.parse_args()
    if not re.fullmatch(r"(?i)([0-9a-f]{2}:){5}[0-9a-f]{2}", args.address):
        parser.error("Expected a Bluetooth address like AA:BB:CC:DD:EE:FF")
    try:
        asyncio.run(run(args.address.upper(), prompt_key(), args.serial, args.trace))
    except ProtocolError as exc:
        raise SystemExit(str(exc))
    except TimeoutError:
        raise SystemExit("Timed out during the last reported step.")
    except Exception as exc:
        raise SystemExit(f"Bluetooth test stopped ({type(exc).__name__}).")
