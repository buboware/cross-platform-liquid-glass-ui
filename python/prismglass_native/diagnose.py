"""Check the actual Qt/GPU path, save a native screenshot, and report failures.

    python -m prismglass_native.diagnose --output diagnostics.json --screenshot native.png
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path
import platform
import sys

from PyQt6.QtCore import PYQT_VERSION_STR, QT_VERSION_STR, QTimer
from PyQt6.QtWidgets import QApplication, QLabel, QVBoxLayout

from .renderer import GlassScene, ensure_surface_format
from .widgets import GlassButton, GlassPanel, GlassSlider, GlassSwitch


def main(argv=None):
    parser = argparse.ArgumentParser(description="Native Prism render diagnostics")
    parser.add_argument("--output", type=Path)
    parser.add_argument("--screenshot", type=Path)
    parser.add_argument("--scene", choices=["paper", "grid", "garden", "aurora", "dusk"], default="grid")
    args = parser.parse_args(argv)
    ensure_surface_format()
    app = QApplication.instance() or QApplication(sys.argv[:1])
    scene = GlassScene(scene=args.scene)
    scene.setWindowTitle("Prism · Native GPU diagnostics")
    scene.resize(560, 360)
    layout = QVBoxLayout(scene)
    layout.setContentsMargins(30, 30, 30, 30)
    panel = GlassPanel(material="soft")
    body = QVBoxLayout(panel)
    body.setContentsMargins(24, 20, 24, 20)
    body.addWidget(QLabel("PRISM / NATIVE OPTICS"))
    body.addWidget(GlassButton("Native QPushButton / 原生按钮"))
    switch = GlassSwitch("Native QCheckBox / 原生开关")
    switch.setChecked(True)
    body.addWidget(switch)
    slider = GlassSlider()
    slider.setValue(65)
    body.addWidget(slider)
    layout.addWidget(panel)
    complete = False

    def report():
        nonlocal complete
        if complete:
            return
        complete = True
        stats = scene.stats()
        data = {
            "python": platform.python_version(), "platform": platform.platform(),
            "qt": QT_VERSION_STR, "pyqt": PYQT_VERSION_STR,
            "qt_platform": QApplication.platformName(),
            "window_device_pixel_ratio": scene.devicePixelRatioF(),
            "render": stats,
            "native_widgets": [type(widget).__name__ for widget in (panel, switch, slider)],
            "browser_runtime": False,
        }
        if args.screenshot:
            args.screenshot.parent.mkdir(parents=True, exist_ok=True)
            data["screenshot_saved"] = scene.grab().save(str(args.screenshot))
        serialized = json.dumps(data, ensure_ascii=False, indent=2, default=str)
        print(serialized)
        if args.output:
            args.output.parent.mkdir(parents=True, exist_ok=True)
            args.output.write_text(serialized+"\n", encoding="utf-8")
        app.exit(2 if stats.get("error") else 0)

    scene.ready.connect(lambda: QTimer.singleShot(700, report))
    scene.errorOccurred.connect(lambda _: QTimer.singleShot(100, report))
    QTimer.singleShot(7000, report)
    scene.show()
    return app.exec()


if __name__ == "__main__":
    raise SystemExit(main())
