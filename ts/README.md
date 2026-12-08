# PrismGlass TypeScript

Typed TypeScript bindings for PrismGlass spring physics, material defaults, and Web DOM control creation.

## Test

```sh
cd ts
node --test test/dynamics.test.ts
```

## Usage

```ts
import { createGlassControl, onPrismHostEvent, stepSpring } from "./src/index.ts";

const saveBtn = createGlassControl({ kind: "button", key: "save", label: "Save" });
const unlisten = onPrismHostEvent((ev) => {
  console.log(ev.type, ev.key, ev.value);
});

const next = stepSpring(0, 0, 1, 1 / 60);
```
