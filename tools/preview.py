"""Native preview of a standard Band 11. Only the package art comes from disk."""
from PySide6.QtCore import Qt, QRectF, QPointF
from PySide6.QtGui import (QBrush, QColor, QFont, QImage, QLinearGradient, QPainter,
                           QPainterPath, QPen, QRadialGradient)
from PySide6.QtWidgets import QWidget


def gradient(rect, colors, vertical=False):
    g = QLinearGradient(rect.topLeft(), rect.bottomLeft() if vertical else rect.topRight())
    for i, color in enumerate(colors):
        g.setColorAt(i / (len(colors) - 1), QColor(color))
    return QBrush(g)


def pill(path_rect, radius):
    path = QPainterPath()
    path.addRoundedRect(path_rect, radius, radius)
    return path


class BandArt(QWidget):
    def __init__(self):
        super().__init__()
        self.package = None
        self.image = QImage()
        self.setMinimumSize(260, 355)
        self.setAccessibleName("Package preview on a 212 by 520 band")

    def show_package(self, package):
        self.package = package
        if package.app:
            self.image = QImage.fromData(package.preview, "PNG")
        else:
            self.image = QImage(package.preview, 212, 520, QImage.Format_ARGB32).copy()
        self.update()

    def paintEvent(self, _):
        p = QPainter(self)
        p.setRenderHints(QPainter.Antialiasing | QPainter.SmoothPixmapTransform)
        p.setPen(QColor("#bfdad1"))
        for x in range(6, self.width(), 18):
            for y in range(8, self.height(), 18):
                p.drawPoint(x, y)
        p.translate(self.width()/2, self.height()/2)
        s = min(self.height()/720, self.width()/380)
        p.scale(s, s)
        p.setPen(Qt.NoPen)
        halo = QRadialGradient(18, 18, 210)
        halo.setColorAt(0, QColor(7, 36, 31, 155))
        halo.setColorAt(1, QColor(7, 36, 31, 0))
        p.save()
        p.scale(1, 1.92)
        p.setBrush(halo)
        p.drawEllipse(QPointF(18, 18), 210, 210)
        p.restore()

        def draw(rect, radius, colors, vertical=False):
            p.fillPath(pill(rect, radius), gradient(rect, colors, vertical))

        for sign in [1, -1]:
            p.save()
            p.scale(1, sign)
            strap = QRectF(-106, 136, 212, 310)
            draw(strap, 22, ["#161b1d","#363a3b","#303437","#2e3234","#1d2123","#0b1113"])
            draw(strap, 22, ["#020608","#131714","#00131715","#00131710"], True)
            p.restore()
        for i in range(2):
            draw(QRectF(-13, 309 + i*40, 26, 16), 8, ["#010506","#101414","#555b5c"], True)

        # Brushed metal lip, a dark seal and rounded glass.
        draw(QRectF(-129, -282, 258, 564), 129,
             ["#0b1113","#86898a","#272c2d","#111516","#1c2224","#05080a","#25292a"])
        draw(QRectF(-127, -280, 254, 560), 127,
             ["#d2d6d5","#323536","#757979","#242829","#0c0e10","#444949"], True)
        draw(QRectF(-123, -276, 246, 552), 123,
             ["#1c2022","#000102","#030607","#060809","#141616"])
        screen = QRectF(-106, -260, 212, 520)
        p.setClipPath(pill(screen, 106))
        p.fillRect(screen, Qt.black)
        if self.package and not self.package.app:
            p.drawImage(screen, self.image)
        else:
            if self.image.isNull():
                p.setPen(QPen(QColor("#6fecbc"), 9, Qt.SolidLine, Qt.RoundCap, Qt.RoundJoin))
                p.drawPolyline([QPointF(x,y-22) for x,y in
                                [(-54,0),(-26,0),(-9,-35),(10,33),(24,0),(54,0)]])
            else:
                p.drawImage(QRectF(-57, -105, 114, 114), self.image)
            font = QFont(self.font())
            font.setBold(True)
            font.setPixelSize(25)
            p.setFont(font)
            p.setPen(Qt.white)
            text = self.package.name if self.package else "Band Link"
            p.drawText(QRectF(-102, 29, 204, 86), Qt.AlignHCenter | Qt.AlignTop | Qt.TextWordWrap, text)
        p.end()
