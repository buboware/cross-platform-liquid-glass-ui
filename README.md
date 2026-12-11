<div align="center">

# Cross-Platform Liquid Glass UI

Native liquid-glass UI implementations for **C11**, **C++17**, **Python (PyQt6)**, **Swift (AppKit / UIKit / SwiftUI)**, **Java (FFM)**, **TypeScript**, and **Web**.

[![npm](https://img.shields.io/npm/v/prismglass.svg)](https://www.npmjs.com/package/prismglass)
[![PyPI](https://img.shields.io/pypi/v/prismglass-native.svg)](https://pypi.org/project/prismglass-native/)
[![License](https://img.shields.io/badge/license-MIT%20with%20Attribution-blue.svg)](LICENSE)
[![C11](https://img.shields.io/badge/C-C11%20%2B%20OpenGL%203.2-555555.svg)](c/)
[![C++17](https://img.shields.io/badge/C%2B%2B-C%2B%2B17%20Header--Only-00599C.svg)](cpp/)
[![Python](https://img.shields.io/badge/Python-3.10%2B%20%2F%20PyQt6-3776ab.svg)](python/)
[![Swift](https://img.shields.io/badge/Swift-5.9%20%2F%20Metal-f05138.svg)](swift/)
[![Java](https://img.shields.io/badge/Java-22%2B%20FFM-ed8b00.svg)](java/)
[![TypeScript](https://img.shields.io/badge/TypeScript-ESM%20%2B%20WebGL2-3178c6.svg)](ts/)

[Live Demo](https://buboware.github.io/cross-platform-liquid-glass-ui/) · [Fast Demo](https://buboware.github.io/cross-platform-liquid-glass-ui/fast.html) · [npm](https://www.npmjs.com/package/prismglass) · [PyPI](https://pypi.org/project/prismglass-native/) · [Preview](#preview) · [Bindings](#bindings) · [Controls](#controls) · [Quick Start](#quick-start) · [Architecture](#architecture) · [Limitations](#limitations) · [License](#license)

</div>

---

## Preview

<p align="center">
  <img src="docs/motion-demo.gif" alt="Liquid glass controls on a garden backdrop, with slow tab dragging, toggle and button interactions" width="100%">
</p>

Drag a selection, hold a button, or slide a thumb. The glass stretches under your pointer, bends the backdrop, and settles on release.

| Drag to select | Press and release |
|:---:|:---:|
| ![Segmented selection lens expanding during a drag and settling into the next tab](docs/segmented-drag.gif) | ![Glass button press and favorite button spring response](docs/button-press.gif) |
| The selection lens lifts and widens as it moves. | Buttons compress on press, then spring back. |

| Slide to adjust | Toggle a switch |
|:---:|:---:|
| ![Refractive glass slider thumb following a slow drag](docs/slider-drag.gif) | ![Glass switch knob stretching and settling between on and off](docs/switch-toggle.gif) |
| The thumb refracts the image beneath it. | A soft track, a clear lens, and a short return. |

These recordings use the Web implementation on the garden backdrop, with slow motion enabled to show the deformation. [Try the controls live →](https://buboware.github.io/cross-platform-liquid-glass-ui/)

## Overview

Each language target provides a native implementation backed by the platform's own GPU pipeline and control layer—rendering shared GLSL/Metal optical shaders, uniform layouts, and analytical spring equations from [`shared/`](shared/), while keeping text editing, IME, focus, and accessibility on native controls (`NSControl`, `UIControl`, `QWidget`, `pg_scene`, DOM).

All controls inside a window share one GPU compositor and pre-filtered backdrop pass. When springs settle and spinners pause, optical redraws stop.

## Bindings

| Language | Graphics / Core | Integration | Docs |
|---|---|---|---|
| **C11** | OpenGL 3.2 Core + `pg_scene` | Root `CMakeLists.txt` or `cd c && make` | [`c/`](c/README.md) |
| **C++17** | Header-only RAII over `libprismglass` | Include `cpp/include/prismglass.hpp` or CMake | [`cpp/`](cpp/README.md) |
| **Python 3.10+** | PyQt6 widgets + OpenGL 3.2 Core | `pip install prismglass-native` | [`python/`](python/README.md) |
| **Swift 5.9+** | Metal (`MTKView`) + AppKit / UIKit / SwiftUI | Add repo URL in Xcode SPM (`Package.swift`) | [`swift/`](swift/README.md) |
| **Java 22+** | Project Panama FFM over `libprismglass` | `cd java && make test` (no JNI glue) | [`java/`](java/README.md) |
| **TypeScript** | Strict types + shared spring math | `npm install prismglass` (zero dependencies) | [`ts/`](ts/README.md) |
| **Web** | WebGL2 + CSS fallback | Open `web/index.html` or `web/compose.py` | [`web/`](web/README.md) |

## Controls

| Control | C11 / C++ | Python (`prismglass_native`) | Swift (`PrismGlass`) | Web / TS |
|---|---|---|---|---|
| Button | `PG_BUTTON` / `scene.button` | `GlassButton` | `PrismButton` | `.lg-button` |
| Switch / Toggle | `PG_TOGGLE` / `scene.toggle` | `GlassSwitch` | `PrismSwitch` | `.lg-switch` |
| Checkbox & Radio | `PG_CHECKBOX` / `PG_RADIO` | `GlassCheckBox` / `GlassRadioButton` | `PrismCheckbox` / `PrismRadio` | `checkbox` / `radio` |
| Slider | `PG_SLIDER` / `scene.slider` | `GlassSlider` | `PrismSlider` | `.lg-range-wrap` |
| Segmented / Tabs | `PG_SEGMENTED` / `scene.segmented` | `GlassTabs` | `PrismSegmentedControl` | `[role="tablist"]` |
| Text Field & Area | `PG_FIELD` / `scene.field` | `GlassLineEdit` / `GlassTextEdit` | `PrismTextField` / `PrismTextArea` | `.lg-input` / `textarea` |
| Select / ComboBox | `PG_SEGMENTED` | `GlassComboBox` | `PrismComboBox` | `.lg-select` |
| Progress & Spinner | `PG_PROGRESS` / `PG_SPINNER` | `GlassProgressBar` / `GlassSpinner` | `PrismProgress` / `PrismSpinner` | `.lg-progress` / `.lg-spinner` |
| Panel & Dialog | `PG_PANEL` / `scene.panel` | `GlassPanel` / `GlassDialog` | `PrismPanel` / `PrismDialogController` | `.lg-panel` / `dialog` |

## Quick Start

### C11 & C++17 (CMake)

```sh
cmake -B build
cmake --build build
ctest --test-dir build --output-on-failure
```

```cpp
#include "prismglass.hpp"

pg::Scene scene;
scene.resize(800, 600);
auto panel = scene.panel({24, 24, 360, 220}, "Controls");
auto btn = scene.button({20, 40, 140, 40}, "Save", panel.id());
```

### Python (PyQt6)

[Python package on PyPI](https://pypi.org/project/prismglass-native/)

```sh
python3 -m venv .venv && source .venv/bin/activate
pip install prismglass-native
prism-native-demo --scene garden
```

```python
import sys
from PyQt6.QtWidgets import QApplication, QVBoxLayout
from prismglass_native import GlassScene, GlassButton, GlassSlider, ensure_surface_format

ensure_surface_format()
app = QApplication(sys.argv)
scene = GlassScene(scene="garden")
layout = QVBoxLayout(scene)
layout.addWidget(GlassButton("Apply"))
slider = GlassSlider()
slider.setRange(0, 100)
slider.setValue(64)
layout.addWidget(slider)
scene.show()
sys.exit(app.exec())
```

### Swift (macOS / iOS)

Add `https://github.com/buboware/cross-platform-liquid-glass-ui` in Xcode (**File → Add Package Dependencies…**), or run on macOS:

```sh
swift run PrismDemo
```

```swift
import AppKit
import PrismGlass

let scene = try PrismSceneView(frame: NSRect(x: 0, y: 0, width: 720, height: 500), background: .garden)
let button = PrismButton("Save") { print("clicked") }
button.frame = NSRect(x: 24, y: 28, width: 140, height: 40)
scene.contentView.addSubview(button)
```

### Java (22+ FFM)

```sh
cd java && make test
```

```java
try (PrismScene scene = new PrismScene()) {
    scene.resize(800, 600);
    long panel = scene.createPanel(24, 24, 360, 220, "Controls", false);
    long btn = scene.createButton(panel, 20, 40, 140, 40, "Save");
}
```

### Web & TypeScript

[TypeScript package on npm](https://www.npmjs.com/package/prismglass)

```sh
npm install prismglass
```

```ts
import { stepSpring } from "prismglass";

const next = stepSpring(0, 0, 1, 1 / 60);
```

DOM control helpers require the Web runtime. See the [TypeScript docs](ts/README.md).

Open [`web/index.html`](web/index.html) or [`web/prism.html`](web/prism.html) directly in a browser. For tables, forms, and long lists, open [Prism 37 Fast](web/fast.html). It uses precomputed glass maps and live backdrop sampling without runtime ray tracing.

From a source checkout, compose a smaller bundle or run the TypeScript package tests:

```sh
cd ts && node --test test/dynamics.test.ts
cd ../web && python3 compose.py -o my_screen.html buttons selection fields
```

## Architecture

<p align="center">
  <img src="docs/architecture.png" alt="System architecture wireframe: shared optical core and language bindings" width="90%">
</p>

- [`shared/`](shared/) — GLSL / Metal shaders, `materials.json`, `profiles.json`, `uniform_layout.json`, `contract.json` ([docs](shared/README.md))
- [`c/`](c/) — C11 library (`libprismglass`), host adapter example, SDL2 demo, unit & edge tests ([docs](c/README.md))
- [`cpp/`](cpp/) — Header-only C++17 RAII wrapper and CTest suite ([docs](cpp/README.md))
- [`python/`](python/) — PyQt6 package (`prismglass-native`), gallery, examples ([docs](python/README.md))
- [`swift/`](swift/) — Swift Package for macOS 12+ & iOS 15+, AppKit / UIKit / SwiftUI + Metal ([docs](swift/README.md))
- [`java/`](java/) — Java 22+ FFM binding over `libprismglass` ([docs](java/README.md))
- [`ts/`](ts/) — Typed TypeScript spring dynamics & Web control helpers ([docs](ts/README.md))
- [`web/`](web/) — Single-file showcases, modular HTML fragments, host bridge, `compose.py` ([docs](web/README.md))

## Limitations

- Native C/C++/Java/Python require OpenGL 3.2 Core for GPU rendering; Swift requires Metal. Without WebGL2, the Web bundle falls back to CSS `backdrop-filter`.
- System fonts, IME popups, scrollbars, and native dialogs stay OS-specific by design, so cross-platform parity applies to the glass optics and motion rather than pixel-identical typography.
- Background refraction samples the backdrop image or view snapshot passed by your app; it does not capture other OS windows.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

MIT License with Attribution — see [LICENSE](LICENSE) and [NOTICE](NOTICE).

Any public, commercial, or derivative use of this software (in source or binary form) must retain the copyright notice and clearly credit **DENZ Automation (PrismGlass)** as the original source.
