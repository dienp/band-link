"""Test the owner's Windows RFCOMM link without pairing, credentials or installation."""
import argparse
import ctypes
import re
import socket
import struct
import time
import uuid


def connect_spp(address):
    """Resolve the Serial Port service using Winsock SDP, instead of hardcoding a channel."""
    ws = ctypes.WinDLL("ws2_32")
    connect = ws.connect
    connect.argtypes = [ctypes.c_size_t, ctypes.c_char_p, ctypes.c_int]
    connect.restype = ctypes.c_int
    guid = uuid.UUID("00001101-0000-1000-8000-00805f9b34fb")
    target = struct.pack("<HQ16sI", socket.AF_BLUETOOTH, int(address.replace(":", ""), 16), guid.bytes_le, 0)
    sock = socket.socket(socket.AF_BLUETOOTH, socket.SOCK_STREAM, socket.BTPROTO_RFCOMM)
    if connect(sock.fileno(), target, len(target)):
        error = ws.WSAGetLastError()
        sock.close()
        raise ctypes.WinError(error)
    return sock


def crc(data):
    value = 0
    for byte in data:
        value ^= byte
        for _ in range(8):
            value = (value >> 1) ^ (0xA001 if value & 1 else 0)
    return value


def has_response(data):
    for i in range(len(data) - 7):
        preamble, kind, seq, length, check = struct.unpack_from("<HBBHH", data, i)
        if preamble == 0xa5a5 and kind & 15 == 2:
            payload = data[i + 8:i + 8 + length]
            if len(payload) == length and payload[:1] == b'\x02' and crc(payload) == check:
                return True
    return False


def session_request():
    config = bytes.fromhex("01 010300010000 02020000fc 0302002000 0402001027")
    return struct.pack("<HBBHH", 0xa5a5, 2, 0, len(config), crc(config)) + config


def handshake(sock):
    sock.settimeout(8)
    sock.sendall(bytes.fromhex("badcfe00c00300000100ef"))
    sock.sendall(session_request())
    response = bytearray()
    deadline = time.monotonic() + 10
    while time.monotonic() < deadline and len(response) < 65536:
        sock.settimeout(max(.1, deadline - time.monotonic()))
        chunk = sock.recv(1024)
        if not chunk:
            break
        print(f"Received {len(chunk)} bytes", flush=True)
        response.extend(chunk)
        if has_response(response):
            print("Band returned a valid V2 session response. Closing before authentication.")
            return True
    return False


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("address")
    parser.add_argument("--channel", type=int, choices=range(1, 31))
    args = parser.parse_args()
    if not re.fullmatch(r"(?i)([0-9a-f]{2}:){5}[0-9a-f]{2}", args.address):
        parser.error("Expected a Bluetooth address like AA:BB:CC:DD:EE:FF")
    stage = "RFCOMM connection"
    try:
        if args.channel:
            stream = socket.socket(socket.AF_BLUETOOTH, socket.SOCK_STREAM, socket.BTPROTO_RFCOMM)
            stream.settimeout(15)
            stream.connect((args.address, args.channel))
        else:
            stream = connect_spp(args.address)
        with stream:
            print("Windows opened RFCOMM.", flush=True)
            stage = "V2 session response"
            if not handshake(stream):
                raise SystemExit("No valid response.")
    except OSError as exc:
        raise SystemExit(f"{stage} failed. {exc}")
