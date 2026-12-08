# PrismGlass TypeScript

Typed TypeScript bindings for PrismGlass spring physics, material defaults, and Web DOM control creation.

## Install

```sh
npm install prismglass
```

The package ships ES modules and TypeScript declarations, with no runtime dependencies.

[Interactive demo](https://buboware.github.io/cross-platform-liquid-glass-ui/) · [Control gallery](https://github.com/buboware/cross-platform-liquid-glass-ui#preview)

## Test

```sh
cd ts
node --test test/dynamics.test.ts
```

## Usage

DOM helpers require the Web runtime (`web/controls.js` or `web/prism.html`) to be loaded. The spring functions work independently.

```ts
import { createGlassControl, onPrismHostEvent, stepSpring } from "prismglass";

const saveBtn = createGlassControl({ kind: "button", key: "save", label: "Save" });
const unlisten = onPrismHostEvent((ev) => {
  console.log(ev.type, ev.key, ev.value);
});

const next = stepSpring(0, 0, 1, 1 / 60);
```
