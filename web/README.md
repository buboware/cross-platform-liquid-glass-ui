# PrismGlass Web

Dependency-free WebGL/CSS liquid glass UI kit. Works as a single-file bundle or composed from modular HTML fragments.

## Files

- `index.html` — Full component showcase with scroll-quality tuning (`balanced` vs `exact` during fast scroll).
- `prism.html` — Full showcase with host bridge (`bridge.js`) and programmatic `window.PrismControls.create(...)` API.
- [`fast.html`](fast.html) — Standalone Prism 37 Fast demo for forms, tables, and long lists. It samples the live backdrop through baked optical maps without runtime ray tracing.
- `shell.html`, `components/` — Minimal shell template and individual component fragments (`buttons`, `selection`, `fields`, `adjustment`, `navigation`, `feedback`, `cards`, `dialogs`, `data`, `lists`, `search`, `calendar`, `files`, `account`, `record`, `spatial`, `application-states`).
- `compose.py` — Build a lightweight single-file HTML page containing only the component groups you want.
- `bridge.js`, `controls.js`, `motion.js` — Standalone scripts for host integration and spring motion.

## Compose a custom page

```sh
python3 compose.py -o my_screen.html buttons selection fields
```

You can also pass your own HTML fragment:

```sh
python3 compose.py -o my_screen.html buttons --markup app_body.html
```

## Programmatic controls (`prism.html` / `controls.js`)

```js
const btn = PrismControls.create('button', { key: 'save', label: 'Save' });
const toggle = PrismControls.create('switch', { key: 'dark', label: 'Dark mode', value: true });
const slider = PrismControls.create('slider', { key: 'blur', label: 'Intensity', min: 0, max: 100, value: 65 });
```

## Notes

- When WebGL is unavailable, surfaces degrade cleanly to CSS `backdrop-filter` translucency.
- Animations pause automatically when springs settle or `reducedMotion` is enabled.
