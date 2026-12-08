"""Native layered-panel example: real Qt input, one shared optical scene.

    python examples/layered.py
    python examples/layered.py --scene grid
    python examples/layered.py --background /path/to/map.png
    python examples/layered.py --screenshot layered.png

The same deterministic layout is used for the release's before/after images.
The included garden is a visual test background, not road-survey evidence.
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from PyQt6.QtCore import Qt, QTimer
from PyQt6.QtGui import QFont
from PyQt6.QtWidgets import QApplication, QLabel, QHBoxLayout, QVBoxLayout

from prismglass_native import (
    GlassButton, GlassCheckBox, GlassLineEdit, GlassPanel, GlassScene,
    GlassSlider, GlassSwitch,
)


def label(text, parent, size=15, bold=False):
    view = QLabel(text, parent)
    font = QFont("DejaVu Sans"); font.setPixelSize(size)
    font.setWeight(QFont.Weight.DemiBold if bold else QFont.Weight.Normal)
    view.setFont(font)
    view.setAttribute(Qt.WidgetAttribute.WA_TransparentForMouseEvents)
    return view


class LayeredWindow(GlassScene):
    def __init__(self, scene="garden", background=None):
        super().__init__(scene=scene)
        self.setWindowTitle("Prism — Site review")
        self.setMinimumSize(960, 680)
        self.resize(1040, 720)
        if background:
            self.set_background(Path(background))

        self.kicker = label("FIELD WORKSPACE", self, 12, True)
        self.heading = label("Site review", self, 38, True)
        self.description = label("Explore imagery. Review the details.", self, 15)
        self.kicker.setGeometry(34, 34, 380, 26)
        self.heading.setGeometry(32, 64, 400, 58)
        self.description.setGeometry(34, 127, 390, 32)

        self.settings = GlassPanel(self, material="clear")
        self.settings.glass_radius = 28
        settings_layout = QVBoxLayout(self.settings)
        settings_layout.setContentsMargins(25, 24, 25, 24)
        settings_layout.setSpacing(12)
        settings_layout.addWidget(label("View settings", self.settings, 18, True))
        self.overlay_switch = GlassSwitch("Show annotations", self.settings)
        self.overlay_switch.setChecked(True)
        settings_layout.addWidget(self.overlay_switch)
        self.zoom = GlassSlider(parent=self.settings)
        self.zoom.setRange(0, 100); self.zoom.setValue(52)
        settings_layout.addWidget(self.zoom)
        self.keep = GlassCheckBox("Keep original framing", self.settings)
        self.keep.setChecked(True)
        settings_layout.addWidget(self.keep)

        self.panel = GlassPanel(self, material="clear")
        self.panel.glass_radius = 30
        layout = QVBoxLayout(self.panel)
        layout.setContentsMargins(28, 27, 28, 27)
        layout.setSpacing(13)
        layout.addWidget(label("EVIDENCE  /  50", self.panel, 12, True))
        layout.addWidget(label("Review the scene", self.panel, 25, True))
        layout.addWidget(label("The original image stays in view.", self.panel, 14))
        layout.addSpacing(4)

        self.search = GlassLineEdit(parent=self.panel)
        self.search.setPlaceholderText("Find an observation…")
        self.search.setFixedHeight(46)
        layout.addWidget(self.search)

        self.original = self.action("View original", self.panel)
        layout.addWidget(self.original)
        row = QHBoxLayout(); row.setSpacing(10)
        self.next = self.action("Next discrepancy", self.panel)
        self.export = self.action("Mark reviewed", self.panel)
        self.export.setCheckable(True)
        row.addWidget(self.next); row.addWidget(self.export)
        layout.addLayout(row)
        self.blind = self.action("Blind-review imagery", self.panel)
        self.evidence = self.action("3D site evidence", self.panel)
        layout.addWidget(self.blind); layout.addWidget(self.evidence)
        self.status = label("Observation 50 · Ready for review", self.panel, 12)
        layout.addWidget(self.status)
        layout.addStretch(1)

        self.counter = 50
        self.original.clicked.connect(lambda: self.status.setText("Original image selected"))
        self.next.clicked.connect(self.advance)
        self.export.toggled.connect(lambda checked: self.status.setText(
            "Observation marked as reviewed" if checked else "Review mark removed"))
        self.blind.clicked.connect(lambda: self.status.setText("Blind review selected — demo state"))
        self.evidence.clicked.connect(lambda: self.status.setText("3D evidence selected — demo state"))
        self.overlay_switch.toggled.connect(lambda checked: self.status.setText(
            "Annotations visible" if checked else "Annotations hidden"))
        self.zoom.valueChanged.connect(lambda value: self.status.setText(f"Image scale · {value}%"))
        self._layout_panels()

    @staticmethod
    def action(text, parent):
        button = GlassButton(text, parent)
        button.setFixedHeight(60)
        font = QFont("DejaVu Sans"); font.setPixelSize(16)
        button.setFont(font)
        return button

    def advance(self):
        self.counter += 1
        self.status.setText(f"Observation {self.counter} · Ready for review")

    def _layout_panels(self):
        if not hasattr(self, "panel"):
            return
        margin = 28
        panel_width = min(570, round(self.width() * .55))
        self.panel.setGeometry(self.width()-panel_width-margin, margin, panel_width, self.height()-2*margin)
        self.settings.setGeometry(28, self.height()-270, self.width()-panel_width-3*margin, 242)

    def resizeEvent(self, event):
        super().resizeEvent(event)
        self._layout_panels()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--scene", choices=("garden", "grid", "paper", "aurora", "dusk"), default="garden")
    parser.add_argument("--background", type=Path)
    parser.add_argument("--screenshot", type=Path)
    args = parser.parse_args()
    app = QApplication.instance() or QApplication(sys.argv[:1])
    font = QFont("DejaVu Sans"); font.setPixelSize(14); app.setFont(font)
    view = LayeredWindow(args.scene, args.background)
    if args.screenshot:
        view.set_reduced_motion(True)
    view.show()
    if args.screenshot:
        def capture():
            args.screenshot.parent.mkdir(parents=True, exist_ok=True)
            view.grab().save(str(args.screenshot))
            stats = view.stats()
            args.screenshot.with_suffix(".json").write_text(json.dumps(stats, indent=2), encoding="utf-8")
            print(json.dumps(stats, ensure_ascii=False))
            app.exit(0 if stats["supported"] else 1)
        QTimer.singleShot(850, capture)
    return app.exec()


if __name__ == "__main__":
    raise SystemExit(main())
