# PrismGlass Java (FFM)

Java 22+ Foreign Function & Memory (FFM) binding over `libprismglass`. No JNI C glue is required.

## Build and test

```sh
cd java
make test
```

## Usage

```java
import dev.prismglass.PrismNative;
import dev.prismglass.PrismScene;

try (PrismScene scene = new PrismScene()) {
    scene.resize(800, 600);
    scene.setAppearance(true, false, PrismNative.QUALITY_BALANCED);

    long panel = scene.createPanel(24, 24, 360, 220, "Controls", false);
    long btn = scene.createButton(panel, 20, 40, 140, 40, "Save");
    long slider = scene.createSlider(panel, 20, 100, 260, 36, "Blur", 64f, 0f, 100f);

    scene.dispatchPointer(PrismNative.EVENT_POINTER_DOWN, 90, 84, 1);
    scene.update(1.0 / 60.0);
}
```

Pass `--enable-native-access=ALL-UNNAMED` when running on JDK 22–25, and optionally `-Dprismglass.lib=/path/to/libprismglass.dylib`.
