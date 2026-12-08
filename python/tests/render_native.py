"""Real native Qt/OpenGL integration check; requires a display with OpenGL.

python tests/render_native.py --output ./build/validation
It measures correctness and culling, not target-device frame rate.
"""
import argparse
import json
from pathlib import Path
import sys
import traceback

from PyQt6.QtCore import Qt, QTimer
from PyQt6.QtTest import QSignalSpy, QTest
from PyQt6.QtWidgets import QApplication, QLabel, QVBoxLayout, QHBoxLayout, QScrollArea, QWidget, QPushButton, QSlider, QLineEdit
from prismglass_native import (GlassScene, GlassButton, GlassSwitch, GlassCheckBox,
                       GlassSlider, GlassLineEdit, GlassPanel, GlassProgressBar,
                       GlassSpinner, ensure_surface_format)


def main():
    parser=argparse.ArgumentParser();parser.add_argument("--output",type=Path,default=Path("./build/validation"));parser.add_argument("--stress",type=int,default=1000)
    args=parser.parse_args();args.output.mkdir(parents=True,exist_ok=True)
    ensure_surface_format();app=QApplication([])
    app.setQuitOnLastWindowClosed(False)
    scene=GlassScene(scene="grid");scene.resize(580,460)
    layout=QVBoxLayout(scene);layout.setContentsMargins(26,22,26,22)
    title=QLabel("PRISM / NATIVE QT");font=title.font();font.setPointSize(20);font.setBold(True);title.setFont(font);layout.addWidget(title)
    panel=GlassPanel(material="clear");inner=QVBoxLayout(panel);inner.setContentsMargins(22,20,22,20)
    button=GlassButton("保存 / Save");button.setCheckable(True)
    toggle=GlassSwitch("即时同步 / Synchronize")
    check=GlassCheckBox("保留原图 / Keep originals")
    slider=GlassSlider();slider.setRange(0,100);slider.setValue(64)
    field=GlassLineEdit("原生文本 / Native input")
    progress=GlassProgressBar();progress.setValue(64)
    for widget in (button,toggle,check,slider,field,progress):inner.addWidget(widget)
    layout.addWidget(panel)
    scene.set_reduced_motion(True)
    report={"kind":"actual native PyQt/OpenGL integration", "target_device_fps_measured":False,"checks":{}}
    owned=[]
    def fail(exc):
        report.update(passed=False,error=str(exc),traceback=traceback.format_exc(),scene=scene.stats())
        (args.output/"python_native_integration.json").write_text(json.dumps(report,ensure_ascii=False,indent=2))
        print(json.dumps(report,ensure_ascii=False),flush=True);app.exit(1)
    def interaction_checks():
        try:
            assert scene.stats()["supported"],scene.stats()
            assert isinstance(button,QPushButton) and isinstance(slider,QSlider) and isinstance(field,QLineEdit)
            clicked=QSignalSpy(button.clicked)
            for index in range(10000):
                button.click()
                assert button.isChecked()==(index%2==0)
            assert len(clicked)==10000
            button.setEnabled(False);button.click();assert len(clicked)==10000;button.setEnabled(True)
            QTest.keyClick(toggle,Qt.Key.Key_Space);assert toggle.isChecked()
            QTest.mouseClick(check,Qt.MouseButton.LeftButton);assert check.isChecked()
            slider.setSingleStep(5);QTest.keyClick(slider,Qt.Key.Key_Right);assert slider.value()==69
            field.selectAll();field.insert("中文 Native");assert field.text()=="中文 Native"
            field.undo();assert field.text()=="原生文本 / Native input"
            field.clearFocus();button.clearFocus()
            report["checks"].update(native_subclasses=True,click_state_transitions=10000,click_signals=10000,disabled_clicks_ignored=True,keyboard_switch_and_slider=True,unicode_edit_undo=True)
            scene.invalidate()
            QTimer.singleShot(250,save_first)
        except Exception as exc:fail(exc)
    def save_first():
        try:
            assert scene.grab().save(str(args.output/"python_native_controls.png"))
            assert scene.stats()["supported"],scene.stats()
            report["controls_scene"]=scene.stats()
            assert not scene._timer.isActive(),"Idle scene kept its animation timer running"
            report["checks"]["idle_animation_timer_stopped"]=True
            frame=scene._canvas.backend.frames;scene.invalidate()
            app.processEvents()
            report["checks"]["repeat_frame_cache_reused"]=scene._canvas.backend.cache_hits>0
            # Native scroll clipping/culling under many instantiated controls.
            stress=GlassScene(scene="paper");stress.resize(440,340);stress.set_reduced_motion(True)
            outer=QVBoxLayout(stress);scroll=QScrollArea();scroll.setWidgetResizable(True)
            content=QWidget();stack=QVBoxLayout(content)
            for index in range(args.stress):
                b=GlassButton(f"原生控件 {index:04}");b.setFixedHeight(40);stack.addWidget(b)
            scroll.setWidget(content);content.setAutoFillBackground(False);scroll.viewport().setAutoFillBackground(False)
            scroll.setStyleSheet("QScrollArea {background:transparent;border:0}");outer.addWidget(scroll)
            owned.extend([stress,scroll,content]);stress.show()
            QTimer.singleShot(400,lambda:scroll_checks(stress,scroll))
        except Exception as exc:fail(exc)
    def scroll_checks(stress,scroll):
        try:
            assert stress.stats()["supported"],stress.stats()
            first=stress._collect();first_ids={x.key for x in first}
            assert len(first)<20,(len(first),args.stress)
            scroll.verticalScrollBar().setValue(scroll.verticalScrollBar().maximum())
            app.processEvents();stress.invalidate_geometry();last=stress._collect()
            assert len(last)<20
            assert not first_ids.intersection({x.key for x in last})
            report["checks"].update(registered_stress_controls=args.stress,visible_at_top=len(first),visible_at_bottom=len(last),offscreen_controls_culled=True,scroll_geometry_changed=True)
            report["stress_scene"]=stress.stats()
            report["passed"]=True
            (args.output/"python_native_integration.json").write_text(json.dumps(report,ensure_ascii=False,indent=2))
            print(json.dumps(report,ensure_ascii=False),flush=True)
            app.quit()
        except Exception as exc:fail(exc)
    scene.show();QTimer.singleShot(400,interaction_checks)
    return app.exec()


if __name__=="__main__":raise SystemExit(main())
