# PrismGlass Swift (macOS / iOS)

Native AppKit, UIKit, and SwiftUI controls backed by a shared `MTKView` Metal compositor (`Sources/PrismGlass/Resources/prism.metal`).

Targets macOS 12+ and iOS 15+ (Swift 5.9+).

## Build and run

Add `swift/` as a local Swift Package in Xcode and link the `PrismGlass` library target, or run from terminal on macOS:

```sh
swift run PrismDemo
```

Build, compile Metal shaders, and run tests:

```sh
bash scripts/check_apple.sh --smoke
```

## AppKit example

```swift
import AppKit
import PrismGlass

let scene = try PrismSceneView(
    frame: NSRect(x: 0, y: 0, width: 720, height: 500),
    background: .garden
)

let button = PrismButton("Save") {
    print("saved")
}
button.frame = NSRect(x: 24, y: 28, width: 140, height: 40)
scene.contentView.addSubview(button)

let slider = PrismSlider(value: 64, label: "Opacity")
slider.frame = NSRect(x: 24, y: 100, width: 300, height: 36)
slider.onChange = { print($0) }
scene.contentView.addSubview(slider)

window.contentView = scene
```

## SwiftUI wrapper

```swift
let scene = try PrismSceneView(background: .aurora)
let view = PrismNativeView(scene)
```

## Custom background

```swift
scene.setBackdrop(cgImage, dark: false)
```

Resources (`prism.metal`, `materials.json`, `uniform_layout.json`, `garden.png`) are bundled inside `Sources/PrismGlass/Resources/` so this folder builds standalone.
