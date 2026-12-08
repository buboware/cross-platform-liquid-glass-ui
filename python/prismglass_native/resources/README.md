# Shared Optical Resources

This folder holds the single source of truth for PrismGlass shaders, surface presets, and uniform layout across C, Python, and Web.

## Contents

- `shaders/prism.vert`, `shaders/prism.frag` — Core OpenGL / GLES liquid glass shader pair (refraction, chromatic dispersion, Fresnel reflection, inner scattering).
- `shaders/prism.metal` — Metal shader baseline. Note that `swift/Sources/PrismGlass/Resources/prism.metal` carries additional Apple host optimizations.
- `shaders/copy.vert`, `shaders/copy.frag`, `shaders/background.*` — Fullscreen blit and backdrop pass shaders.
- `materials.json` — Global optical defaults (`refraction`, `dispersion`, `roughness`, `depth`).
- `profiles.json` — Per-widget surface presets (`button`, `panel`, `veil`, `field`, `slider`, `switch`, etc.).
- `uniform_layout.json` — Fixed 44-slot uniform ABI shared across backends.
- `contract.json` — Spring motion constants and timing contract.
- `assets/` — Built-in sample backdrop images (`garden.png`, `garden.webp`).

If you edit any file in `shared/`, regenerate the embedded C header with:

```sh
python3 ../c/tools/generate_resources.py
```
