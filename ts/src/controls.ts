import type { ControlConfig, HostEventDetail, MaterialConfig } from "./types.ts";

export const DEFAULT_MATERIAL: MaterialConfig = {
  refraction: 1.2,
  dispersion: 0.82,
  roughness: 0.09,
  depth: 1.1,
  quality: "auto",
};

interface BrowserPrismControls {
  create(kind: string, config: Omit<ControlConfig, "kind">): HTMLElement;
}

export function createGlassControl(config: ControlConfig): HTMLElement {
  const api = (globalThis as { PrismControls?: BrowserPrismControls }).PrismControls;
  if (!api) {
    throw new Error("PrismControls global is not loaded (include web/controls.js or web/prism.html)");
  }
  const { kind, ...rest } = config;
  return api.create(kind, rest);
}

export function onPrismHostEvent(
  handler: (detail: HostEventDetail) => void,
  target: EventTarget = globalThis
): () => void {
  const listener = (ev: Event) => {
    const custom = ev as CustomEvent<HostEventDetail>;
    if (custom.detail) handler(custom.detail);
  };
  target.addEventListener("prism-host", listener);
  return () => target.removeEventListener("prism-host", listener);
}
