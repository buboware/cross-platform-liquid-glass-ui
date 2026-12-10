"""Executable native widget catalogue; all examples have real Qt behavior."""
from __future__ import annotations

import argparse
import csv
import json
import math
from pathlib import Path
import sys

from PyQt6.QtCore import QDate, QPoint, QRectF, Qt, QTimer, QSignalBlocker
from PyQt6.QtGui import QColor, QFont, QPainter, QPainterPath, QPen
from PyQt6.QtWidgets import (
    QApplication, QButtonGroup, QDialog, QFileDialog, QFormLayout, QFrame, QGridLayout,
    QHBoxLayout, QHeaderView, QLabel, QScrollArea, QTableWidgetItem, QVBoxLayout,
    QWidget,
)

from .renderer import GlassScene, ensure_surface_format
from .widgets import (
    GlassButton, GlassCalendar, GlassCheckBox, GlassComboBox, GlassDialog,
    GlassLineEdit, GlassPanel, GlassProgressBar, GlassRadioButton, GlassSlider,
    GlassSpinner, GlassStepper, GlassSwitch, GlassTable, GlassTabs, GlassTextEdit,
)


def label(text, size=None, bold=False, wrap=False):
    item = QLabel(text)
    item.setTextInteractionFlags(Qt.TextInteractionFlag.NoTextInteraction)
    item.setWordWrap(wrap)
    font = QFont(item.font())
    if size:
        font.setPointSizeF(size)
    if bold:
        font.setWeight(QFont.Weight.DemiBold)
    item.setFont(font)
    return item


def row(*items, stretch=False):
    layout = QHBoxLayout()
    layout.setSpacing(10)
    for item in items:
        layout.addWidget(item)
    if stretch:
        layout.addStretch(1)
    return layout


class DropArea(GlassPanel):
    def __init__(self):
        super().__init__(veil=True)
        self.setAcceptDrops(True)
        self.selected_paths = []
        body = QVBoxLayout(self)
        body.setContentsMargins(18, 18, 18, 18)
        self.message = label("拖放本地文件，或点击选择", wrap=True)
        self.detail = label("保留真实文件路径，不编码进页面。", size=9, wrap=True)
        pick = GlassButton("选择文件…")
        pick.clicked.connect(self._pick)
        body.addWidget(self.message)
        body.addWidget(self.detail)
        body.addWidget(pick)

    def _pick(self):
        paths, _ = QFileDialog.getOpenFileNames(self, "选择本地文件")
        if paths:
            self._set_files(paths)

    def _set_files(self, paths):
        self.selected_paths = paths
        self.message.setText(f"已选择 {len(paths)} 个本地文件")
        self.detail.setText("\n".join(str(Path(p)) for p in paths[:4]))

    def dragEnterEvent(self, event):
        if event.mimeData().hasUrls() and any(u.isLocalFile() for u in event.mimeData().urls()):
            event.acceptProposedAction()

    def dropEvent(self, event):
        paths = [u.toLocalFile() for u in event.mimeData().urls() if u.isLocalFile()]
        if paths:
            self._set_files(paths)
            event.acceptProposedAction()


class Chart(QWidget):
    """Native QPainter vector chart whose values match the editable table."""

    def __init__(self, values):
        super().__init__()
        self.values = values
        self.setMinimumHeight(110)
        self.setAccessibleName("记录折线图")

    def paintEvent(self, event):
        painter = QPainter(self)
        painter.setRenderHint(QPainter.RenderHint.Antialiasing)
        rect = QRectF(self.rect()).adjusted(12, 12, -12, -12)
        ink = QColor(self.palette().windowText().color())
        faint = QColor(ink)
        faint.setAlphaF(.12)
        painter.setPen(QPen(faint, 1))
        for fraction in (.25, .5, .75):
            y = rect.y()+rect.height()*fraction
            painter.drawLine(QPoint(round(rect.x()), round(y)), QPoint(round(rect.right()), round(y)))
        if len(self.values) < 2:
            return
        minimum, maximum = min(self.values)-5, max(self.values)+5
        path = QPainterPath()
        for i, value in enumerate(self.values):
            x = rect.x()+rect.width()*i/(len(self.values)-1)
            y = rect.bottom()-rect.height()*(value-minimum)/max(1, maximum-minimum)
            path.moveTo(x, y) if i == 0 else path.lineTo(x, y)
        painter.setPen(QPen(ink, 2, Qt.PenStyle.SolidLine, Qt.PenCapStyle.RoundCap, Qt.PenJoinStyle.RoundJoin))
        painter.drawPath(path)


class MovablePanel(GlassPanel):
    def __init__(self, title, parent):
        super().__init__(parent, material="clear")
        self.resize(210, 120)
        self.offset = None
        body = QVBoxLayout(self)
        body.setContentsMargins(20, 15, 20, 15)
        heading = label(title, 14, bold=True)
        heading.setAttribute(Qt.WidgetAttribute.WA_TransparentForMouseEvents)
        sub = label("拖动面板，观察真实背景折射", 9, wrap=True)
        sub.setAttribute(Qt.WidgetAttribute.WA_TransparentForMouseEvents)
        body.addWidget(heading)
        body.addWidget(sub)
        self.setCursor(Qt.CursorShape.OpenHandCursor)

    def mousePressEvent(self, event):
        if event.button() == Qt.MouseButton.LeftButton:
            self.offset = event.position().toPoint()
            self.raise_()
            self.setCursor(Qt.CursorShape.ClosedHandCursor)
            event.accept()

    def mouseMoveEvent(self, event):
        if self.offset is not None:
            position = self.mapToParent(event.position().toPoint())-self.offset
            position.setX(max(0, min(position.x(), self.parentWidget().width()-self.width())))
            position.setY(max(0, min(position.y(), self.parentWidget().height()-self.height())))
            self.move(position)
            if self._glass_scene:
                self._glass_scene.invalidate()

    def mouseReleaseEvent(self, event):
        self.offset = None
        self.setCursor(Qt.CursorShape.OpenHandCursor)


class Gallery(GlassScene):
    def __init__(self, *, stress=0):
        super().__init__()
        self.setWindowTitle("Prism · 原生 PyQt 液态玻璃")
        self.resize(1100, 900)
        self.setMinimumSize(760, 600)
        self.status = label("就绪", 9)
        self._records = [62, 67, 64, 73, 71, 79, 75, 82]
        outer = QVBoxLayout(self)
        outer.setContentsMargins(26, 24, 26, 18)
        outer.setSpacing(15)
        title = label("PRISM / NATIVE", 23, True)
        outer.addWidget(title)
        outer.addWidget(label("原生控件 · 真实折射 · 柔化透射 · 按压回弹", 10))
        choices = GlassComboBox(["纯白", "极光", "花园", "折射网格", "暮色"])
        choices.setFixedWidth(135)
        scene_names = ["paper", "aurora", "garden", "grid", "dusk"]
        choices.currentIndexChanged.connect(lambda index: self.set_scene(scene_names[index]))
        def sync_scene_name(name):
            if name in scene_names:
                with QSignalBlocker(choices):
                    choices.setCurrentIndex(scene_names.index(name))
        self.sceneChanged.connect(sync_scene_name)
        custom = GlassButton("背景图片…")
        custom.clicked.connect(self._background)
        reduced = GlassSwitch("减少动态")
        reduced.toggled.connect(self.set_reduced_motion)
        diagnosis = GlassButton("渲染状态")
        diagnosis.clicked.connect(self._diagnose)
        outer.addLayout(row(choices, custom, reduced, diagnosis, stretch=True))
        scroll = QScrollArea()
        scroll.setWidgetResizable(True)
        scroll.setFrameShape(QFrame.Shape.NoFrame)
        scroll.setStyleSheet("QScrollArea {background: transparent; border: none;} QScrollBar:vertical {background: transparent; width: 10px;} QScrollBar::handle:vertical {background: rgba(120,135,150,80); border-radius: 4px; min-height: 28px;} QScrollBar::add-line:vertical,QScrollBar::sub-line:vertical {height:0px;} QScrollBar::add-page:vertical,QScrollBar::sub-page:vertical {background:transparent;}")
        scroll.viewport().setAutoFillBackground(False)
        self.content = QWidget()
        self.content.setAutoFillBackground(False)
        self.grid = QGridLayout(self.content)
        self.grid.setContentsMargins(0, 0, 4, 0)
        self.grid.setSpacing(16)
        scroll.setWidget(self.content)
        # setWidget() explicitly enables autoFillBackground on its argument.
        # Turn it off after parenting so the GPU canvas remains visible.
        self.content.setAutoFillBackground(False)
        self.content.setAttribute(Qt.WidgetAttribute.WA_TranslucentBackground, True)
        scroll.viewport().setAutoFillBackground(False)
        scroll.viewport().setAttribute(Qt.WidgetAttribute.WA_TranslucentBackground, True)
        self.sceneChanged.connect(lambda _: scroll.setPalette(self.palette()))
        outer.addWidget(scroll, 1)
        scroll.verticalScrollBar().valueChanged.connect(lambda _: self.invalidate())
        scroll.horizontalScrollBar().valueChanged.connect(lambda _: self.invalidate())
        self._panel_count = 0
        self._buttons()
        self._selection()
        self._fields()
        self._adjustment()
        self._navigation()
        self._feedback()
        self._search()
        self._lists()
        self._data()
        self._calendar()
        self._cards()
        self._files()
        self._dialogs()
        self._account()
        self._application_states()
        self._record()
        self._spatial()
        if stress:
            self._stress(stress)
        outer.addWidget(self.status)
        self.errorOccurred.connect(lambda text: self.status.setText("光学渲染错误："+text))
        self.ready.connect(lambda: self.status.setText("原生 GPU 光学层已就绪 · Tab 导航，Space / Enter 激活"))

    def _panel(self, title):
        panel = GlassPanel(veil=True)
        body = QVBoxLayout(panel)
        body.setContentsMargins(21, 18, 21, 20)
        body.setSpacing(12)
        body.addWidget(label(f"{self._panel_count+1:02d}  {title}", 12, True))
        self.grid.addWidget(panel, self._panel_count//2, self._panel_count%2)
        self._panel_count += 1
        return panel, body

    def _say(self, text):
        self.status.setText(text)

    def _buttons(self):
        _, body = self._panel("按钮 / Buttons")
        save = GlassButton("保存设置")
        save.clicked.connect(lambda: self._say("设置已保存（演示状态保存在当前进程）"))
        favorite = GlassButton("收藏")
        favorite.setCheckable(True)
        favorite.toggled.connect(lambda value: favorite.setText("已收藏" if value else "收藏"))
        body.addLayout(row(save, favorite))
        disabled = GlassButton("暂不可用")
        disabled.setEnabled(False)
        body.addLayout(row(disabled, GlassButton("＋", icon_only=True), stretch=True))
        body.addWidget(label("支持原生 clicked / toggled、默认按钮、快捷键与禁用状态。", 9, wrap=True))

    def _selection(self):
        panel, body = self._panel("选择 / Selection")
        tabs = GlassTabs(["日", "周", "月"])
        tabs.currentChanged.connect(lambda index: self._say(f"时间范围：{['日', '周', '月'][index]}"))
        body.addWidget(tabs)
        sync = GlassSwitch("即时同步")
        sync.setChecked(True)
        body.addWidget(sync)
        check = GlassCheckBox("保留离线副本")
        check.setChecked(True)
        partial = GlassCheckBox("部分选中")
        partial.setTristate(True)
        partial.setCheckState(Qt.CheckState.PartiallyChecked)
        body.addLayout(row(check, partial))
        self.radio_group = QButtonGroup(panel)
        choices = [GlassRadioButton(name) for name in ("自动", "手动")]
        for radio in choices:
            self.radio_group.addButton(radio)
        choices[0].setChecked(True)
        body.addLayout(row(*choices, stretch=True))

    def _fields(self):
        _, body = self._panel("输入 / Fields")
        name = GlassLineEdit()
        name.setPlaceholderText("输入名称，支持中文输入法")
        password = GlassLineEdit()
        password.setEchoMode(GlassLineEdit.EchoMode.Password)
        password.setPlaceholderText("密码")
        body.addWidget(name)
        body.addWidget(password)
        body.addWidget(GlassComboBox(["自动选择", "本地数据", "远程数据"]))
        notes = GlassTextEdit()
        notes.setPlaceholderText("可选择、复制和编辑的原生文本…")
        notes.setMaximumHeight(105)
        body.addWidget(notes)

    def _adjustment(self):
        _, body = self._panel("调整 / Adjustment")
        amount = label("音量 64%")
        slider = GlassSlider()
        slider.setValue(64)
        slider.valueChanged.connect(lambda v: amount.setText(f"音量 {v}%"))
        body.addWidget(amount)
        body.addWidget(slider)
        body.addWidget(label("粗糙度：改变真实场景采样的柔化程度", 9, wrap=True))
        roughness = GlassSlider()
        roughness.setRange(0, 70)
        roughness.setValue(round(self.options["roughness"] * 100))
        roughness.valueChanged.connect(lambda v: self.set_material(roughness=v/100))
        body.addWidget(roughness)
        stepper = GlassStepper()
        stepper.setRange(1, 50)
        stepper.setValue(3)
        body.addLayout(row(label("份数"), stepper))

    def _navigation(self):
        _, body = self._panel("导航 / Navigation")
        tabs = GlassTabs(["总览", "资料", "设置"])
        output = label("当前页面：总览", wrap=True)
        tabs.currentChanged.connect(lambda i: output.setText(f"当前页面：{tabs.tabText(i)}"))
        body.addWidget(tabs)
        body.addWidget(output)
        back, forward = GlassButton("← 返回"), GlassButton("前进 →")
        back.clicked.connect(lambda: tabs.setCurrentIndex(max(0, tabs.currentIndex()-1)))
        forward.clicked.connect(lambda: tabs.setCurrentIndex(min(tabs.count()-1, tabs.currentIndex()+1)))
        body.addLayout(row(back, forward))

    def _feedback(self):
        _, body = self._panel("进度与加载 / Feedback")
        progress = GlassProgressBar()
        progress.setValue(42)
        body.addWidget(progress)
        slider = GlassSlider()
        slider.setValue(42)
        slider.valueChanged.connect(progress.setValue)
        body.addWidget(slider)
        spinner = GlassSpinner()
        toggle = GlassButton("暂停加载")
        toggle.clicked.connect(lambda: (spinner.setRunning(not spinner.isRunning()), toggle.setText("暂停加载" if spinner.isRunning() else "继续加载")))
        body.addLayout(row(spinner, toggle, stretch=True))
        body.addWidget(label("加载动画离开可见区后停止提交；静态页面按需绘制。", 9, wrap=True))

    def _search(self):
        _, body = self._panel("搜索 / Search")
        search = GlassLineEdit()
        search.setPlaceholderText("搜索控件，例如 button / 按钮")
        results = label("输入名称以筛选：Button · Switch · Slider · Dialog", wrap=True)
        names = ["Button / 按钮", "Switch / 开关", "Slider / 滑块", "Dialog / 对话框", "Calendar / 日历", "Table / 表格"]
        search.textChanged.connect(lambda text: results.setText("\n".join(n for n in names if text.casefold() in n.casefold()) or "没有匹配结果"))
        body.addWidget(search)
        body.addWidget(results)
        body.addStretch(1)

    def _lists(self):
        _, body = self._panel("列表 / Lists")
        for name in ("项目资料", "离线文件", "最近记录"):
            button = GlassButton(name+"   ›")
            button.clicked.connect(lambda _, n=name: self._say("已选择："+n))
            body.addWidget(button)
        expanded = GlassCheckBox("显示详细信息")
        detail = label("列表操作通过 Qt 信号连接到业务逻辑；无需网页消息桥。", 9, wrap=True)
        detail.hide()
        expanded.toggled.connect(detail.setVisible)
        body.addWidget(expanded)
        body.addWidget(detail)

    def _data(self):
        _, body = self._panel("数据表 / Data")
        table = GlassTable(4, 3)
        table.setHorizontalHeaderLabels(["名称", "状态", "数量"])
        for r, values in enumerate([("站点 A", "已同步", "12"), ("站点 B", "本地", "8"), ("站点 C", "待上传", "6"), ("站点 D", "已同步", "21")]):
            for c, value in enumerate(values):
                table.setItem(r, c, QTableWidgetItem(value))
        table.horizontalHeader().setSectionResizeMode(QHeaderView.ResizeMode.Stretch)
        table.setSortingEnabled(True)
        table.setMinimumHeight(180)
        body.addWidget(table)
        body.addWidget(label("点击表头排序，双击单元格编辑，原生键盘选择。", 9, wrap=True))

    def _calendar(self):
        _, body = self._panel("日期 / Calendar")
        calendar = GlassCalendar()
        calendar.setMinimumHeight(240)
        calendar.selectionChanged.connect(lambda: self._say("所选日期："+calendar.selectedDate().toString("yyyy-MM-dd")))
        body.addWidget(calendar)

    def _cards(self):
        _, body = self._panel("卡片 / Cards")
        card = GlassPanel(material="clear")
        layout = QVBoxLayout(card)
        layout.setContentsMargins(20, 18, 20, 18)
        layout.addWidget(label("STAY IN THE MOMENT", 8, True))
        layout.addWidget(label("09:41", 32, True))
        layout.addWidget(label("透过物体的光仍然属于同一个场景。", 9, wrap=True))
        button = GlassButton("查看详情")
        button.clicked.connect(lambda: self._say("卡片内部控件：独立原生按钮与共享光学表面"))
        layout.addWidget(button)
        body.addWidget(card)

    def _files(self):
        _, body = self._panel("文件 / Files")
        body.addWidget(DropArea())

    def _dialogs(self):
        _, body = self._panel("弹窗 / Dialogs")
        confirm = GlassButton("确认操作")
        confirm.clicked.connect(lambda: self._say("已确认" if GlassDialog.confirm(self, "保存更改", "是否保存当前设置？Enter 确认，Escape 取消。") else "已取消"))
        prompt = GlassButton("输入名称")
        prompt.clicked.connect(self._prompt)
        alert = GlassButton("提示信息")
        alert.clicked.connect(self._alert)
        body.addLayout(row(confirm, prompt))
        body.addWidget(alert)
        body.addWidget(label("保留系统窗口控制、原生模态关系与 accept / reject 信号。", 9, wrap=True))

    def _prompt(self):
        text, accepted = GlassDialog.prompt(self, "新建空间", "请输入空间名称：", "新项目")
        if accepted:
            self._say("已创建演示空间："+text)

    def _alert(self):
        dialog = GlassDialog("处理完成", "这是原生 QDialog，按钮和输入焦点由 Qt 管理。", self, confirm=False)
        try:
            dialog.exec()
        finally:
            dialog.deleteLater()

    def _account(self):
        _, body = self._panel("账户表单 / Account")
        email = GlassLineEdit()
        email.setPlaceholderText("邮箱")
        password = GlassLineEdit()
        password.setPlaceholderText("密码（演示，不上传）")
        password.setEchoMode(GlassLineEdit.EchoMode.Password)
        result = label("仅演示本地表单验证。", 9, wrap=True)
        sign_in = GlassButton("登录演示")
        def validate():
            if "@" not in email.text() or "." not in email.text().split("@")[-1]:
                result.setText("请输入有效邮箱。")
                email.setFocus()
            elif len(password.text()) < 6:
                result.setText("演示密码至少需要 6 个字符。")
                password.setFocus()
            else:
                result.setText("表单验证通过；没有发送任何网络请求。")
                password.clear()
        sign_in.clicked.connect(validate)
        password.returnPressed.connect(validate)
        body.addWidget(email)
        body.addWidget(password)
        body.addWidget(sign_in)
        body.addWidget(result)

    def _application_states(self):
        _, body = self._panel("应用状态 / Application states")
        state = GlassComboBox(["准备就绪", "没有数据", "处理中", "发生错误"])
        message = label("可以开始操作。", wrap=True)
        spinner = GlassSpinner(running=False)
        spinner.hide()
        def change(index):
            message.setText(["可以开始操作。", "尚无记录，点击下方按钮创建。", "正在处理本地演示任务…", "演示错误：可重试，不影响其他控件。"][index])
            spinner.setVisible(index == 2)
            spinner.setRunning(index == 2)
        state.currentIndexChanged.connect(change)
        reset = GlassButton("重置状态")
        reset.clicked.connect(lambda: state.setCurrentIndex(0))
        body.addWidget(state)
        body.addWidget(message)
        body.addLayout(row(spinner, reset, stretch=True))

    def _record(self):
        _, body = self._panel("记录与导出 / Record")
        self.chart = Chart(self._records)
        body.addWidget(self.chart)
        stepper = GlassStepper()
        stepper.setRange(0, 150)
        stepper.setValue(80)
        append = GlassButton("添加")
        def add():
            self._records.append(stepper.value())
            self.chart.update()
            self._say(f"已添加记录，共 {len(self._records)} 条")
        append.clicked.connect(add)
        export = GlassButton("导出 CSV…")
        export.clicked.connect(self._export)
        body.addLayout(row(stepper, append, export))

    def _spatial(self):
        _, body = self._panel("空间面板 / Spatial layers")
        stage = QWidget()
        stage.setMinimumHeight(245)
        first = MovablePanel("浮动面板", stage)
        first.move(10, 15)
        second = MovablePanel("前景玻璃", stage)
        second.move(125, 110)
        body.addWidget(stage)
        body.addWidget(label("可拖动的原生重叠面板；此示例展示二维光学合成。", 9, wrap=True))

    def _stress(self, count):
        _, body = self._panel(f"大量控件 / {count} native buttons")
        grid = QGridLayout()
        for index in range(count):
            button = GlassButton(f"{index+1:04d}")
            button.clicked.connect(lambda _, n=index: self._say(f"点击原生控件 {n+1}"))
            grid.addWidget(button, index//4, index%4)
        body.addLayout(grid)

    def _background(self):
        path, _ = QFileDialog.getOpenFileName(self, "选择背景图片", "", "Images (*.png *.jpg *.jpeg *.webp *.bmp)")
        if path:
            try:
                self.set_background(path)
                self._say("背景："+Path(path).name)
            except (ValueError, OSError) as exc:
                self._say("无法加载图片："+str(exc))

    def _diagnose(self):
        self._say(json.dumps(self.stats(), ensure_ascii=False, default=str))

    def _export(self):
        path, _ = QFileDialog.getSaveFileName(self, "导出记录", "prism-records.csv", "CSV (*.csv)")
        if path:
            try:
                with open(path, "w", newline="", encoding="utf-8-sig") as stream:
                    writer = csv.writer(stream)
                    writer.writerow(["index", "value"])
                    writer.writerows(enumerate(self._records, 1))
                self._say("已保存："+path)
            except OSError as exc:
                self._say("保存失败："+str(exc))


def main(argv=None):
    parser = argparse.ArgumentParser(description="Prism native PyQt6 widget gallery")
    parser.add_argument("--scene", default="paper", choices=["paper", "aurora", "garden", "grid", "dusk"])
    parser.add_argument("--stress", type=int, default=0, help="Append this many native buttons for scroll/culling inspection")
    parser.add_argument("--screenshot", type=Path, help="Save the actual native window and exit after rendering")
    parser.add_argument("--quit-after", type=float, default=0, help="Exit after N seconds (smoke tests)")
    args = parser.parse_args(argv)
    ensure_surface_format()
    app = QApplication.instance() or QApplication(sys.argv[:1])
    font = app.font()
    font.setPointSize(11)
    app.setFont(font)
    window = Gallery(stress=max(0, args.stress))
    window.set_scene(args.scene)
    window.show()
    if args.screenshot:
        def capture():
            state = window.stats()
            if not state.get("supported"):
                print(json.dumps(state, ensure_ascii=False, default=str), file=sys.stderr)
                app.exit(2)
                return
            args.screenshot.parent.mkdir(parents=True, exist_ok=True)
            if not window.grab().save(str(args.screenshot)):
                print("Failed to save native screenshot", file=sys.stderr)
                app.exit(2)
            else:
                print(json.dumps(window.stats(), ensure_ascii=False, default=str))
                app.quit()
        QTimer.singleShot(2500, capture)
    elif args.quit_after:
        QTimer.singleShot(round(max(.1, args.quit_after)*1000), app.quit)
    return app.exec()


if __name__ == "__main__":
    raise SystemExit(main())
