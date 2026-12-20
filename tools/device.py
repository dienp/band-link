"""One authenticated serial connection per check or explicitly confirmed install."""
import asyncio
import os
import re
import sys
from dataclasses import dataclass, field

import serial
from serial.tools.list_ports import comports

from auth_probe import ProtocolError
from installer import APP, FACE, Session, transfer
from probe import connect_spp

WINDOWS = sys.platform == "win32"
TTY = r"/dev/(?:rfcomm\d+|cu\.[^/]+)"


def paired_ports():
    for port in comports():
        if WINDOWS:
            match = re.search(r"&([0-9a-f]{12})_C", port.hwid, re.I)
            if match and "BTHENUM" in port.hwid and int(match[1], 16):
                yield bytes.fromhex(match[1]).hex(":").upper()
        elif re.fullmatch(TTY, port.device) and "Incoming-Port" not in port.device:
            yield port.device


def endpoint(value):
    value = value.strip()
    if WINDOWS:
        digits = value.replace(":", "").replace("-", "")
        if re.fullmatch("[0-9a-fA-F]{12}", digits):
            return bytes.fromhex(digits).hex(":").upper()
        raise ValueError("Select a paired band or enter its full Bluetooth address.")
    if not re.fullmatch(TTY, value):
        raise ValueError("Enter the paired serial port, such as /dev/rfcomm0 or /dev/cu.Band.")
    return value


def parse_key(value):
    if not re.fullmatch(r"(?:0[xX])?[0-9a-fA-F]{32}", value.strip()):
        raise ValueError("Enter the 32 hexadecimal characters of your band’s AuthKey.")
    return bytes.fromhex(value.strip()[-32:])


class SerialPort(serial.Serial):
    # select.select polls the TTY descriptor before recv, just as for RFCOMM.
    def settimeout(self, timeout):
        self.write_timeout = timeout

    def sendall(self, data):
        if self.write(data) != len(data):
            raise ProtocolError("Incomplete write on the Bluetooth port.")

    def recv(self, count):
        return os.read(self.fileno(), count)


@dataclass
class Inventory:
    used: int
    total: int
    entries: dict = field(default_factory=dict)

    def contains(self, package):
        service = APP if package.app else FACE
        if service in self.entries:
            return package.identifier in self.entries[service]
        return None


async def operate(address, key, report, progress, package=None):
    """Passing no package is strictly read-only. Never retry an interrupted write."""
    address = endpoint(address)
    report("Opening Bluetooth serial connection…")
    connect = connect_spp if WINDOWS else SerialPort
    with await asyncio.to_thread(connect, address) as sock:
        session = await Session.start(sock, key, report)
        report("Reading storage…")
        inventory = Inventory(*await session.storage())
        if package is not None:
            if len(package.raw) > inventory.total - inventory.used:
                raise ProtocolError("Not enough free space on the band.")
            return await transfer(session, package, report, progress)
        for service, label in [(APP, "Quick Apps"), (FACE, "watch faces")]:
            report(f"Checking installed {label}…")
            try:
                inventory.entries[service] = await session.inventory(service)
            except (TimeoutError, ProtocolError):
                # Some firmware does not expose a given list. Never infer absence.
                continue
        return inventory
