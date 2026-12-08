# PrismGlass C11 + OpenGL

Standalone native C11 control tree, spring physics, and OpenGL 3.2 compositor (`libprismglass`). Self-contained with zero runtime dependency on Qt, Python, or SDL.

Shaders, uniform defaults, and material profiles are already baked into `generated/prism_resources.h`, so building the library only needs a C11 compiler, `make` (or CMake), and `libm`.

## Build and test

```sh
make
make test
```

Build outputs in `build/`:

- `libprismglass.a` / `libprismglass.so` (`.dylib` on macOS)
- `libsg_glass_adapter.a` (static host adapter example)
- `test_core`, `test_edges`

Or with CMake:

```sh
cmake -B build
cmake --build build
ctest --test-dir build --output-on-failure
```

## SDL2 desktop demo

If SDL2 development headers are installed (`sdl2-config` on PATH, or pass `SDL_CFLAGS`/`SDL_LIBS`):

```sh
make demo
./build/prism_demo
```

Optional flags:

```sh
./build/prism_demo --background path/to/image.bmp
./build/prism_demo --screenshot out.bmp --frames 8
```

## Basic API usage

```c
#include "prismglass.h"

pg_scene *scene = pg_scene_create(NULL);
pg_scene_resize(scene, 800, 600);

pg_control_desc btn = {
    .kind = PG_BUTTON,
    .rect = {24, 24, 140, 40},
    .label = "Save",
};
pg_id id = pg_control_create(scene, &btn);

/* Feed pointer/keyboard events via pg_scene_event(), advance spring state via pg_scene_update(),
   and render with pg_gl_render() inside your active OpenGL 3.2 context. */
```

See `include/prismglass.h` for the full control types (`PG_BUTTON`, `PG_SWITCH`, `PG_CHECKBOX`, `PG_SLIDER`, `PG_FIELD`, `PG_PANEL`, `PG_PROGRESS`, `PG_SPINNER`, etc.) and `examples/sg_host_adapter.c` for integrating into an existing host window.
