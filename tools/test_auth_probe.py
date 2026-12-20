import asyncio
import hmac
import socket
import unittest
from types import SimpleNamespace
from unittest.mock import patch

from cryptography.hazmat.primitives.ciphers.aead import AESCCM

from auth_probe import ProtocolError, SerialLink, authenticate, crypt, field, fields, frame
from probe import session_request

KEY = bytes(range(16))


def mac(key, data):
    return hmac.digest(key, data, "sha256")


class Band:
    mtu_size = 517
    services = [SimpleNamespace(uuid="0000fe95", characteristics=[
        SimpleNamespace(uuid="000000" + suffix) for suffix in ("50", "5e", "5f")
    ])]

    def __init__(self, mode="ok"):
        self.mode = mode
        self.commands = []
        self.acks = []

    async def start_notify(self, char, notify):
        self.notify = notify

    async def read_gatt_char(self, char, use_cached):
        return bytes(3)

    async def write_gatt_char(self, char, data, response):
        assert char.uuid == "0000005f" and response is False
        if data == session_request():
            self.notify(None, frame(2, 0, b"\x02"))
            return
        if data[2] == 1:
            self.acks.append(data[3])
            return
        seq = data[3]
        self.commands.append(seq)
        assert data[2] == 3
        if seq == 0:
            assert data[8:10] == b"\x01\x01"
            request = fields(data[10:])
            assert (request[1], request[2]) == (1, 26)
            phone = fields(fields(request[3])[30])[1]
            watch = bytes(range(16, 32))
            prk = mac(phone + watch, KEY)
            first = mac(prk, b"miwear-auth\x01")
            second = mac(prk, first + b"miwear-auth\x02")
            self.rx, self.tx = first[:16], first[16:]
            self.nonce = second[4:8] + bytes(8)
            self.proof = mac(self.tx, phone + watch)
            signature = mac(self.rx, watch + phone)
            challenge = field(1, watch) + field(2, signature)
            reply = b"\x01\x01\x08\x01\x10\x1a" + field(3, field(31, challenge))
        elif seq == 1:
            proof = fields(fields(fields(data[10:])[3])[32])
            assert proof[1] == self.proof
            companion = AESCCM(self.tx, tag_length=4).decrypt(self.nonce, proof[2], None)
            assert fields(companion)[3] == b"Band Link"
            if self.mode == "serial":
                assert fields(companion) == {1: 0, 2: b"\x00\x00\x08B", 3: b"Band Link", 4: 224}
            result = field(1, int(self.mode != "deny"))
            reply = b"\x01\x01\x08\x01\x10\x1b" + field(3, field(33, result))
        else:
            assert seq == 2 and data[8:10] == b"\x01\x02"
            assert crypt(self.tx, data[10:]) == b"\x08\x02\x10\x3e"
            storage = field(1, 125) + field(2, 1000)
            packet = b"\x08\x02\x10\x3e" + field(4, field(44, storage))
            reply = (b"\x01\x01" + packet if self.mode == "plain"
                     else b"\x01\x02" + crypt(self.rx, packet))
        # ACK and a partial frame in one notification, remainder in another.
        wire = frame(1, seq) + frame(3, seq, reply)
        self.notify(None, wire[:13])
        self.notify(None, wire[13:])


@patch("builtins.print")
class AuthenticationTest(unittest.IsolatedAsyncioTestCase):
    async def test_serial_read(self, _):
        band = Band("serial")
        client, peer = socket.socketpair()
        with client, peer:
            peer.settimeout(4)
            band.notify = lambda _, data: peer.sendall(data)

            async def emulate():
                stream = bytearray()
                while len(stream) < 11:
                    stream.extend(await asyncio.to_thread(peer.recv, 1024))
                self.assertEqual(stream[:11].hex(), "badcfe00c00300000100ef")
                del stream[:11]
                while len(band.acks) < 3:
                    size = 8 + int.from_bytes(stream[4:6], "little")
                    if len(stream) < size:
                        chunk = await asyncio.to_thread(peer.recv, 1024)
                        self.assertTrue(chunk)
                        stream.extend(chunk)
                        continue
                    packet = bytes(stream[:size])
                    del stream[:size]
                    await band.write_gatt_char(band.services[0].characteristics[2], packet, False)

            result, _ = await asyncio.wait_for(asyncio.gather(
                authenticate(client, KEY, SerialLink), emulate()), 6)
            self.assertEqual(result, (125, 1000))
            self.assertEqual(band.commands, [0, 1, 2])

    async def test_read(self, log):
        band = Band()
        self.assertEqual(await authenticate(band, KEY), (125, 1000))
        self.assertEqual(band.acks, [0, 1, 2])
        self.assertNotIn(KEY.hex(), str(log.mock_calls))

    async def test_bad_proof_stops_before_confirm(self, _):
        band = Band()
        with self.assertRaisesRegex(ProtocolError, "proof did not match"):
            await authenticate(band, bytes(16))
        self.assertEqual(band.commands, [0])

    async def test_rejected_confirmation_stops_before_read(self, _):
        band = Band("deny")
        with self.assertRaisesRegex(ProtocolError, "declined"):
            await authenticate(band, KEY)
        self.assertEqual(band.commands, [0, 1])

    async def test_no_plaintext_fallback(self, _):
        with self.assertRaisesRegex(ProtocolError, "unencrypted"):
            await authenticate(Band("plain"), KEY)

    def test_ctr_vector(self, _):
        key = bytes.fromhex("2b7e151628aed2a6abf7158809cf4f3c")
        plain = bytes.fromhex("6bc1bee22e409f96e93d7e117393172a") * 2
        self.assertEqual(crypt(key, plain).hex(),
                         "14f42f3141958835925097f1ac005c504d271f9022197c014f5a8dee8f83adaf")
