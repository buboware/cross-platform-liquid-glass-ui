export type ControlKind =
  | "button"
  | "switch"
  | "checkbox"
  | "radio"
  | "slider"
  | "tabs"
  | "text"
  | "textarea"
  | "select"
  | "progress"
  | "spinner";

export type SceneBackground = "paper" | "aurora" | "garden" | "grid" | "dusk" | "custom";
export type RenderQuality = "auto" | "high" | "eco";

export interface MaterialConfig {
  refraction: number;
  dispersion: number;
  roughness: number;
  depth: number;
  quality?: RenderQuality;
}

export interface ControlConfig {
  kind: ControlKind;
  key?: string;
  label?: string;
  value?: string | number | boolean | null;
  options?: string[];
  min?: number;
  max?: number;
  step?: number;
  disabled?: boolean;
}

export interface HostEventDetail {
  type: string;
  component: string;
  key: string;
  value: string | number | boolean | null;
  detail: unknown;
}
