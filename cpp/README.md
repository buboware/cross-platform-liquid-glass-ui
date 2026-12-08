# PrismGlass C++17

Header-only C++17 RAII wrapper (`include/prismglass.hpp`) over the C11 `libprismglass` library.

## Build and test

From the repository root with CMake:

```sh
cmake -B build
cmake --build build
ctest --test-dir build --output-on-failure
```

Or with Make:

```sh
cd cpp
make test
```

## Usage

```cpp
#include "prismglass.hpp"

int main() {
    pg::Scene scene;
    scene.resize(800, 600);
    scene.set_appearance(true);

    auto panel = scene.panel({24, 24, 360, 220}, "Controls");
    auto btn = scene.button({20, 40, 140, 40}, "Save", panel.id());
    auto slider = scene.slider({20, 100, 260, 36}, "Blur", 64.0f, 0.0f, 100.0f, panel.id());

    scene.on_action_cb([](pg_id id, pg_action act) {
        // handle PG_ACTIVATED / PG_CHANGED
    });
}
```
