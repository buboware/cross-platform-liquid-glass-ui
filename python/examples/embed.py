"""Native local-image viewer with optical PyQt controls over a native image.

    python examples/embed.py /absolute/path/photo.jpg

No WebView, base64 image embedding or HTTP server. The original file remains
on disk; the viewer decodes a bounded preview and supplies a native background
frame to the glass scene. Drag the image and use the wheel to zoom.
"""
from __future__ import annotations

import argparse
from pathlib import Path
import sys

from PyQt6.QtCore import QPointF, QRectF, QSize, Qt, QTimer, QUrl
from PyQt6.QtGui import QColor, QDesktopServices, QImage, QImageReader, QPainter
from PyQt6.QtWidgets import QApplication, QFileDialog, QHBoxLayout, QLabel, QVBoxLayout

from prismglass_native import GlassButton, GlassPanel, GlassScene, GlassSlider, ensure_surface_format


class ImageViewer(GlassScene):
    def __init__(self, path=None):
        super().__init__()
        self.setWindowTitle("Prism · Native local image viewer")
        self.resize(1120, 780)
        self._source_image = QImage()
        self._source_path = None
        self._zoom = 1.0
        self._pan = QPointF()
        self._drag_start = None
        self._frame_pending = False

        layout = QVBoxLayout(self)
        layout.setContentsMargins(22, 20, 22, 20)
        toolbar = GlassPanel(material="soft")
        tools = QHBoxLayout(toolbar)
        tools.setContentsMargins(15, 10, 15, 10)
        open_button = GlassButton("打开本地图片…")
        open_button.clicked.connect(self.choose_file)
        original = GlassButton("打开原文件")
        original.clicked.connect(self.open_original)
        fit = GlassButton("适应窗口")
        fit.clicked.connect(self.fit)
        self.filename = QLabel("拖动平移 · 滚轮缩放 · 直接读取本地文件")
        tools.addWidget(open_button)
        tools.addWidget(original)
        tools.addWidget(fit)
        tools.addWidget(self.filename, 1)
        layout.addWidget(toolbar)
        layout.addStretch(1)

        bottom = GlassPanel(material="soft")
        bar = QHBoxLayout(bottom)
        bar.setContentsMargins(18, 8, 18, 8)
        self.zoom_label = QLabel("100%")
        self.zoom_slider = GlassSlider()
        self.zoom_slider.setRange(25, 500)
        self.zoom_slider.setValue(100)
        self.zoom_slider.valueChanged.connect(self.change_zoom)
        bar.addWidget(QLabel("缩放"))
        bar.addWidget(self.zoom_slider, 1)
        bar.addWidget(self.zoom_label)
        layout.addWidget(bottom)
        if path:
            self.load_image(path)

    def choose_file(self):
        filename, _ = QFileDialog.getOpenFileName(self, "打开本地图片", "", "Images (*.jpg *.jpeg *.png *.webp *.bmp *.tif *.tiff)")
        if filename:
            self.load_image(filename)

    def load_image(self, filename):
        path = Path(filename).expanduser().resolve()
        reader = QImageReader(str(path))
        reader.setAutoTransform(True)  # Native EXIF orientation.
        size = reader.size()
        if size.isValid() and max(size.width(), size.height()) > 4096:
            reader.setScaledSize(size.scaled(QSize(4096, 4096), Qt.AspectRatioMode.KeepAspectRatio))
        image = reader.read()
        if image.isNull():
            self.filename.setText("无法读取图片："+reader.errorString())
            return
        self._source_image = image
        self._source_path = path
        self.filename.setText(path.name)
        self.filename.setToolTip(str(path))
        self.fit()

    def open_original(self):
        if self._source_path:
            QDesktopServices.openUrl(QUrl.fromLocalFile(str(self._source_path)))

    def fit(self):
        self._pan = QPointF()
        self._zoom = 1.0
        self.zoom_slider.setValue(100)
        self._request_frame()

    def change_zoom(self, value):
        self._zoom = value / 100
        self.zoom_label.setText(f"{value}%")
        self._request_frame()

    def _request_frame(self):
        if not self._frame_pending:
            self._frame_pending = True
            QTimer.singleShot(16, self._draw_background)

    def _draw_background(self):
        self._frame_pending = False
        if self._source_image.isNull():
            return
        dpr = min(2.0, self.devicePixelRatioF())
        frame = QImage(max(1, round(self.width()*dpr)), max(1, round(self.height()*dpr)), QImage.Format.Format_RGBA8888)
        frame.setDevicePixelRatio(dpr)
        frame.fill(QColor("#e8ecee"))
        painter = QPainter(frame)
        painter.setRenderHint(QPainter.RenderHint.SmoothPixmapTransform)
        fit = min(self.width()/self._source_image.width(), self.height()/self._source_image.height())
        width = self._source_image.width()*fit*self._zoom
        height = self._source_image.height()*fit*self._zoom
        rect = QRectF((self.width()-width)/2+self._pan.x(), (self.height()-height)/2+self._pan.y(), width, height)
        painter.drawImage(rect, self._source_image)
        painter.end()
        self.set_background(frame)

    def resizeEvent(self, event):
        super().resizeEvent(event)
        if hasattr(self, "_frame_pending"):
            self._request_frame()

    def wheelEvent(self, event):
        if not self._source_image.isNull():
            direction = 1 if event.angleDelta().y() > 0 else -1
            self.zoom_slider.setValue(self.zoom_slider.value()+direction*10)
            event.accept()
        else:
            super().wheelEvent(event)

    def mousePressEvent(self, event):
        if event.button() == Qt.MouseButton.LeftButton and not self._source_image.isNull():
            self._drag_start = event.position()-self._pan
            self.setCursor(Qt.CursorShape.ClosedHandCursor)
            event.accept()
        else:
            super().mousePressEvent(event)

    def mouseMoveEvent(self, event):
        if self._drag_start is not None:
            self._pan = event.position()-self._drag_start
            self._request_frame()
            event.accept()
        else:
            super().mouseMoveEvent(event)

    def mouseReleaseEvent(self, event):
        self._drag_start = None
        self.unsetCursor()
        super().mouseReleaseEvent(event)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("image", nargs="?", type=Path)
    args = parser.parse_args()
    ensure_surface_format()
    app = QApplication(sys.argv[:1])
    viewer = ImageViewer(args.image)
    viewer.show()
    return app.exec()


if __name__ == "__main__":
    raise SystemExit(main())
