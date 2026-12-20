"""Exercise the native workflow with fake credentials and no Bluetooth access."""
import os
import tempfile
import time
import unittest
from pathlib import Path
from unittest.mock import AsyncMock, MagicMock, patch

os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
from desktop import QApplication, Window, STYLE, examples
from device import Inventory
from installer import Session
from test_installer import Peer, face, rpk


class DesktopTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.app = QApplication.instance() or QApplication([])
        cls.app.setStyle("Fusion")
        cls.app.setStyleSheet(STYLE)

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.ports = patch("device.paired_ports", return_value=["00:11:22:33:44:55"])
        self.ports.start()
        self.addCleanup(self.ports.stop)
        windows = patch("device.WINDOWS", True)
        windows.start()
        self.addCleanup(windows.stop)
        self.connect = patch("device.connect_spp", MagicMock())
        self.socket = self.connect.start()
        self.addCleanup(self.connect.stop)
        self.paths = [rpk(Path(folder.name) / "sample.rpk"), face(Path(folder.name) / "sample.bin")]
        self.window = Window(self.paths)
        self.addCleanup(self.window.close)
        self.window.key.setText(bytes(range(16)).hex())

    def wait(self):
        deadline = time.monotonic() + 15
        while self.window.task is not None and time.monotonic() < deadline:
            self.app.processEvents()
            time.sleep(.01)
        self.assertIsNone(self.window.task)

    def test_cancel_and_key_change(self):
        w = self.window
        with patch("device.operate", AsyncMock(return_value=Inventory(0, 5000000))) as operation:
            w.check.click()
            self.wait()
            self.assertIsNone(operation.call_args.args[-1])
            self.assertIn("unavailable", w.status.text())
            w.confirm = lambda *_: False
            w.install.click()
            self.assertEqual(operation.call_count, 1)
            w.key.clear()
            self.assertFalse(w.install.isEnabled())
            w.check.click()
            self.assertEqual(operation.call_count, 1)
            self.socket.assert_not_called()

    def test_space_and_target_change(self):
        w = self.window
        w.inventory = Inventory(0, 100000)
        w.review()
        self.assertTrue(w.install.isEnabled())
        w.picker.setCurrentIndex(1)
        self.assertFalse(w.install.isEnabled())
        w.address.setEditText("AA:BB:CC:DD:EE:FF")
        self.assertIsNone(w.inventory)

    def test_simulated_desktop_installs(self):
        w = self.window
        # Exercise the actual local builds if present, plus portable fixtures.
        for path in [*self.paths, *examples()]:
            w.add_file(path)
            self.assertEqual(w.package.path, path)
            peer = Peer(w.package)
            w.confirm = lambda *_: True
            with patch.object(Session, "start", AsyncMock(return_value=peer.session)):
                w.check.click()
                self.wait()
                self.assertTrue(w.install.isEnabled(), w.status.text())
                self.assertIn("already installed", w.status.text())
                self.assertEqual(peer.parts, [])
                w.install.click()
                self.assertFalse(w.install.isEnabled())
                self.wait()
                self.assertIn("Installed", w.status.text())
                self.assertEqual(w.bar.value(), 100)
                self.assertEqual(b"".join(peer.parts)[22:-4], w.package.raw)
                self.assertFalse(w.install.isEnabled())
