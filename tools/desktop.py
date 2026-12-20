"""Band Link desktop entry point. All device operations run off the UI thread."""
import asyncio
import sys
from pathlib import Path

from PySide6.QtCore import Qt, QThread, Signal, QSize
from PySide6.QtGui import QFont, QIcon, QPainter, QPixmap
from PySide6.QtSvg import QSvgRenderer
from PySide6.QtWidgets import (QApplication, QComboBox, QFileDialog, QFrame,
                               QHBoxLayout, QLabel, QLineEdit, QMessageBox,
                               QProgressBar, QPushButton, QSizePolicy, QVBoxLayout, QWidget)

import device
from auth_probe import ProtocolError
from packages import build, inspect_package
from preview import BandArt

FROZEN = getattr(sys, "frozen", False)
ROOT = Path(sys._MEIPASS) if FROZEN else Path(__file__).resolve().parents[1]
ASSETS = ROOT / "icons"
ICONS = {
    "folder": "M2 7V5Q2 4 4 4H9L12 7H20Q22 7 22 9V18Q22 20 20 20H4Q2 20 2 18ZM2 10H22",
    "build": "M8 6L2 12L8 18M16 6L22 12L16 18M14 3L10 21",
    "bluetooth": "M5 6L18 17L11 22V2L18 7L5 18",
    "upload": "M12 16V3M6 9L12 3L18 9M3 15V19Q3 21 5 21H19Q21 21 21 19V15",
    "refresh": "M20 10A8 8 0 1 0 19 16M20 4V10H14",
}
STYLE = """
QWidget {color:#172f2d; font-size:14px;}
QWidget#window, QWidget#header, QWidget#form {background:#fcfdfc;}
QWidget#preview {background:#e1f1eb;}
QFrame#line {color:#dce5e0; background:#dce5e0; max-height:1px; border:0;}
QLabel#brand {font-size:20px; font-weight:700;}
QLabel#title {font-size:29px; font-weight:700;}
QLabel#name {font-size:23px; font-weight:700;}
QLabel#meta {font-size:13px; color:#526a66;}
QLabel#small {font-size:12px; color:#4c6e65; font-weight:600;}
QLabel#section {font-size:15px; font-weight:600;}
QLabel#good {color:#006c50; font-weight:600;}
QLabel#error {color:#a63726; font-size:13px;}
QLineEdit, QComboBox, QPushButton {border:1px solid #c8d6d1; border-radius:8px;
    background:#fff; padding:0 12px; min-height:40px; selection-background-color:#00765c;}
QLineEdit:focus, QComboBox:focus, QPushButton:focus {border:2px solid #038268; padding:0 11px;}
QComboBox {padding-right:16px;}
QComboBox::drop-down {width:34px; border:none;}
QComboBox::down-arrow {image:url("ARROW_FILE"); width:16px; height:16px;}
QComboBox QLineEdit {border:none; min-height:30px; padding:0;}
QComboBox QAbstractItemView {background:white; selection-background-color:#d5efe7;
    selection-color:#103e36; padding:4px; outline:none;}
QPushButton {font-weight:600;}
QPushButton:hover, QComboBox:hover {background:#eff8f4; border-color:#70a89a;}
QPushButton:pressed {background:#c5e6da;}
QPushButton#install {min-height:48px; font-size:16px; background:#006953;
    color:white; border-color:#006953;}
QPushButton#install:hover {background:#005442;}
QPushButton#install:pressed {background:#073b34;}
QPushButton#install:disabled {background:#5a8077; border-color:#5a8077;}
QPushButton:disabled,QComboBox:disabled,QLineEdit:disabled {color:#71857e; background:#f1f5f3;}
QProgressBar {border:none; border-radius:2px; background:#e6eee9;}
QProgressBar::chunk {background:#009977; border-radius:2px;}
""".replace("ARROW_FILE", (ASSETS / "arrow.svg").as_posix())


def icon(key, color="#164f43"):
    svg = (f'<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
           f'<path d="{ICONS[key]}" fill="none" stroke="{color}" stroke-width="1.85" '
           'stroke-linecap="round" stroke-linejoin="round"/></svg>')
    pix = QPixmap(40, 40)
    pix.fill(Qt.transparent)
    painter = QPainter(pix)
    QSvgRenderer(svg.encode()).render(painter)
    painter.end()
    return QIcon(pix)


def label(text, style="meta", center=False):
    widget = QLabel(text)
    widget.setTextFormat(Qt.PlainText)
    widget.setObjectName(style)
    if center:
        widget.setAlignment(Qt.AlignCenter)
    return widget


def button(text, symbol, action, primary=False):
    b = QPushButton(icon(symbol, "#ffffff" if primary else "#164f43"), " " + text if text else "")
    b.setIconSize(QSize(19, 19))
    b.setCursor(Qt.PointingHandCursor)
    b.clicked.connect(action)
    if primary:
        b.setObjectName("install")
    return b


def row(*items):
    layout = QHBoxLayout()
    layout.setSpacing(10)
    for item in items:
        if item is None:
            layout.addStretch()
        else:
            layout.addWidget(item)
    return layout


def panel(name, horizontal=False):
    container = QWidget()
    container.setObjectName(name)
    box = (QHBoxLayout if horizontal else QVBoxLayout)(container)
    box.setContentsMargins(0, 0, 0, 0)
    box.setSpacing(0)
    return container, box


def line():
    widget = QFrame()
    widget.setObjectName("line")
    widget.setFixedHeight(1)
    return widget


def examples():
    anchor = Path(sys.executable if FROZEN else __file__).resolve()
    for folder in anchor.parents:
        if folder.name == "band11-link":
            apps = folder.parent
            face = apps / "band11-big-clock/dist/night-climb.bin"
            if face.is_file():
                yield face
            yield from sorted((apps / "band11-my-tempo/dist").glob("*.rpk"),
                              key=lambda p: p.stat().st_mtime, reverse=True)
            break


class Task(QThread):
    message = Signal(str)
    percent = Signal(int)

    def __init__(self, action):
        super().__init__()
        self.action = action
        self.result = self.error = None

    def run(self):
        try:
            self.result = self.action(self.message.emit, self.percent.emit)
        except TimeoutError:
            self.error = "Timed out. Wake the band, bring it closer and temporarily turn off phone Bluetooth."
        except (ProtocolError, ValueError) as exc:
            self.error = str(exc)
        except OSError as exc:
            self.error = f"Could not open the connection or file ({exc.errno}). Check pairing and access."
        except Exception as exc:
            self.error = f"{type(exc).__name__} during operation. Check the target and try again."
        finally:
            self.action = None


class Window(QWidget):
    def __init__(self, paths=()):
        super().__init__()
        self.setObjectName("window")
        self.setWindowTitle("Band Link")
        self.setWindowIcon(QIcon(str(ASSETS / "icon.ico" if device.WINDOWS else ASSETS / "icon.png")))
        self.setAcceptDrops(True)
        self.resize(1020, 746)
        self.setMinimumSize(870, 690)
        self.package = self.inventory = self.task = None
        self.files = {}
        outer = QVBoxLayout(self)
        outer.setContentsMargins(0, 0, 0, 0)
        outer.setSpacing(0)
        head, top = panel("header", True)
        head.setFixedHeight(68)
        top.setContentsMargins(30, 0, 32, 0)
        top.setSpacing(11)
        logo = QLabel()
        logo.setPixmap(QPixmap(str(ASSETS / "icon.png")).scaled(
            72, 72, Qt.KeepAspectRatio, Qt.SmoothTransformation))
        logo.setFixedSize(36, 36)
        logo.setScaledContents(True)
        top.addWidget(logo)
        top.addWidget(label("Band Link", "brand"))
        top.addStretch()
        top.addWidget(label("Xiaomi Smart Band 11", "section"))
        outer.addWidget(head)
        outer.addWidget(line())
        cols = QHBoxLayout()
        cols.setSpacing(0)
        outer.addLayout(cols, 1)
        left, view = panel("preview")
        cols.addWidget(left, 43)
        view.setContentsMargins(29, 28, 29, 33)
        self.mode = label("PREVIEW", "small")
        view.addLayout(row(self.mode, None, label("212 × 520", "small")))
        view.addSpacing(22)
        self.art = BandArt()
        view.addWidget(self.art, 1)
        view.addSpacing(20)
        self.name = label("Package preview", "name", True)
        self.name.setSizePolicy(QSizePolicy.Ignored, QSizePolicy.Preferred)
        self.caption = label("Drop an RPK or BIN here", "meta", True)
        view.addWidget(self.name)
        view.addSpacing(5)
        view.addWidget(self.caption)

        right, form = panel("form")
        form.setContentsMargins(44, 32, 44, 32)
        cols.addWidget(right, 57)
        form.addWidget(label("Install on band", "title"))
        form.addSpacing(26)
        form.addWidget(label("Package", "section"))
        form.addSpacing(9)
        self.picker = QComboBox()
        self.picker.setAccessibleName("Package")
        self.picker.setPlaceholderText("Drop a .rpk or .bin file here")
        self.picker.setSizePolicy(QSizePolicy.Ignored, QSizePolicy.Fixed)
        self.picker.currentIndexChanged.connect(self.pick)
        form.addWidget(self.picker)
        form.addSpacing(7)
        self.details = label("Open a built file or build from a trusted project.")
        self.details.setSizePolicy(QSizePolicy.Ignored, QSizePolicy.Preferred)
        form.addWidget(self.details)
        form.addSpacing(14)
        self.open = button("Open file", "folder", self.open_file)
        self.build = button("Build project", "build", self.build_project)
        form.addLayout(row(self.open, self.build))
        form.addStretch(1)
        form.addSpacing(19)
        form.addWidget(line())
        form.addSpacing(19)
        form.addStretch(1)
        self.connection = label("Not checked")
        form.addLayout(row(label("Bluetooth device", "section"), None, self.connection))
        form.addSpacing(9)
        self.address = QComboBox()
        self.address.setEditable(True)
        self.address.setInsertPolicy(QComboBox.NoInsert)
        self.address.setSizePolicy(QSizePolicy.Ignored, QSizePolicy.Fixed)
        self.address.setAccessibleName("Paired Bluetooth device")
        self.address.lineEdit().setPlaceholderText("Bluetooth address" if device.WINDOWS else "Bluetooth serial port")
        self.address.currentTextChanged.connect(self.invalidate)
        self.refresh = button("", "refresh", self.refresh_devices)
        self.refresh.setFixedWidth(46)
        self.refresh.setToolTip("Refresh paired Bluetooth ports")
        self.refresh.setAccessibleName("Refresh paired Bluetooth ports")
        form.addLayout(row(self.address, self.refresh))
        form.addSpacing(15)
        form.addLayout(row(label("AuthKey", "section"), None, label("Kept in memory only")))
        form.addSpacing(9)
        self.key = QLineEdit()
        self.key.setPlaceholderText("Paste the 32-character band key")
        self.key.setAccessibleName("Band AuthKey")
        self.key.setEchoMode(QLineEdit.Password)
        self.key.textChanged.connect(self.invalidate)
        self.check = button("Check band", "bluetooth", self.check_band)
        self.key.returnPressed.connect(self.check_band)
        form.addLayout(row(self.key, self.check))
        form.addStretch(2)
        form.addSpacing(18)
        self.bar = QProgressBar()
        self.bar.setTextVisible(False)
        self.bar.setFixedHeight(4)
        self.bar.setValue(0)
        form.addWidget(self.bar)
        form.addSpacing(7)
        self.status = label("")
        self.status.setWordWrap(True)
        self.status.setMinimumHeight(43)
        self.status.setSizePolicy(QSizePolicy.Ignored, QSizePolicy.Preferred)
        form.addWidget(self.status)
        form.addSpacing(11)
        self.install = button("Install package", "upload", self.confirm_install, True)
        form.addWidget(self.install)
        self.controls = [self.open, self.build, self.address, self.refresh, self.key,
                         self.check, self.picker, self.install]
        self.refresh_devices()
        self.invalidate()
        for path in (paths or examples()):
            self.add_file(path, select=self.package is None)
        self.open.setFocus()

    def refresh_devices(self):
        current = self.address.currentText().strip()
        self.address.clear()
        self.address.addItems(sorted(set(device.paired_ports())))
        if current:
            self.address.setEditText(current)
        elif self.address.count() != 1:
            self.address.setCurrentIndex(-1)

    def show_message(self, text, style="meta"):
        self.status.setText(text.splitlines()[0][:230] if text else "")
        self.status.setToolTip(text)
        self.status.setObjectName(style)
        self.status.style().polish(self.status)

    def invalidate(self):
        self.inventory = None
        self.connection.setText("Not checked")
        self.bar.setValue(0)
        self.install.setEnabled(False)
        self.show_message("Check the band to verify the key and read available storage.")

    def review(self):
        self.bar.setValue(0)
        if not self.inventory:
            self.invalidate()
            return
        info = self.inventory
        free = info.total - info.used
        self.connection.setText(f"Verified  ·  {free / 1048576:.1f} MiB free")
        self.install.setEnabled(bool(self.package and len(self.package.raw) <= free))
        if not self.package:
            self.show_message("Band verified. Choose a package to continue.", "good")
        elif len(self.package.raw) > free:
            self.show_message("Not enough free space on the band.", "error")
        elif info.contains(self.package) is True:
            self.show_message("This ID is already installed. Continuing may replace it.")
        elif info.contains(self.package) is None:
            self.show_message("Installed list unavailable. An existing package with the same ID may be replaced.")
        else:
            self.show_message("Ready to install. No matching ID found on the band.", "good")

    def add_file(self, path, select=True):
        try:
            package = inspect_package(path)
        except (ValueError, OSError) as exc:
            self.invalidate()
            self.show_message(str(exc), "error")
            return
        self.add_package(package, select)

    def add_package(self, package, select=True):
        path = package.path.resolve()
        self.files[path] = package
        self.picker.blockSignals(True)
        index = next((i for i in range(self.picker.count()) if self.picker.itemData(i) == str(path)), -1)
        if index < 0:
            index = self.picker.count()
            self.picker.addItem(path.name, str(path))
            self.picker.setItemData(index, str(path), Qt.ToolTipRole)
        self.picker.blockSignals(False)
        if select:
            self.picker.setCurrentIndex(index)
            self.pick(index)

    def pick(self, index):
        if index < 0:
            return
        path = Path(self.picker.itemData(index))
        self.package = package = self.files[path]
        self.picker.setToolTip(str(path))
        self.mode.setText("APP ICON" if package.app else "WATCH FACE")
        self.art.show_package(package)
        self.name.setText(package.name)
        self.name.setToolTip(package.name)
        self.caption.setText(f"{package.label}   ·   v{package.version}")
        size = len(package.raw)
        units = f"{size / 1024:.1f} KiB" if size < 1048576 else f"{size / 1048576:.2f} MiB"
        self.details.setText(f"{package.identifier}   ·   {units}")
        self.details.setToolTip(self.details.text())
        self.install.setText(" Install Quick App" if package.app else " Install watch face")
        self.review()

    def open_file(self):
        path, _ = QFileDialog.getOpenFileName(self, "Open a package", "", "Band packages (*.rpk *.bin)")
        if path:
            self.add_file(path)

    def confirm(self, title, message):
        dialog = QMessageBox(self)
        dialog.setWindowTitle(title)
        dialog.setTextFormat(Qt.PlainText)
        dialog.setText(message)
        proceed = dialog.addButton(title, QMessageBox.AcceptRole)
        cancel = dialog.addButton(QMessageBox.Cancel)
        dialog.setDefaultButton(cancel)
        dialog.exec()
        return dialog.clickedButton() == proceed

    def build_project(self):
        folder = QFileDialog.getExistingDirectory(self, "Select a trusted Vela or Python project")
        if folder and self.confirm("Build project",
                f"Run project scripts in {folder}?\n\nThis can install dependencies and execute code. "
                "Only build projects you trust. Nothing will be sent to the band."):
            self.start("build", lambda report, _: build(folder, report))

    def dragEnterEvent(self, event):
        if not self.task and event.mimeData().hasUrls() and all(
                u.isLocalFile() and Path(u.toLocalFile()).suffix.lower() in (".bin", ".rpk")
                for u in event.mimeData().urls()):
            event.acceptProposedAction()

    def dropEvent(self, event):
        if not self.task:
            for url in event.mimeData().urls():
                self.add_file(url.toLocalFile())
            event.acceptProposedAction()

    def check_band(self):
        self.invalidate()
        self.connect_device()

    def confirm_install(self):
        if not self.inventory or not self.package or self.task:
            return
        p = self.package
        message = (f"Install {p.name} v{p.version} on {self.address.currentText()}?\n\n"
                   f"{p.identifier}\n{p.path}\n\nOnly install files you trust. "
                   "An existing package with this ID may be replaced.")
        if not p.app:
            message += " This may also change the active watch face."
        if self.confirm("Install", message):
            self.connect_device(p)

    def connect_device(self, package=None):
        try:
            address = device.endpoint(self.address.currentText())
            key = device.parse_key(self.key.text())
        except ValueError as exc:
            self.show_message(str(exc), "error")
            return
        self.start("install" if package else "check",
                   lambda report, progress: asyncio.run(device.operate(address, key, report, progress, package)))

    def start(self, operation, action):
        if self.task:
            return
        self.operation = operation
        for w in self.controls:
            w.setEnabled(False)
        self.bar.setRange(0, 0)
        self.task = Task(action)
        self.task.message.connect(self.show_message)
        self.task.percent.connect(self.progress)
        self.task.finished.connect(self.finish)
        self.task.start()

    def progress(self, value):
        self.bar.setRange(0, 100)
        self.bar.setValue(value)
        if value < 100:
            self.show_message(f"Sending {self.package.name}… {value}%")

    def finish(self):
        task, self.task = self.task, None
        task.deleteLater()
        for w in self.controls:
            w.setEnabled(True)
        self.bar.setRange(0, 100)
        if self.operation != "build":
            self.invalidate()
        else:
            self.review()
        if task.error:
            self.show_message(task.error, "error")
            if "\n" in task.error:
                box = QMessageBox(self)
                box.setText("The project could not be built.")
                box.setDetailedText(task.error)
                box.exec()
        elif self.operation == "check":
            self.inventory = task.result
            self.review()
        elif self.operation == "build":
            self.add_package(task.result)
        else:
            self.progress(100)
            self.show_message(f"{task.result} · {self.package.name}. Check the band again before another install.", "good")

    def closeEvent(self, event):
        if self.task:
            self.show_message("Wait for the current operation to finish before closing.")
            event.ignore()
        else:
            self.key.clear()
            event.accept()


def main():
    app = QApplication(sys.argv)
    app.setApplicationName("Band Link")
    app.setStyle("Fusion")
    if device.WINDOWS:
        app.setFont(QFont("Segoe UI"))
    app.setStyleSheet(STYLE)
    window = Window(sys.argv[1:])
    window.show()
    return app.exec()


if __name__ == "__main__":
    sys.exit(main())
