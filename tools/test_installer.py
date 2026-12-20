"""Offline checks. The in-memory peer consumes the same bytes as the SPP transport."""
import hashlib
import io
import json
import struct
import tempfile
import unittest
import zipfile
import zlib
from pathlib import Path
from unittest.mock import AsyncMock, MagicMock, patch

import device
from auth_probe import ProtocolError, crypt, field, fields, frame
from installer import APP, FACE, Session, transfer
from packages import inspect_package


def rpk(path, width=212):
    out = io.BytesIO()
    with zipfile.ZipFile(out, "w") as archive:
        archive.writestr("manifest.json", json.dumps({
            "package": "org.test.pulse", "name": "Pulse", "versionName": "1.2.3",
            "versionCode": 2, "deviceTypeList": ["watch"], "config": {"designWidth": width}}))
        archive.writestr("META-INF/CERT", b"placeholder")
        archive.writestr("app.js", b"// test" * 500)
    path.write_bytes(out.getvalue())
    return path


def face(path):
    data = bytearray(128 + 12 + 440960)
    struct.pack_into("<II", data, 0, 0x1234A55A, 0x10203)
    struct.pack_into("<I", data, 32, 128)
    data[40:43] = b"123"
    data[104:108] = b"Test"
    struct.pack_into("<IHHI", data, 128, 0, 212, 520, 440960)
    path.write_bytes(data)
    return path


class Peer:
    tx, rx = bytes(range(16)), bytes(range(16, 32))

    def __init__(self, package):
        self.package = package
        self.parts, self.events, self.commands = [], [], []
        self.status = 0
        self.fail = self.missing = self.early = self.wrong = self.bad_digest = False
        self.session = Session(self, self.tx, self.rx)

    def reply(self, service, command, payload):
        body = field(1, service) + field(2, command)
        body += field({20: 22, 4: 6, 22: 24, 2: 4}[service], payload)
        self.events.append((3, 0, b"\1\2" + crypt(self.rx, body)))

    async def write(self, wire):
        seq = wire[3]
        body = wire[8:]
        assert wire == frame(3, seq, body)
        p = self.package
        identifier = p.identifier.encode()
        if body[:2] == b"\2\1":
            count, index = struct.unpack_from("<HH", body, 2)
            self.parts.append(body[6:])
            assert index == len(self.parts)
            if index == count or self.early:
                if not self.missing:
                    name = b"other" if self.wrong else identifier
                    if p.app:
                        self.reply(20, 2, field(4, field(1, 2 if self.fail else 0) + field(2, name)))
                    else:
                        self.reply(4, 5, field(7, field(1, name) + field(2, 0 if self.fail else 3)))
            if index % 4 == 0 or index == count:
                ack = (1, seq, b"")
                if p.app and index == count and not self.missing:
                    self.events.insert(-1, ack)
                else:
                    self.events.append(ack)
            return
        assert body[:2] == b"\1\2"
        packet = fields(crypt(self.tx, body[2:]))
        service, op = packet[1], packet[2]
        self.commands.append((service, op))
        self.events.append((1, seq, b""))
        if (service, op) == (2, 62):
            payload = field(44, field(1, 1) + field(2, 2000000))
        elif service in (20, 4) and op == 0:
            entries = [field(1, field(1, name) + field(3 if service == 20 else 5, 42))
                       for name in (b"other", identifier)]
            payload = field(1, b"".join(entries))
        elif (service, op) == (20, 1):
            assert fields(fields(packet[22])[2]) == {1: identifier, 2: 114514, 3: len(p.raw)}
            payload = field(3, field(1, self.status))
        elif (service, op) == (4, 4):
            assert fields(fields(packet[6])[6]) == {1: identifier, 2: len(p.raw), 3: 65536}
            payload = field(9, field(1, identifier) + field(2, self.status))
        else:
            assert (service, op) == (22, 0)
            digest = hashlib.md5(p.raw, usedforsecurity=False).digest()
            assert fields(fields(packet[24])[1]) == {1: 64 if p.app else 16, 2: digest, 3: len(p.raw)}
            payload = field(2, field(1, b"x" if self.bad_digest else digest)
                            + field(2, 0) + field(5, 512 if len(p.raw) < 500000 else 12288))
        self.reply(service, op, payload)

    async def read(self):
        if not self.events:
            raise TimeoutError()
        kind, self.received_seq, body = self.events.pop(0)
        return kind, body


class InstallTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        self.app = inspect_package(rpk(self.root / "test.rpk"))
        self.face = inspect_package(face(self.root / "test.bin"))

    def test_validation_and_snapshot(self):
        self.assertEqual(self.face.version, "1.2.3")
        self.assertEqual(len(self.face.preview), 440960)
        rpk(self.app.path, 460)
        with self.assertRaises(ValueError):
            inspect_package(self.app.path)
        self.assertNotEqual(self.app.raw, self.app.path.read_bytes())
        for package in (self.app, self.face):
            package.path.write_bytes(package.raw[:-50])
            with self.assertRaises(ValueError):
                inspect_package(package.path)

    async def test_read_only_operation(self):
        peer = Peer(self.app)
        with (patch.object(device, "WINDOWS", True), patch.object(device, "connect_spp", MagicMock()),
              patch.object(Session, "start", AsyncMock(return_value=peer.session))):
            inventory = await device.operate("001122334455", bytes(16), lambda _: None, None)
        self.assertEqual(peer.commands, [(2, 62), (20, 0), (4, 0)])
        self.assertEqual(inventory.entries[APP], {"other": 42, self.app.identifier: 42})
        self.assertTrue(inventory.contains(self.app))
        self.assertFalse(inventory.contains(self.face))
        del inventory.entries[FACE]
        self.assertIsNone(inventory.contains(self.face))
        self.assertEqual(peer.parts, [])

    async def test_both_formats(self):
        for p in (self.app, self.face):
            peer = Peer(p)
            progress = []
            result = await transfer(peer.session, p, lambda _: None, progress.append)
            self.assertEqual(result, "Installed" if p.app else "Installed and activated")
            self.assertEqual(progress[-1], 100)
            self.assertEqual(progress, sorted(progress))
            data = b"".join(peer.parts)
            self.assertEqual(data[:2], bytes([0, 64 if p.app else 16]))
            self.assertEqual(data[2:18], hashlib.md5(p.raw, usedforsecurity=False).digest())
            self.assertEqual(struct.unpack_from("<I", data, 18)[0], len(p.raw))
            self.assertEqual(data[22:-4], p.raw)
            self.assertEqual(zlib.crc32(data[:-4]), struct.unpack("<I", data[-4:])[0])

    async def test_refusal_stops_before_payload(self):
        for scenario in ("status", "bad_digest"):
            peer = Peer(self.face)
            setattr(peer, scenario, 3)
            with self.assertRaises(ProtocolError):
                await transfer(peer.session, self.face, lambda _: None, lambda _: None)
            self.assertEqual(peer.parts, [])

    async def test_ack_alone_is_not_success(self):
        for scenario in ("fail", "missing", "wrong", "early"):
            peer = Peer(self.app)
            setattr(peer, scenario, True)
            progress = []
            with self.assertRaises(ProtocolError):
                await transfer(peer.session, self.app, lambda _: None, progress.append)
            self.assertNotIn(100, progress)
