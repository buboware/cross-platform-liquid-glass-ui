"""Real Qt input/state checks. GPU parity is tested separately with a display.

    QT_QPA_PLATFORM=offscreen python -m unittest discover -s tests -v
"""
import os
os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")

import unittest
from unittest.mock import patch

from PyQt6.QtCore import QEvent, QPoint, Qt
from PyQt6.QtTest import QSignalSpy, QTest
from PyQt6.QtWidgets import QApplication, QButtonGroup, QWidget, QVBoxLayout

from prismglass_native.widgets import (
    GlassButton, GlassCheckBox, GlassComboBox, GlassDialog, GlassLineEdit, GlassProgressBar,
    GlassRadioButton, GlassSlider, GlassSpinner, GlassStepper, GlassSwitch,
    GlassTable, GlassTabs, GlassTextEdit,
)


class NativeWidgetTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.app = QApplication.instance() or QApplication([])

    def setUp(self):
        self.window = QWidget()
        self.layout = QVBoxLayout(self.window)
        self.window.resize(400, 200)

    def tearDown(self):
        self.window.close()
        self.window.deleteLater()
        self.app.processEvents()

    def show(self, widget):
        self.layout.addWidget(widget)
        self.window.show()
        self.app.processEvents()
        widget.setFocus()
        return widget

    def test_button_keyboard_click_and_disabled(self):
        button = self.show(GlassButton("Save"))
        clicked = QSignalSpy(button.clicked)
        QTest.keyClick(button, Qt.Key.Key_Space)
        self.assertEqual(len(clicked), 1)
        button.setDisabled(True)
        QTest.mouseClick(button, Qt.MouseButton.LeftButton)
        self.assertEqual(len(clicked), 1)
        self.assertLess(button._surfaces()[0].opacity, 1)

    def test_checkable_button_toggles_once_per_click(self):
        button = self.show(GlassButton("Favorite"))
        button.setCheckable(True)
        for index in range(200):
            QTest.mouseClick(button, Qt.MouseButton.LeftButton)
            self.assertEqual(button.isChecked(), index % 2 == 0)

    def test_switch_keyboard_and_full_label_hit_area(self):
        switch = self.show(GlassSwitch("Synchronize"))
        toggled = QSignalSpy(switch.toggled)
        QTest.keyClick(switch, Qt.Key.Key_Space)
        self.assertTrue(switch.isChecked())
        QTest.mouseClick(switch, Qt.MouseButton.LeftButton, pos=QPoint(switch.width()-8, switch.height()//2))
        self.assertFalse(switch.isChecked())
        self.assertEqual(len(toggled), 2)

    def test_tristate_native_cycle(self):
        check = self.show(GlassCheckBox("All files"))
        check.setTristate(True)
        QTest.keyClick(check, Qt.Key.Key_Space)
        self.assertEqual(check.checkState(), Qt.CheckState.PartiallyChecked)
        QTest.keyClick(check, Qt.Key.Key_Space)
        self.assertEqual(check.checkState(), Qt.CheckState.Checked)
        QTest.keyClick(check, Qt.Key.Key_Space)
        self.assertEqual(check.checkState(), Qt.CheckState.Unchecked)

    def test_radio_exclusivity(self):
        group = QButtonGroup(self.window)
        first, second = GlassRadioButton("First"), GlassRadioButton("Second")
        group.addButton(first)
        group.addButton(second)
        self.layout.addWidget(first)
        self.show(second)
        first.click()
        second.click()
        self.assertFalse(first.isChecked())
        self.assertTrue(second.isChecked())

    def test_slider_pointer_clamps_and_keyboard_steps(self):
        slider = self.show(GlassSlider())
        slider.setRange(-20, 80)
        slider.setSingleStep(5)
        slider.setValue(30)
        QTest.keyClick(slider, Qt.Key.Key_Right)
        self.assertEqual(slider.value(), 35)
        QTest.mouseClick(slider, Qt.MouseButton.LeftButton, pos=QPoint(slider.width()-1, slider.height()//2))
        self.assertEqual(slider.value(), 80)
        QTest.mouseClick(slider, Qt.MouseButton.LeftButton, pos=QPoint(0, slider.height()//2))
        self.assertEqual(slider.value(), -20)

    def test_slider_tracking_false_commit_on_release(self):
        slider = self.show(GlassSlider())
        slider.setTracking(False)
        slider.setValue(0)
        QTest.mousePress(slider, Qt.MouseButton.LeftButton, pos=QPoint(slider.width()-14, slider.height()//2))
        self.assertEqual(slider.value(), 0)
        self.assertGreater(slider.sliderPosition(), 95)
        QTest.mouseRelease(slider, Qt.MouseButton.LeftButton, pos=QPoint(slider.width()-14, slider.height()//2))
        self.assertGreater(slider.value(), 95)
        self.assertFalse(slider.isSliderDown())

    def test_slider_vertical_and_rtl(self):
        slider = self.show(GlassSlider(Qt.Orientation.Vertical))
        QTest.mouseClick(slider, Qt.MouseButton.LeftButton, pos=QPoint(slider.width()//2, 0))
        self.assertEqual(slider.value(), slider.maximum())
        slider.setOrientation(Qt.Orientation.Horizontal)
        slider.setLayoutDirection(Qt.LayoutDirection.RightToLeft)
        QTest.mouseClick(slider, Qt.MouseButton.LeftButton, pos=QPoint(0, slider.height()//2))
        self.assertEqual(slider.value(), slider.maximum())

    def test_nontracking_drag_cancellation_does_not_commit(self):
        slider = self.show(GlassSlider())
        slider.setTracking(False)
        slider.setValue(25)
        QTest.mousePress(slider, Qt.MouseButton.LeftButton, pos=QPoint(slider.width()-14, slider.height()//2))
        self.assertTrue(slider.isSliderDown())
        self.assertEqual(slider.value(),25)
        self.app.sendEvent(slider,QEvent(QEvent.Type.UngrabMouse))
        self.assertFalse(slider.isSliderDown())
        self.assertEqual(slider.sliderPosition(),25)
        self.assertEqual(slider.value(),25)

    def test_progress_individual_range_updates_and_reset(self):
        progress = self.show(GlassProgressBar())
        progress.setRange(0,100)
        progress.setValue(50)
        progress.setMaximum(200)
        self.assertAlmostEqual(progress._surfaces()[0].progress,.25)
        progress.setMinimum(0)
        progress.setMaximum(0)
        self.assertLess(progress._surfaces()[0].progress,0)
        progress._continuous_glass(8.0)
        self.assertGreaterEqual(progress._phase,0)
        self.assertLess(progress._phase,1.9)
        progress.setRange(0,100)
        self.assertEqual(progress._phase,0)
        progress.reset()
        self.assertEqual(progress._surfaces()[0].progress,0)

    def test_editing_unicode_selection_undo_and_password(self):
        edit = self.show(GlassLineEdit("原生输入"))
        edit.selectAll()
        edit.insert("中文 Native")
        self.assertEqual(edit.text(), "中文 Native")
        edit.undo()
        self.assertEqual(edit.text(), "原生输入")
        edit.setEchoMode(edit.EchoMode.Password)
        self.assertNotEqual(edit.displayText(), edit.text())
        edit.setReadOnly(True)
        QTest.keyClicks(edit, "x")
        self.assertEqual(edit.text(), "原生输入")

    def test_text_edit_plain_text_and_native_undo(self):
        edit = self.show(GlassTextEdit("one"))
        edit.setPlaceholderText("可选择、复制和编辑的原生文本…")
        self.assertEqual(edit.placeholderText(), "可选择、复制和编辑的原生文本…")
        self.assertEqual(edit.toPlainText(), "one")
        edit.selectAll()
        edit.insertPlainText("第一行\n第二行")
        self.assertEqual(edit.toPlainText(), "第一行\n第二行")
        edit.undo()
        self.assertEqual(edit.toPlainText(), "one")

    def test_combo_keyboard_uses_native_model(self):
        combo = self.show(GlassComboBox(["One", "Two", "Three"]))
        QTest.keyClick(combo, Qt.Key.Key_Down)
        self.assertEqual(combo.currentIndex(), 1)
        self.assertEqual(combo.currentText(), "Two")

    def test_stepper_limits_and_keyboard(self):
        stepper = self.show(GlassStepper())
        stepper.setRange(1, 3)
        stepper.setValue(2)
        QTest.keyClick(stepper, Qt.Key.Key_Up)
        QTest.keyClick(stepper, Qt.Key.Key_Up)
        self.assertEqual(stepper.value(), 3)
        QTest.keyClick(stepper, Qt.Key.Key_Down)
        self.assertEqual(stepper.value(), 2)

    def test_tabs_native_keyboard_and_signal(self):
        tabs = self.show(GlassTabs(["Day", "Week", "Month"]))
        signal = QSignalSpy(tabs.currentChanged)
        QTest.keyClick(tabs, Qt.Key.Key_Right)
        self.assertEqual(tabs.currentIndex(), 1)
        self.assertEqual(len(signal), 1)

    def test_tabs_drag_previews_and_commits_once(self):
        tabs = self.show(GlassTabs(["Day", "Week", "Month"]))
        signal = QSignalSpy(tabs.currentChanged)
        start, middle, last = [tabs.tabRect(i).center() for i in range(3)]
        QTest.mousePress(tabs, Qt.MouseButton.LeftButton, pos=start)
        QTest.mouseMove(tabs, middle)
        self.assertEqual(tabs.currentIndex(), 0)
        self.assertGreater(tabs._surfaces()[1].rect.center().x(), start.x())
        self.app.sendEvent(tabs, QEvent(QEvent.Type.UngrabMouse))
        QTest.mouseRelease(tabs, Qt.MouseButton.LeftButton, pos=middle)
        self.assertEqual(tabs.currentIndex(), 0)
        self.assertEqual(len(signal), 0)
        QTest.mousePress(tabs, Qt.MouseButton.LeftButton, pos=start)
        QTest.mouseMove(tabs, last)
        QTest.mouseRelease(tabs, Qt.MouseButton.LeftButton, pos=last)
        self.assertEqual(tabs.currentIndex(), 2)
        self.assertEqual(len(signal), 1)

    def test_progress_and_spinner_have_no_widget_timers(self):
        progress = self.show(GlassProgressBar())
        progress.setRange(0, 200)
        progress.setValue(50)
        self.assertAlmostEqual(progress._surfaces()[0].progress, .25)
        progress.setRange(0, 0)
        self.assertLess(progress._surfaces()[0].progress, 0)
        spinner = GlassSpinner()
        spinner.setRunning(False)
        self.assertFalse(spinner._continuous_glass(.1))
        spinner.setRunning(True)
        self.assertTrue(spinner._continuous_glass(.1))
        self.assertGreater(spinner._surfaces()[0].phase, 0)

    def test_motion_progress_never_overshoots_after_retarget(self):
        from prismglass_native.dynamics import progress_step
        value, velocity = 0.8, 6.0
        for _ in range(240):
            old = value
            value, velocity, _ = progress_step(value, velocity, .2, 1/120)
            self.assertGreaterEqual(value, .2 - 1e-10)
            self.assertLessEqual(value, old + 1e-10)
        self.assertEqual(value, .2)

    def test_spinner_pause_freezes_phase(self):
        spinner = self.show(GlassSpinner(running=True))
        spinner._continuous_glass(.03)
        phase = spinner._phase
        spinner.setRunning(False)
        self.assertFalse(spinner._continuous_glass(.06))
        self.assertEqual(spinner._phase, phase)
        spinner.setRunning(True)
        self.assertTrue(spinner._continuous_glass(.03))
        self.assertGreater(spinner._phase, phase)

    def test_modal_helpers_release_parent_owned_dialogs(self):
        # Returning from a native modal loop does not delete a parent-owned
        # QDialog. Check the real QObject tree after helper cleanup.
        with patch.object(GlassDialog, "exec", return_value=GlassDialog.DialogCode.Accepted):
            for _ in range(5):
                self.assertTrue(GlassDialog.confirm(self.window, "Save", "Proceed?"))
                self.assertEqual(GlassDialog.prompt(self.window, "Name", "Input", "中文"), ("中文", True))
                self.app.sendPostedEvents(None, QEvent.Type.DeferredDelete)
                self.assertEqual(len(self.window.findChildren(GlassDialog)), 0)


if __name__ == "__main__":
    unittest.main()
