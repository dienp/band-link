"""Verify the packaged macOS app's Bluetooth prompt and signed sandbox entitlements."""
from pathlib import Path
import plistlib
import subprocess
import sys


def check(info, entitlements):
    if not info.get("NSBluetoothAlwaysUsageDescription", "").strip():
        raise ValueError("Missing Bluetooth permission explanation")
    if info.get("CFBundleExecutable") != "Band Link" or not info.get("CFBundleIdentifier"):
        raise ValueError("Unexpected Band Link bundle metadata")
    for name in ("app-sandbox", "device.bluetooth", "network.client",
                 "files.user-selected.read-only"):
        if entitlements.get("com.apple.security." + name) is not True:
            raise ValueError("Missing sandbox entitlement for " + name)
    print("Verified the Bluetooth prompt and sandbox permissions.")


if __name__ == "__main__":
    app = Path(sys.argv[1])
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    raw = subprocess.check_output(["codesign", "-d", "--entitlements", "-", "--xml", str(app)])
    check(info, plistlib.loads(raw))
