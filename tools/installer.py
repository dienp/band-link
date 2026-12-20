"""Authenticated Xiaomi SPP package service. A session belongs to one operation."""
import asyncio
import hashlib
import struct
import zlib

from auth_probe import ProtocolError, SerialLink, crypt, field, field_items, fields, frame, open_session

APP, FACE, MASS = 20, 4, 22
PAYLOAD = {APP: 22, FACE: 6, MASS: 24, 2: 4}
STATUS = {1: "Band is busy", 2: "Package already exists", 3: "Insufficient storage",
          4: "Battery too low", 5: "Downgrade refused", 6: "Operation unsupported",
          7: "Package limit reached", 8: "Band network error", 255: "Preparation failed"}


class Session:
    def __init__(self, link, tx, rx):
        self.link, self.tx, self.rx = link, tx, rx
        self.sequence = 2

    @classmethod
    async def start(cls, client, key, report):
        return cls(*await open_session(client, key, SerialLink, report=report))

    async def send(self, data):
        seq = self.sequence
        self.sequence = (seq + 1) % 256
        await self.link.write(frame(3, seq, data))
        return seq

    async def event(self):
        """Keep cumulative ACKs separate from application responses."""
        while True:
            kind, payload = await self.link.read()
            if kind == 1:
                return 0, self.link.received_seq, {}
            if kind in (0, 2):
                raise ProtocolError("Transfer rejected or session interrupted. Reconnect the band.")
            if kind != 3 or payload[:2] != bytes([1, 2]):
                continue
            packet = fields(crypt(self.rx, payload[2:]))
            service, command = packet.get(1), packet.get(2)
            if service not in PAYLOAD:
                continue
            if 100 in packet:
                raise ProtocolError(f"Band rejected request {service}/{command}.")
            body = fields(packet.get(PAYLOAD[service], b""))
            if service == MASS and command == 1:
                raise ProtocolError("Band stopped the file transfer.")
            return service, command, body

    async def request(self, service, command, body=b"", timeout=15):
        packet = field(1, service) + field(2, command)
        if body:
            packet += field(PAYLOAD[service], body)
        await self.send(bytes([1, 2]) + crypt(self.tx, packet))
        async with asyncio.timeout(timeout):
            while True:
                source, op, reply = await self.event()
                if (source, op) == (service, command):
                    return reply

    async def storage(self):
        result = fields((await self.request(2, 62)).get(44))
        used, total = result.get(1), result.get(2)
        if not (isinstance(used, int) and isinstance(total, int) and 0 <= used <= total and total):
            raise ProtocolError("Unexpected storage report.")
        return used, total

    async def inventory(self, service):
        reply = await self.request(service, 0)
        items = {}
        for number, entry in field_items(reply.get(1)):
            if number != 1:
                continue
            item = fields(entry)
            if not isinstance(item.get(1), bytes) or not item[1]:
                raise ProtocolError("Invalid package identifier in inventory.")
            identifier = item[1].decode("utf-8", "replace")
            items[identifier] = item.get(3 if service == APP else 5)
        return items


def ready(status):
    if status != 0:
        raise ProtocolError(STATUS.get(status, "Unknown band response") + ". No file sent.")


async def prepare(session, package):
    name = field(1, package.identifier.encode())
    size = len(package.raw)
    # The two install services use compatibility version markers on the wire.
    # The signed/package bytes, including the real version, are never edited.
    if package.app:
        kind = 64
        request = name + field(2, 114514) + field(3, size)
        reply = await session.request(APP, 1, field(2, request))
        ready(fields(reply.get(3)).get(1))
    else:
        kind = 16
        request = name + field(2, size) + field(3, 65536)
        reply = await session.request(FACE, 4, field(6, request))
        if 9 in reply:
            info = fields(reply[9])
            if info.get(1) != package.identifier.encode() or info.get(3, 0):
                raise ProtocolError("Unexpected watch face ID or compression mode.")
            ready(info.get(2))
        else:
            ready(reply.get(5))
    digest = hashlib.md5(package.raw, usedforsecurity=False).digest()
    request = field(1, kind) + field(2, digest) + field(3, size)
    reply = fields((await session.request(MASS, 0, field(1, request))).get(2))
    ready(reply.get(2))
    if reply.get(1) != digest or reply.get(3, 0):
        raise ProtocolError("Unexpected file ID or compression mode.")
    return kind, digest, reply.get(5, 12288)


def fragments(raw, kind, digest, limit):
    if not isinstance(limit, int) or not 70 <= limit <= 65535:
        raise ProtocolError("Invalid transfer size requested by band.")
    data = bytes([0, kind]) + digest + struct.pack("<I", len(raw)) + raw
    data += struct.pack("<I", zlib.crc32(data))
    step = limit - 6
    count = (len(data) + step - 1) // step
    if count > 65535:
        raise ProtocolError("Too many fragments for this device.")
    for index, offset in enumerate(range(0, len(data), step), start=1):
        yield index, count, struct.pack("<BBHH", 2, 1, count, index) + data[offset:offset + step]


def install_result(package, event):
    source, op, reply = event
    if package.app and (source, op) == (APP, 2):
        result = fields(reply.get(4))
        identifier = fields(result[3]).get(1) if 3 in result else result.get(2)
        code = result.get(1)
        success, verify = (0,), 2
    elif not package.app and (source, op) == (FACE, 5):
        result = fields(reply.get(7))
        identifier, code = result.get(1), result.get(2)
        success, verify = (2, 3), 0
    else:
        return None
    # The Quick App result's oneof may be absent. A face always includes its ID.
    if identifier != package.identifier.encode() and not (package.app and identifier is None):
        raise ProtocolError("The band did not confirm the selected package ID. Check the band.")
    if code == verify:
        raise ProtocolError("The band could not verify the package.")
    if code not in success:
        raise ProtocolError("The band reported an installation failure.")
    return "Installed and activated" if code == 3 else "Installed"


async def transfer(session, package, report, progress):
    report("Requesting permission from the band…")
    options = await prepare(session, package)
    report(f"Sending {package.name}…")
    try:
        for index, count, data in fragments(package.raw, *options):
            seq = await session.send(data)
            if index % 4 and index < count:
                continue
            async with asyncio.timeout(20):
                while True:
                    event = await session.event()
                    result = install_result(package, event)
                    if result:
                        if index < count:
                            raise ProtocolError("Unexpected early install response.")
                        progress(100)
                        return result
                    if event[:2] == (0, seq):
                        progress(index * 99 // count)
                        break
        report("Waiting for the band to confirm installation…")
        async with asyncio.timeout(30):
            while True:
                result = install_result(package, await session.event())
                if result:
                    progress(100)
                    return result
    except TimeoutError as exc:
        raise ProtocolError("No install confirmation. Check the band before retrying.") from exc
