# PrismGlass Python (PyQt6 + OpenGL)

Native PyQt6 widgets backed by a single shared OpenGL 3.2 compositor (`GlassScene`). Inputs, focus, IME, accessibility, and layouts stay native Qt widgets while glass surfaces are composited on the GPU.

Requires Python 3.10+ and desktop OpenGL 3.2 core support.

## Install and run

```sh
python3 -m venv .venv
source .venv/bin/activate
pip install prismglass-native
prism-native-demo
```

On Windows, activate with `.venv\Scripts\activate`.

[Interactive Web demo](https://buboware.github.io/cross-platform-liquid-glass-ui/) · [Control gallery](https://github.com/buboware/cross-platform-liquid-glass-ui#preview)

From a source checkout, use `pip install -e .` to run the examples and diagnostics:

```sh
python3 demo.py --scene garden
python3 examples/layered.py --scene garden
python3 examples/layered.py --background /path/to/image.png
python3 examples/embed.py
python3 diagnose.py --output diagnostics.json --screenshot native.png
```

## Usage

```python
import sys
from PyQt6.QtWidgets import QApplication, QVBoxLayout
from prismglass_native import (
    GlassScene, GlassButton, GlassLineEdit, GlassSlider,
    GlassSwitch, ensure_surface_format,
)

ensure_surface_format()
app = QApplication(sys.argv)

scene = GlassScene(scene="garden")
layout = QVBoxLayout(scene)

btn = GlassButton("Apply")
btn.clicked.connect(lambda: print("clicked"))
layout.addWidget(btn)

slider = GlassSlider()
slider.setRange(0, 100)
slider.setValue(64)
layout.addWidget(slider)

scene.resize(640, 420)
scene.show()
sys.exit(app.exec())
```

See `prismglass_native/widgets.py` for the full list of widgets (`GlassButton`, `GlassSwitch`, `GlassCheckBox`, `GlassRadioButton`, `GlassSlider`, `GlassLineEdit`, `GlassTextEdit`, `GlassComboBox`, `GlassTabs`, `GlassTable`, `GlassCalendar`, `GlassProgressBar`, `GlassSpinner`, `GlassPanel`, `GlassDialog`).
