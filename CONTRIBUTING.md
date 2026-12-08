# Contributing

Contributions, bug reports, and platform bindings are welcome.

## Development setup

- **C11**: `make c-test` (or `cmake -B build && cmake --build build && ctest --test-dir build`)
- **Python**: `cd python && python3 -m pip install -e . && python3 -m unittest discover tests`
- **Swift**: `swift test` (macOS 12+ with Xcode / Command Line Tools)
- **Web**: open `web/index.html` in a browser or run `python3 web/compose.py -o web/out.html buttons`

## Editing shared shaders or profiles

The canonical GLSL shaders, uniform layout, and material presets live in `shared/`.
After changing anything in `shared/`, regenerate the embedded C header before committing:

```sh
python3 c/tools/generate_resources.py
```

Keep platform-native input, IME, and accessibility intact when adding or modifying controls.
