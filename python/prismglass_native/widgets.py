"""Native PyQt6 controls with optical bodies supplied by a shared GlassScene.

These are real Qt widgets: editing, IME, keyboard activation, focus, range
semantics and signals stay in Qt. Only the material behind each widget is
rendered by the optical compositor. There is no document or script runtime.
"""
from __future__ import annotations

import math
from typing import Iterable

from PyQt6.QtCore import QDate, QEvent, QPoint, QPointF, QRect, QRectF, QSize, Qt, pyqtSignal
from PyQt6.QtGui import QColor, QFont, QMouseEvent, QPainter, QPainterPath, QPalette, QPen
from PyQt6.QtWidgets import (
    QAbstractItemView, QCalendarWidget, QCheckBox, QComboBox, QDialog,
    QFrame, QHBoxLayout, QLabel, QLineEdit, QProgressBar, QPushButton,
    QRadioButton, QSlider, QSpinBox, QStyle, QStyleOptionComboBox,
    QTabBar, QTableWidget, QTextEdit, QVBoxLayout, QWidget,
)

from .model import Surface
from .dynamics import spring_step, progress_step, wrap_phase, CYCLE, MAX_ELAPSED, TAP_FLOOR
from .renderer import GlassScene, find_scene


def _color(widget: QWidget, role=QPalette.ColorRole.WindowText, alpha=1.0) -> QColor:
    group = QPalette.ColorGroup.Active if widget.isEnabled() else QPalette.ColorGroup.Disabled
    color = QColor(widget.palette().color(group, role))
    color.setAlphaF(color.alphaF() * alpha)
    return color


def _painter(widget: QWidget) -> QPainter:
    painter = QPainter(widget)
    painter.setRenderHint(QPainter.RenderHint.Antialiasing)
    painter.setRenderHint(QPainter.RenderHint.TextAntialiasing)
    painter.setPen(_color(widget))
    return painter


def _focus(widget: QWidget, painter: QPainter, rect: QRectF, radius: float) -> None:
    if not widget.hasFocus():
        return
    # Keep keyboard focus independent from subtle material reflections.
    painter.setBrush(Qt.BrushStyle.NoBrush)
    painter.setPen(QPen(_color(widget, QPalette.ColorRole.Highlight, .8), 1.35))
    painter.drawRoundedRect(rect.adjusted(1, 1, -1, -1), radius, radius)


class _GlassMixin:
    """Registration and one shared, demand-driven spring callback per widget."""

    def _init_glass(self, profile="control", material="clear", interactive=True):
        self.glass_profile = profile
        self.glass_material = material
        self.glass_radius = 14.0
        self._glass_scene = None
        self._glass_interactive = interactive
        self._glass_values = {"press": 0.0}
        self._glass_targets = {"press": 0.0}
        self._glass_velocities = {"press": 0.0}
        self._glass_elapsed = 0.0
        self._glass_touch = (.5, .5)
        self.setAttribute(Qt.WidgetAttribute.WA_TranslucentBackground, True)
        self.setAutoFillBackground(False)
        self.installEventFilter(self)
        self._bind_glass_scene()

    def _bind_glass_scene(self):
        scene = find_scene(self)
        if scene is self._glass_scene:
            return
        previous = self._glass_scene
        if previous is not None:
            try:
                previous.reducedMotionChanged.disconnect(self._motion_changed)
                previous.sceneChanged.disconnect(self._theme_changed)
                if hasattr(previous, "unregister"):
                    previous.unregister(self)
            except (RuntimeError, TypeError):
                pass
        self._glass_scene = scene
        if scene is not None:
            scene.register(self, self._surfaces)
            scene.reducedMotionChanged.connect(self._motion_changed)
            scene.sceneChanged.connect(self._theme_changed)
            self._theme_changed(scene.scene_name)
            self._wake_glass()

    def _theme_changed(self, _name):
        if self._glass_scene is not None:
            self.setPalette(self._glass_scene.palette())
            # Styled Qt views/editors may own a palette rather than inheriting
            # the parent palette. Propagate native colors through those parts.
            for child in self.findChildren(QWidget):
                child.setPalette(self._glass_scene.palette())
            self.update()

    def _motion_changed(self, reduced):
        if reduced:
            self._glass_values.update(self._glass_targets)
            self._glass_velocities = dict.fromkeys(self._glass_targets, 0.0)
            self._update_glass()
        else:
            self._wake_glass()

    def _update_glass(self):
        self.update()
        if self._glass_scene is not None:
            self._glass_scene.invalidate()

    def _wake_glass(self):
        scene = self._glass_scene
        if scene is not None and self.isVisible():
            if scene.reduced_motion:
                self._glass_values.update(self._glass_targets)
                self._glass_velocities = dict.fromkeys(self._glass_targets, 0.0)
                self._update_glass()
            else:
                scene.animate(self, self._glass_tick)

    def _spring(self, name, target, immediate=False):
        self._glass_values.setdefault(name, float(target))
        self._glass_velocities.setdefault(name, 0.0)
        if name == "press" and self._glass_targets.get(name) != float(target):
            self._glass_elapsed = 0.0
            if target == 0 and self._glass_targets.get(name,0)>0 and not immediate and self._glass_values[name]<TAP_FLOOR:
                self._glass_values[name]=TAP_FLOOR;self._glass_velocities[name]=0.
        self._glass_targets[name] = float(target)
        if immediate or self._glass_scene is None or not self.isVisible() or (self._glass_scene and self._glass_scene.reduced_motion):
            self._glass_values[name] = float(target)
            self._glass_velocities[name] = 0.0
            self._update_glass()
        else:
            self._wake_glass()

    def _glass_tick(self, dt):
        if not self.isVisible() or self.visibleRegion().isEmpty():
            self._glass_values.update(self._glass_targets)
            self._glass_velocities = dict.fromkeys(self._glass_targets, 0.0)
            return False
        reduced = bool(self._glass_scene and self._glass_scene.reduced_motion)
        moving = False
        dt = max(0.0, min(float(dt), MAX_ELAPSED))
        if abs(self._glass_values.get("press",0)-self._glass_targets.get("press",0))>=.001 or abs(self._glass_velocities.get("press",0))>=.01:
            self._glass_elapsed=wrap_phase(self._glass_elapsed+dt,math.pi/3)
        for name, target in self._glass_targets.items():
            value = self._glass_values[name]
            velocity = self._glass_velocities[name]
            if reduced:
                value, velocity = target, 0.0
            else:
                value, velocity, active = self._glass_step(name, value, velocity, target, dt)
                moving |= active
            self._glass_values[name], self._glass_velocities[name] = value, velocity
        continuous = self._continuous_glass(dt) if not reduced else False
        self._update_glass()
        return moving or continuous

    def _glass_step(self, name, value, velocity, target, dt):
        return (progress_step if name == "amount" else spring_step)(value, velocity, target, dt)

    def _glass_has_continuous(self):
        return False

    def _continuous_glass(self, dt):
        return False

    def _optical_motion(self):
        return {
            "press": self._glass_values.get("press", 0.0),
            "impulse": max(-.35, min(.35, self._glass_velocities.get("press", 0.0)/45.0)),
            "phase": self._glass_elapsed,
            "touch": self._glass_touch,
        }

    def _body(self, rect=None, radius=None, **kwargs):
        opacity = kwargs.pop("opacity", 1.0 if self.isEnabled() else .46)
        motion = self._optical_motion()
        motion.update(kwargs)
        return Surface(
            rect=QRectF(rect or self.rect()).adjusted(3, 3, -3, -3),
            radius=self.glass_radius if radius is None else radius,
            profile=motion.pop("profile", self.glass_profile),
            material=self.glass_material,
            opacity=opacity,
            **motion,
        )

    def _surfaces(self):
        return [self._body()]

    def eventFilter(self, watched, event):
        if watched is self:
            kind = event.type()
            if kind in (QEvent.Type.Show, QEvent.Type.ParentChange):
                self._bind_glass_scene()
                if kind == QEvent.Type.Show and self._glass_scene is not None:
                    self._theme_changed(self._glass_scene.scene_name)
                self._wake_glass()
            elif kind in (QEvent.Type.Resize, QEvent.Type.Move, QEvent.Type.Hide,
                          QEvent.Type.EnabledChange, QEvent.Type.FocusIn,
                          QEvent.Type.FocusOut, QEvent.Type.PaletteChange):
                if self._glass_scene:
                    self._glass_scene.invalidate()
            if kind in (QEvent.Type.Hide, QEvent.Type.WindowDeactivate, QEvent.Type.UngrabMouse, QEvent.Type.FocusOut) or (kind == QEvent.Type.EnabledChange and not self.isEnabled()):
                self._spring("press", 0.0, immediate=True)
                if isinstance(self,QSlider) and self.isSliderDown():
                    # A canceled non-tracking drag must not commit its preview.
                    self.setSliderPosition(self.value())
                    self.setSliderDown(False)
            if self._glass_interactive and self.isEnabled():
                if kind == QEvent.Type.MouseButtonPress and event.button()==Qt.MouseButton.LeftButton:
                    pos = event.position()
                    self._glass_touch = (max(0.,min(1.,pos.x()/max(1,self.width()))),max(0.,min(1.,pos.y()/max(1,self.height()))))
                    self._spring("press", 1.0)
                elif kind == QEvent.Type.MouseButtonRelease and event.button()==Qt.MouseButton.LeftButton:
                    self._spring("press", 0.0)
                elif kind == QEvent.Type.KeyPress and not event.isAutoRepeat() and event.key() in (Qt.Key.Key_Space, Qt.Key.Key_Return, Qt.Key.Key_Enter):
                    self._spring("press", 1.0)
                elif kind == QEvent.Type.KeyRelease and not event.isAutoRepeat() and event.key() in (Qt.Key.Key_Space, Qt.Key.Key_Return, Qt.Key.Key_Enter):
                    self._spring("press", 0.0)
        return super().eventFilter(watched, event)


class GlassButton(_GlassMixin, QPushButton):
    """A QPushButton with independent glass thickness and corner radius.

    ``volume`` scales the optical cross-section, not the widget's layout or hit
    target. A long text button keeps a shallow crown instead of becoming a tube.
    """
    def __init__(self, text="", parent=None, *, material="clear", icon_only=False,
                 volume=1.0, corner_radius=None):
        super().__init__(text, parent)
        self._glass_volume = 1.0
        self._init_glass("button-icon" if icon_only else "button-text", material)
        self.glass_radius = float(corner_radius) if corner_radius is not None else (18.0 if icon_only else 14.0)
        if not math.isfinite(self.glass_radius) or self.glass_radius < 0:
            raise ValueError("corner_radius must be a finite nonnegative value")
        self.set_volume(volume)
        self.setMinimumHeight(42)
        self.setCursor(Qt.CursorShape.PointingHandCursor)
        self.setFocusPolicy(Qt.FocusPolicy.StrongFocus)
        if icon_only:
            self.setFixedSize(42, 42)
        self._spring("choice", float(self.isChecked()), immediate=True)
        self.toggled.connect(lambda checked: self._spring("choice", float(checked)))
        self.pressed.connect(lambda: self._spring("press", 1.0))
        self.released.connect(lambda: self._spring("press", 0.0))

    def sizeHint(self):
        base = super().sizeHint()
        return QSize(max(76, base.width() + 26), max(42, base.height()))

    def _surfaces(self):
        return [self._body(active=1.0 if self.isChecked() else 0.0,
                           depth_scale=self._glass_volume,
                           shape_power=(2.1, 2.1), corner_integration=.36)]

    def set_volume(self, value):
        """Set the raised glass cross-section multiplier (0.5–1.5)."""
        value = float(value)
        if not math.isfinite(value) or not .5 <= value <= 1.5:
            raise ValueError("volume must be finite and between 0.5 and 1.5")
        self._glass_volume = value
        self._update_glass()

    @property
    def volume(self):
        return self._glass_volume

    def paintEvent(self, event):
        painter = _painter(self)
        rect = self.rect().adjusted(15, 0, -15, 0)
        shift = round(self._glass_values.get("press", 0.0))
        rect.translate(0, shift)
        if not self.icon().isNull():
            size = self.iconSize()
            gap = 7 if self.text() else 0
            width = size.width() + gap + self.fontMetrics().horizontalAdvance(self.text().replace("&", ""))
            x = (self.width() - width) // 2
            self.icon().paint(painter, QRect(x, (self.height() - size.height()) // 2 + shift, size.width(), size.height()))
            rect.setLeft(x + size.width() + gap)
            painter.drawText(rect, Qt.AlignmentFlag.AlignVCenter | Qt.AlignmentFlag.AlignLeft | Qt.TextFlag.TextShowMnemonic, self.text())
        else:
            painter.drawText(rect, Qt.AlignmentFlag.AlignCenter | Qt.TextFlag.TextShowMnemonic, self.text())
        _focus(self, painter, QRectF(self.rect()).adjusted(4, 4, -4, -4), self.glass_radius)


class GlassSwitch(_GlassMixin, QCheckBox):
    def __init__(self, text="", parent=None):
        super().__init__(text, parent)
        self._init_glass("control")
        self.setMinimumHeight(38)
        self.setCursor(Qt.CursorShape.PointingHandCursor)
        self.setFocusPolicy(Qt.FocusPolicy.StrongFocus)
        self._spring("value", float(self.isChecked()), immediate=True)
        self.toggled.connect(lambda value: self._spring("value", float(value)))

    def sizeHint(self):
        return QSize(62 + (self.fontMetrics().horizontalAdvance(self.text()) + 12 if self.text() else 0), 38)

    def _track(self):
        return QRectF(4, (self.height() - 29) / 2, 49, 29)

    def _surfaces(self):
        track = self._track()
        value = min(1.05, max(-.05, self._glass_values.get("value", float(self.isChecked()))))
        knob = QRectF(track.x() + 3 + value * 20, track.y() + 3, 23, 23)
        opacity = 1.0 if self.isEnabled() else .46
        return [
            Surface(rect=track, radius=14.5, profile="control", shape="track", fill=value, opacity=opacity),
            Surface(rect=knob, radius=11.5, profile="control", active=max(0.,min(1.,value)), opacity=opacity, **self._optical_motion()),
        ]

    def hitButton(self, pos):
        return self.rect().contains(pos)

    def paintEvent(self, event):
        painter = _painter(self)
        painter.drawText(self.rect().adjusted(66, 0, -3, 0), Qt.AlignmentFlag.AlignVCenter | Qt.TextFlag.TextShowMnemonic, self.text())
        _focus(self, painter, self._track().adjusted(-2, -2, 2, 2), 16)


class GlassCheckBox(_GlassMixin, QCheckBox):
    def __init__(self, text="", parent=None):
        super().__init__(text, parent)
        self._init_glass("interior-choice")
        self.setMinimumHeight(33)
        self.setFocusPolicy(Qt.FocusPolicy.StrongFocus)
        self._spring("choice", float(self.isChecked()), immediate=True)
        self.stateChanged.connect(lambda _: self._spring("choice", float(self.isChecked())))

    def sizeHint(self):
        return QSize(36 + self.fontMetrics().horizontalAdvance(self.text()), 33)

    def _box(self):
        return QRectF(4, (self.height() - 21) / 2, 21, 21)

    def _surfaces(self):
        return [Surface(rect=self._box(), radius=6, profile="interior-choice", active=max(0.,min(1.,self._glass_values.get("choice",float(self.isChecked())))), opacity=1.0 if self.isEnabled() else .46, **self._optical_motion())]

    def hitButton(self, pos):
        return self.rect().contains(pos)

    def paintEvent(self, event):
        painter = _painter(self)
        rect = self._box()
        painter.setPen(QPen(_color(self), 1.8, Qt.PenStyle.SolidLine, Qt.PenCapStyle.RoundCap, Qt.PenJoinStyle.RoundJoin))
        if self.checkState() == Qt.CheckState.PartiallyChecked:
            painter.drawLine(QPointF(rect.x()+6, rect.center().y()), QPointF(rect.right()-6, rect.center().y()))
        elif self.isChecked():
            path = QPainterPath(QPointF(rect.x()+5, rect.y()+10))
            path.lineTo(rect.x()+9, rect.y()+14)
            path.lineTo(rect.x()+16, rect.y()+6)
            painter.drawPath(path)
        painter.drawText(self.rect().adjusted(36, 0, -2, 0), Qt.AlignmentFlag.AlignVCenter | Qt.TextFlag.TextShowMnemonic, self.text())
        _focus(self, painter, rect.adjusted(-2, -2, 2, 2), 8)


class GlassRadioButton(_GlassMixin, QRadioButton):
    def __init__(self, text="", parent=None):
        super().__init__(text, parent)
        self._init_glass("interior-choice")
        self.setMinimumHeight(33)
        self._spring("choice", float(self.isChecked()), immediate=True)
        self.toggled.connect(lambda checked: self._spring("choice", float(checked)))

    def sizeHint(self):
        return QSize(36 + self.fontMetrics().horizontalAdvance(self.text()), 33)

    def _box(self):
        return QRectF(4, (self.height() - 21) / 2, 21, 21)

    def _surfaces(self):
        return [Surface(rect=self._box(), radius=10.5, profile="interior-choice", active=max(0.,min(1.,self._glass_values.get("choice",float(self.isChecked())))), opacity=1.0 if self.isEnabled() else .46, **self._optical_motion())]

    def hitButton(self, pos):
        return self.rect().contains(pos)

    def paintEvent(self, event):
        painter = _painter(self)
        if self.isChecked():
            painter.setBrush(_color(self))
            painter.setPen(Qt.PenStyle.NoPen)
            painter.drawEllipse(self._box().center(), 3.5, 3.5)
        painter.setPen(_color(self))
        painter.drawText(self.rect().adjusted(36, 0, -2, 0), Qt.AlignmentFlag.AlignVCenter | Qt.TextFlag.TextShowMnemonic, self.text())
        _focus(self, painter, self._box().adjusted(-2, -2, 2, 2), 12)


class GlassSlider(_GlassMixin, QSlider):
    def __init__(self, orientation=Qt.Orientation.Horizontal, parent=None):
        super().__init__(orientation, parent)
        self._init_glass("control")
        self.setRange(0, 100)
        self.setFocusPolicy(Qt.FocusPolicy.StrongFocus)
        if orientation == Qt.Orientation.Horizontal:
            self.setMinimumHeight(36)
        else:
            self.setMinimumWidth(36)
        self.valueChanged.connect(lambda _: self._update_glass())
        self.sliderMoved.connect(lambda _: self._update_glass())

    def sizeHint(self):
        return QSize(180, 36) if self.orientation() == Qt.Orientation.Horizontal else QSize(36, 180)

    def _fraction(self):
        value = (self.sliderPosition() - self.minimum()) / max(1, self.maximum() - self.minimum())
        if self.invertedAppearance() ^ (self.orientation() == Qt.Orientation.Horizontal and self.layoutDirection() == Qt.LayoutDirection.RightToLeft):
            value = 1 - value
        if self.orientation() == Qt.Orientation.Vertical:
            value = 1 - value
        return value

    def _geometry(self):
        value = self._fraction()
        if self.orientation() == Qt.Orientation.Horizontal:
            rail = QRectF(13, self.height()/2-3, max(0, self.width()-26), 6)
            center = QPointF(rail.x() + value*rail.width(), rail.center().y())
        else:
            rail = QRectF(self.width()/2-3, 13, 6, max(0, self.height()-26))
            center = QPointF(rail.center().x(), rail.y() + value*rail.height())
        knob = QRectF(center.x()-12, center.y()-12, 24, 24)
        return rail, knob

    def _surfaces(self):
        rail, knob = self._geometry()
        return [Surface(rect=rail, radius=3, shape="track", fill=self._fraction(), opacity=.8 if self.isEnabled() else .35), Surface(rect=knob, radius=12, profile="control", opacity=1.0 if self.isEnabled() else .46, **self._optical_motion())]

    def _pointer_value(self, position):
        horizontal = self.orientation() == Qt.Orientation.Horizontal
        span = max(1, (self.width() if horizontal else self.height()) - 26)
        pos = round((position.x() if horizontal else position.y()) - 13)
        upside = self.invertedAppearance() ^ (self.layoutDirection() == Qt.LayoutDirection.RightToLeft if horizontal else True)
        return QStyle.sliderValueFromPosition(self.minimum(), self.maximum(), pos, span, upside)

    def mousePressEvent(self, event):
        if event.button() != Qt.MouseButton.LeftButton:
            return super().mousePressEvent(event)
        self.setFocus(Qt.FocusReason.MouseFocusReason)
        self.setSliderDown(True)
        self.setSliderPosition(self._pointer_value(event.position()))
        event.accept()

    def mouseMoveEvent(self, event):
        if self.isSliderDown():
            self.setSliderPosition(self._pointer_value(event.position()))
            event.accept()
        else:
            super().mouseMoveEvent(event)

    def mouseReleaseEvent(self, event):
        if event.button() == Qt.MouseButton.LeftButton and self.isSliderDown():
            self.setSliderPosition(self._pointer_value(event.position()))
            if not self.hasTracking():
                self.setValue(self.sliderPosition())
            self.setSliderDown(False)
            event.accept()
        else:
            super().mouseReleaseEvent(event)

    def paintEvent(self, event):
        painter = _painter(self)
        if self.hasFocus():
            _focus(self, painter, self._geometry()[1].adjusted(-3, -3, 3, 3), 15)


_FIELD_STYLE = "background: transparent; border: none;"


class GlassLineEdit(_GlassMixin, QLineEdit):
    def __init__(self, text="", parent=None):
        super().__init__(text, parent)
        self.setFrame(False)
        self.setStyleSheet("QLineEdit {" + _FIELD_STYLE + "padding: 4px 12px; }")
        self.setMinimumHeight(43)
        self._init_glass("field")
        self.glass_radius = 12

    def paintEvent(self, event):
        super().paintEvent(event)
        painter = _painter(self)
        _focus(self, painter, QRectF(self.rect()).adjusted(4, 4, -4, -4), 12)


class GlassTextEdit(_GlassMixin, QTextEdit):
    def __init__(self, text="", parent=None):
        super().__init__(parent)
        self._glass_placeholder = ""
        self.setPlainText(text)
        self.setFrameShape(QFrame.Shape.NoFrame)
        self.setStyleSheet("QTextEdit {" + _FIELD_STYLE + "padding: 10px; }")
        self.viewport().setAutoFillBackground(False)
        self.setMinimumHeight(100)
        self._init_glass("field")
        self.glass_radius = 15

    def setPlaceholderText(self, text):
        self._glass_placeholder = str(text)
        # QTextEdit's one-line placeholder bounds can clip CJK fallback glyphs
        # when the system Latin font has shorter metrics. Keep Qt's document,
        # cursor and IME painting, and use a full native viewport text rectangle
        # only for the empty-field hint.
        super().setPlaceholderText("")
        self.viewport().update()

    def placeholderText(self):
        return self._glass_placeholder

    def paintEvent(self, event):
        super().paintEvent(event)
        if self.document().isEmpty() and self._glass_placeholder:
            painter = QPainter(self.viewport())
            painter.setClipRegion(event.region())
            painter.setRenderHint(QPainter.RenderHint.TextAntialiasing)
            painter.setFont(self.font())
            painter.setPen(_color(self, QPalette.ColorRole.PlaceholderText))
            margin = math.ceil(self.document().documentMargin())
            rect = self.viewport().rect().adjusted(margin, margin, -margin, -margin)
            painter.drawText(rect, Qt.AlignmentFlag.AlignLeading | Qt.AlignmentFlag.AlignTop | Qt.TextFlag.TextWordWrap, self._glass_placeholder)


class GlassComboBox(_GlassMixin, QComboBox):
    def __init__(self, items: Iterable[str] = (), parent=None):
        super().__init__(parent)
        self.addItems(list(items))
        self.setMinimumHeight(43)
        self.setStyleSheet("QComboBox {" + _FIELD_STYLE + "padding: 4px 14px; } QComboBox::drop-down { border: none; width: 26px; }")
        self._init_glass("field")
        self.glass_radius = 12

    def paintEvent(self, event):
        # QComboBox continues to own the popup, keyboard search and model.
        painter = _painter(self)
        text = self.fontMetrics().elidedText(self.currentText(), Qt.TextElideMode.ElideRight, max(0, self.width()-49))
        if not self.isEditable():
            painter.drawText(self.rect().adjusted(15, 0, -34, 0), Qt.AlignmentFlag.AlignVCenter | Qt.AlignmentFlag.AlignLeft, text)
        x, y = self.width()-22, self.height()/2
        painter.setPen(QPen(_color(self), 1.5, Qt.PenStyle.SolidLine, Qt.PenCapStyle.RoundCap))
        path = QPainterPath(QPointF(x-4, y-2))
        path.lineTo(x, y+2)
        path.lineTo(x+4, y-2)
        painter.drawPath(path)
        _focus(self, painter, QRectF(self.rect()).adjusted(4, 4, -4, -4), 12)


class GlassStepper(_GlassMixin, QSpinBox):
    def __init__(self, parent=None):
        super().__init__(parent)
        self.setMinimumHeight(43)
        self.setRange(0, 999)
        self.setFrame(False)
        self.setStyleSheet("QSpinBox {" + _FIELD_STYLE + "padding: 4px 12px;} QSpinBox::up-button, QSpinBox::down-button {border: none; background: transparent; width: 24px;}")
        self._init_glass("field")
        self.glass_radius = 12


class GlassTabs(_GlassMixin, QTabBar):
    def __init__(self, labels: Iterable[str] = (), parent=None):
        super().__init__(parent)
        self._pressed_tab = None
        self._dragging_lens = False
        self.setDrawBase(False)
        self.setExpanding(True)
        self.setUsesScrollButtons(False)
        self.setFocusPolicy(Qt.FocusPolicy.StrongFocus)
        self.setMinimumHeight(43)
        self._init_glass("control")
        self.glass_radius = 19
        for label in labels:
            self.addTab(label)
        self.currentChanged.connect(self._selected)
        self._selected(self.currentIndex(), immediate=True)

    def tabSizeHint(self, index):
        return QSize(max(52, self.fontMetrics().horizontalAdvance(self.tabText(index))+30), 43)

    def _selected(self, index, immediate=False):
        if index < 0:
            return
        rect = self.tabRect(index)
        self._spring("lens_x", rect.x()+4, immediate)
        self._spring("lens_w", max(0, rect.width()-8), immediate)

    def _glass_step(self, name, value, velocity, target, dt):
        if name in ("lens_x", "lens_w"):
            stiffness, damping = (460, 26) if self._dragging_lens else (315, 18)
            return spring_step(value, velocity, target, dt, stiffness, damping)
        return super()._glass_step(name, value, velocity, target, dt)

    def _available_tabs(self):
        return [(i, self.tabRect(i)) for i in range(self.count())
                if self.isTabEnabled(i) and self.isTabVisible(i)
                and self.rect().intersects(self.tabRect(i))]

    def mousePressEvent(self, event):
        # Applications that opt into Qt's tab rearranging/closing keep its
        # pointer behavior. The default segmented selector previews on drag.
        if (event.button() != Qt.MouseButton.LeftButton or self.isMovable() or self.tabsClosable()
                or self.shape() not in (QTabBar.Shape.RoundedNorth, QTabBar.Shape.RoundedSouth,
                                       QTabBar.Shape.TriangularNorth, QTabBar.Shape.TriangularSouth)):
            super().mousePressEvent(event)
            return
        index = self.tabAt(event.position().toPoint())
        if index >= 0 and self.isTabEnabled(index):
            self.setFocus(Qt.FocusReason.MouseFocusReason)
            self._pressed_tab = (index, event.position())
            self.tabBarClicked.emit(index)
        event.accept()

    def mouseMoveEvent(self, event):
        if self._pressed_tab is None:
            super().mouseMoveEvent(event)
            return
        _, start = self._pressed_tab
        shift = event.position() - start
        if not self._dragging_lens and abs(shift.y()) > max(8, abs(shift.x())):
            self._cancel_lens_drag()
            return
        if self._dragging_lens or abs(shift.x()) > 6:
            tabs = self._available_tabs()
            if not tabs:
                self._cancel_lens_drag()
                return
            self._dragging_lens = True
            centers = [rect.center().x() for _, rect in tabs]
            center = min(max(event.position().x(), min(centers)), max(centers))
            _, nearest = min(tabs, key=lambda tab: abs(tab[1].center().x() - center))
            width = max(1, nearest.width()-8)
            if not (self._glass_scene and self._glass_scene.reduced_motion):
                width *= 1.045
            self._spring("lens_x", center-width/2)
            self._spring("lens_w", width)
        event.accept()

    def mouseReleaseEvent(self, event):
        if self._pressed_tab is None or event.button() != Qt.MouseButton.LeftButton:
            super().mouseReleaseEvent(event)
            return
        pressed, _ = self._pressed_tab
        dragging = self._dragging_lens
        self._pressed_tab = None
        self._dragging_lens = False
        tabs = self._available_tabs()
        if dragging and tabs:
            index, _ = min(tabs, key=lambda tab: abs(tab[1].center().x() - event.position().x()))
            self.setCurrentIndex(index)
        elif self.tabAt(event.position().toPoint()) == pressed and self.isTabEnabled(pressed):
            self.setCurrentIndex(pressed)
        self._selected(self.currentIndex())
        event.accept()

    def _cancel_lens_drag(self):
        self._pressed_tab = None
        self._dragging_lens = False
        self._selected(self.currentIndex())

    def eventFilter(self, watched, event):
        if watched is self and self._pressed_tab is not None:
            kind = event.type()
            if (kind in (QEvent.Type.UngrabMouse, QEvent.Type.Hide, QEvent.Type.WindowDeactivate,
                         QEvent.Type.FocusOut)
                    or (kind == QEvent.Type.EnabledChange and not self.isEnabled())
                    or (kind == QEvent.Type.KeyPress and event.key() == Qt.Key.Key_Escape)):
                self._cancel_lens_drag()
        return super().eventFilter(watched, event)

    def resizeEvent(self, event):
        super().resizeEvent(event)
        if hasattr(self, "_glass_values"):
            self._selected(self.currentIndex(), immediate=True)

    def _surfaces(self):
        if self.count() == 0:
            return []
        base = Surface(rect=QRectF(self.rect()).adjusted(3, 3, -3, -3), radius=19, shape="track", fill=0)
        width = self._glass_values.get("lens_w", 60)
        speed = abs(self._glass_velocities.get("lens_x", 0.0))
        stretch = min(.22, speed*.00048)
        width = max(0.0, min(self.width()-6, width*(1+stretch)))
        center = self._glass_values.get("lens_x", 4) + self._glass_values.get("lens_w", 60)/2
        x = max(3.0, min(self.width()-3-width, center-width/2))
        height = max(0.0, self.height()-10)/math.sqrt(1+stretch)
        rect = QRectF(x, (self.height()-height)/2, width, height)
        return [base, Surface(rect=rect, radius=16, profile="control", **self._optical_motion())]

    def paintEvent(self, event):
        painter = _painter(self)
        for i in range(self.count()):
            painter.setPen(_color(self, alpha=1.0 if i == self.currentIndex() else .64))
            font = QFont(self.font())
            font.setWeight(QFont.Weight.Medium if i == self.currentIndex() else QFont.Weight.Normal)
            painter.setFont(font)
            painter.drawText(self.tabRect(i), Qt.AlignmentFlag.AlignCenter | Qt.TextFlag.TextShowMnemonic, self.tabText(i))
        if self.currentIndex() >= 0:
            _focus(self, painter, QRectF(self.tabRect(self.currentIndex())).adjusted(5, 5, -5, -5), 16)


class GlassProgressBar(_GlassMixin, QProgressBar):
    def __init__(self, parent=None):
        super().__init__(parent)
        self.setRange(0, 100)
        self.setValue(0)
        self.setTextVisible(True)
        self.setMinimumHeight(30)
        self._phase = 0.0
        self._was_indeterminate=False
        self._init_glass("progress", interactive=False)
        self._spring("amount", 0.0, immediate=True)
        self.valueChanged.connect(self._progress_changed)

    def _progress_changed(self, _value=None):
        indeterminate=self.minimum()==self.maximum()==0
        if indeterminate!=self._was_indeterminate:
            self._phase=0.
            self._was_indeterminate=indeterminate
        value = max(0.0, min(1.0, (self.value()-self.minimum())/max(1, self.maximum()-self.minimum())))
        self._spring("amount", value, immediate=self._glass_scene is None)
        self._update_glass()

    def setRange(self, minimum, maximum):
        super().setRange(minimum, maximum)
        if hasattr(self, "_glass_scene"):
            self._progress_changed()
            self._wake_glass()
            self._update_glass()

    def setMinimum(self, minimum):
        super().setMinimum(minimum)
        if hasattr(self,"_glass_scene"):
            self._progress_changed();self._wake_glass()

    def setMaximum(self, maximum):
        super().setMaximum(maximum)
        if hasattr(self,"_glass_scene"):
            self._progress_changed();self._wake_glass()

    def reset(self):
        super().reset()
        if hasattr(self,"_glass_scene"):
            self._progress_changed()

    def _glass_has_continuous(self):
        return self.minimum()==self.maximum()==0

    def _continuous_glass(self, dt):
        if self._glass_has_continuous():
            self._phase=wrap_phase(self._phase+dt,CYCLE)
            return True
        if abs(self._glass_velocities.get("amount",0.0))>.0:
            self._phase=wrap_phase(self._phase+dt,1.1)
        return False

    def _surfaces(self):
        value = -1.0 if self.minimum() == self.maximum() == 0 else max(0.0, min(1.0, self._glass_values.get("amount", 0.0)))
        if value < 0 and self._glass_scene and not self._glass_scene.reduced_motion:
            self._wake_glass()
        return [Surface(rect=QRectF(4, 4, self.width()-8, 11), radius=5.5, profile="progress", shape="progress", progress=value, phase=self._phase, reduced_motion=bool(self._glass_scene and self._glass_scene.reduced_motion), velocity=(self._glass_velocities.get("amount", 0.0), 0.0))]

    def paintEvent(self, event):
        if self.isTextVisible():
            painter = _painter(self)
            font = QFont(self.font())
            font.setPointSizeF(max(8, font.pointSizeF()-1))
            painter.setFont(font)
            painter.drawText(self.rect().adjusted(4, 16, -4, 0), Qt.AlignmentFlag.AlignVCenter | Qt.AlignmentFlag.AlignRight, self.text())


class GlassSpinner(_GlassMixin, QWidget):
    runningChanged = pyqtSignal(bool)

    def __init__(self, parent=None, *, running=True):
        super().__init__(parent)
        self._running = bool(running)
        self._phase = 0.0
        self._init_glass("control", interactive=False)
        self.setFixedSize(42, 42)
        self.setAccessibleName("加载中")

    def isRunning(self):
        return self._running

    def setRunning(self, running):
        running = bool(running)
        if running == self._running:
            return
        self._running = running
        self.runningChanged.emit(running)
        self._wake_glass()
        self._update_glass()

    def _glass_has_continuous(self):
        return self._running

    def _continuous_glass(self, dt):
        if self._running:
            self._phase=wrap_phase(self._phase+dt,CYCLE)
        return self._running

    def _surfaces(self):
        if self._running and self._glass_scene and not self._glass_scene.reduced_motion:
            self._wake_glass()
        return [Surface(rect=QRectF(self.rect()).adjusted(5, 5, -5, -5), radius=16, profile="control", shape="spinner", progress=self._phase, phase=self._phase, reduced_motion=bool(self._glass_scene and self._glass_scene.reduced_motion))]

    def paintEvent(self, event):
        pass  # GPU optical ring; this QWidget retains native accessibility.


class GlassPanel(_GlassMixin, QFrame):
    def __init__(self, parent=None, *, material="soft", veil=False):
        super().__init__(parent)
        self._veil = veil
        self._init_glass("panel", material, interactive=False)
        self.glass_radius = 26
        self.setFrameShape(QFrame.Shape.NoFrame)

    def _surfaces(self):
        return [self._body(veil=self._veil)]


class GlassTable(_GlassMixin, QTableWidget):
    """A native editable/sortable table; only visible rows get optical bodies."""

    def __init__(self, rows=0, columns=0, parent=None):
        super().__init__(rows, columns, parent)
        self.setFrameShape(QFrame.Shape.NoFrame)
        self.setShowGrid(False)
        self.verticalHeader().hide()
        self.setAlternatingRowColors(False)
        self.setSelectionBehavior(QAbstractItemView.SelectionBehavior.SelectRows)
        self.setStyleSheet("QTableWidget {background: transparent; border: none;} QTableWidget::item {background: transparent; padding: 7px; border: none;} QTableWidget::item:selected {background: rgba(125,145,165,45);} QHeaderView::section {background: transparent; border: none; padding: 9px; font-weight: 600;} QTableCornerButton::section {background: transparent; border: none;}")
        self.viewport().setAutoFillBackground(False)
        self.horizontalHeader().setAutoFillBackground(False)
        self.horizontalHeader().viewport().setAutoFillBackground(False)
        self._init_glass("data-row", interactive=False)
        self.verticalScrollBar().valueChanged.connect(lambda _: self._update_glass())
        self.horizontalScrollBar().valueChanged.connect(lambda _: self._update_glass())
        self.horizontalHeader().sectionResized.connect(lambda *_: self._update_glass())

    def _surfaces(self):
        result = []
        origin = self.viewport().mapTo(self, QPoint(0, 0))
        top = self.rowAt(0)
        if top < 0:
            return result
        for row in range(top, self.rowCount()):
            y = self.rowViewportPosition(row)
            if y >= self.viewport().height():
                break
            rect = QRectF(origin.x()+2, origin.y()+y+2, max(0, self.viewport().width()-4), max(0, self.rowHeight(row)-4))
            result.append(Surface(rect=rect, radius=8, profile="data-row", opacity=.72))
        return result


class GlassCalendar(_GlassMixin, QCalendarWidget):
    def __init__(self, parent=None):
        super().__init__(parent)
        self.setGridVisible(False)
        self.setVerticalHeaderFormat(QCalendarWidget.VerticalHeaderFormat.NoVerticalHeader)
        self.setStyleSheet("QCalendarWidget QWidget {background: transparent;} QCalendarWidget QToolButton {border: none; background: transparent; padding: 6px;} QCalendarWidget QAbstractItemView {background: transparent; selection-background-color: rgba(125,145,165,55); outline: none;} QCalendarWidget QSpinBox {background: transparent;}")
        self._init_glass("panel", "soft", interactive=False)
        for child in self.findChildren(QWidget):
            child.setAutoFillBackground(False)


class GlassDialog(QDialog):
    """A real modal Qt window with its own native scene and normal accept/reject."""

    def __init__(self, title="提示", message="", parent=None, *, confirm=True):
        super().__init__(parent)
        self.setWindowTitle(title)
        self.setModal(True)
        self.setMinimumSize(440, 250)
        window_layout = QVBoxLayout(self)
        window_layout.setContentsMargins(0, 0, 0, 0)
        self.scene = GlassScene(self)
        window_layout.addWidget(self.scene)
        outer = QVBoxLayout(self.scene)
        outer.setContentsMargins(24, 24, 24, 24)
        self.panel = GlassPanel(material="soft")
        outer.addWidget(self.panel)
        self.body = QVBoxLayout(self.panel)
        self.body.setContentsMargins(24, 22, 24, 22)
        self.body.setSpacing(14)
        heading = QLabel(title)
        font = QFont(heading.font())
        font.setPointSizeF(font.pointSizeF()+5)
        font.setWeight(QFont.Weight.DemiBold)
        heading.setFont(font)
        self.body.addWidget(heading)
        label = QLabel(message)
        label.setWordWrap(True)
        label.setTextInteractionFlags(Qt.TextInteractionFlag.NoTextInteraction)
        self.body.addWidget(label)
        self.body.addStretch(1)
        actions = QHBoxLayout()
        actions.addStretch(1)
        if confirm:
            cancel = GlassButton("取消")
            cancel.clicked.connect(self.reject)
            actions.addWidget(cancel)
        accept = GlassButton("确定")
        accept.setDefault(True)
        accept.clicked.connect(self.accept)
        actions.addWidget(accept)
        self.body.addLayout(actions)

    @classmethod
    def confirm(cls, parent, title, message):
        dialog = cls(title, message, parent)
        try:
            return dialog.exec() == QDialog.DialogCode.Accepted
        finally:
            # Parent-owned Qt dialogs otherwise remain alive after exec().
            # Dispose the per-window scene/context when this helper returns.
            dialog.deleteLater()

    @classmethod
    def prompt(cls, parent, title, message, text=""):
        dialog = cls(title, message, parent)
        edit = GlassLineEdit(text)
        dialog.body.insertWidget(2, edit)
        edit.setFocus()
        try:
            accepted = dialog.exec() == QDialog.DialogCode.Accepted
            return edit.text(), accepted
        finally:
            dialog.deleteLater()
