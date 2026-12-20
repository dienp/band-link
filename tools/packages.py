"""Read a bounded snapshot once, so the installed bytes match the preview."""
import io
import json
import os
import re
import shutil
import struct
import subprocess
import sys
import zipfile
from dataclasses import dataclass, field
from pathlib import Path

LIMIT = 32 * 1024 * 1024


@dataclass(frozen=True)
class Package:
    path: Path
    name: str
    identifier: str
    version: str
    raw: bytes = field(repr=False)
    preview: bytes = field(repr=False)

    @property
    def app(self):
        return self.path.suffix.lower() == ".rpk"

    @property
    def label(self):
        return "Quick App" if self.app else "Watch face"


def quick_app(path, raw):
    with zipfile.ZipFile(io.BytesIO(raw)) as archive:
        names = archive.namelist()
        if (len(set(names)) != len(names) or len(names) > 4096 or
                sum(i.file_size for i in archive.infolist()) > 2 * LIMIT or
                not {"META-INF/CERT", "manifest.json", "app.js"}.issubset(names) or
                not archive.getinfo("META-INF/CERT").file_size or
                archive.getinfo("manifest.json").file_size > 256 * 1024):
            raise ValueError("Expected a built Vela RPK with a manifest, app.js and CERT.")
        if archive.testzip():
            raise ValueError("The RPK failed its ZIP integrity check.")
        meta = json.loads(archive.read("manifest.json"))
        identifier = meta["package"]
        if (not re.fullmatch(r"[\w]+(?:\.[\w]+)+", identifier, re.ASCII) or
                "watch" not in meta.get("deviceTypeList", []) or
                meta.get("config", {}).get("designWidth", 212) != 212):
            raise ValueError("Choose a watch RPK designed for the 212-pixel Band 11.")
        name, version = meta["name"], meta["versionName"]
        if not all(isinstance(v, str) and v.strip() and v.isprintable() and len(v) <= 128
                   for v in (name, identifier, version)):
            raise ValueError("Invalid RPK name, package or version.")
        icon = meta.get("icon", "").lstrip("/")
        preview = b""
        if icon in names and archive.getinfo(icon).file_size <= 1024 * 1024:
            data = archive.read(icon)
            if (data.startswith(b"\x89PNG\r\n\x1a\n") and len(data) >= 24 and
                    max(struct.unpack_from(">II", data, 16)) <= 1024):
                preview = data
        return Package(path, name, identifier, version, raw, preview)


def watch_face(path, raw):
    if len(raw) < 120 or raw[:4] != b"\x5a\xa5\x34\x12":
        raise ValueError("Expected a Xiaomi watch face BIN. Firmware is unsupported.")
    version = struct.unpack_from("<I", raw, 4)[0]
    offset = struct.unpack_from("<I", raw, 32)[0]
    identifier = raw[40:50].partition(b"\0")[0]
    name = raw[104:120].partition(b"\0")[0].decode("utf8", "replace")
    if (not identifier.isdigit() or not name.strip() or not name.isprintable() or
            offset < 120 or offset + 12 + 440960 > len(raw) or
            struct.unpack_from("<IHHI", raw, offset) != (0, 212, 520, 440960)):
        raise ValueError("Expected a Band 11 watch face with a 212 × 520 BGRA preview.")
    return Package(path, name, identifier.decode(),
                   f"{version >> 16}.{version >> 8 & 255}.{version & 255}",
                   raw, raw[offset + 12:offset + 12 + 440960])


def inspect_package(path):
    path = Path(path)
    parser = {".rpk": quick_app, ".bin": watch_face}.get(path.suffix.lower())
    if not parser or not path.is_file():
        raise ValueError("Open a local .rpk or .bin file.")
    with path.open("rb") as stream:
        raw = stream.read(LIMIT + 1)
    if not 0 < len(raw) <= LIMIT:
        raise ValueError("Choose a nonempty package up to 32 MiB.")
    try:
        return parser(path, raw)
    except (zipfile.BadZipFile, RuntimeError, AttributeError, KeyError, TypeError,
            json.JSONDecodeError, UnicodeError, RecursionError) as exc:
        raise ValueError("Could not read this package. Rebuild it and try again.") from exc


def outputs(folder, extension):
    return {p: (p.stat().st_mtime_ns, p.stat().st_size)
            for p in (folder / "dist").glob("*" + extension) if p.is_file()}


def build(folder, report):
    folder = Path(folder).resolve()
    if (folder / "build.py").is_file():
        ext = ".bin"
        args = ["uv", "run", "--no-project", "--python", "3.12"]
        if (folder / "requirements.txt").is_file():
            args += ["--with-requirements", "requirements.txt"]
        commands = [args + ["python", "build.py"]]
    elif (folder / "package.json").is_file():
        ext = ".rpk"
        npm = "npm.cmd" if os.name == "nt" else "npm"
        commands = [[npm, "run", "build"]]
        if not (folder / "node_modules").is_dir():
            if not (folder / "package-lock.json").is_file():
                raise ValueError("Install the project dependencies first or provide package-lock.json.")
            commands.insert(0, [npm, "ci"])
    else:
        raise ValueError("Select the project folder containing package.json or build.py.")

    previous = outputs(folder, ext)
    env = os.environ.copy()
    env.pop("VIRTUAL_ENV", None)
    if getattr(sys, "frozen", False):
        if os.name == "nt":
            import ctypes
            ctypes.windll.kernel32.SetDllDirectoryW(None)
        if "LD_LIBRARY_PATH_ORIG" in env:
            env["LD_LIBRARY_PATH"] = env["LD_LIBRARY_PATH_ORIG"]
        else:
            env.pop("LD_LIBRARY_PATH", None)
    try:
        for args in commands:
            report("Running " + " ".join(args))
            executable = shutil.which(args[0])
            if not executable:
                raise ValueError(f"Install {args[0]} and restart Band Link to build this project.")
            proc = subprocess.run([executable, *args[1:]], cwd=folder, env=env,
                                  stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                  stderr=subprocess.STDOUT, timeout=600,
                                  creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
            if proc.returncode:
                raise ValueError("Build failed.\n" + proc.stdout.decode(errors="replace")[-1800:])
    finally:
        if getattr(sys, "frozen", False) and os.name == "nt":
            ctypes.windll.kernel32.SetDllDirectoryW(sys._MEIPASS)
    changed = [p for p, stamp in outputs(folder, ext).items() if previous.get(p) != stamp]
    if not changed:
        raise ValueError(f"No new {ext} in dist. Open the built file manually.")
    result = inspect_package(min(changed, key=lambda p: len(p.name)))
    if any(p.read_bytes() != result.raw for p in changed if p != result.path):
        raise ValueError("Multiple builds found. Open the file you want from dist.")
    return result
