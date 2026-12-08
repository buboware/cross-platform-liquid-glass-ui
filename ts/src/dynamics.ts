export const SPRING_STIFFNESS = 300.0;
export const SPRING_DAMPING = 26.0;
export const MAX_ELAPSED = 0.06;
export const POSITION_EPS = 0.001;
export const VELOCITY_EPS = 0.01;
export const TAP_FLOOR = 0.16;
export const CYCLE_PERIOD = 1.9;

export interface SpringState {
  value: number;
  velocity: number;
  active: boolean;
}

export function clamp(x: number, lo: number, hi: number): number {
  return Math.max(lo, Math.min(hi, x));
}

export function wrapPeriod(x: number, period: number): number {
  if (!Number.isFinite(x) || !Number.isFinite(period) || period <= 0) return 0;
  const r = x % period;
  return r < 0 ? r + period : r === 0 ? 0 : r;
}

export function stepSpring(
  value: number,
  velocity: number,
  target: number,
  elapsed: number,
  stiffness: number = SPRING_STIFFNESS,
  damping: number = SPRING_DAMPING
): SpringState {
  const t = Math.max(0, Math.min(MAX_ELAPSED, elapsed));
  const x = value - target;
  const a = damping * 0.5;
  const d = stiffness - a * a;
  let y = 0;
  let v = 0;

  if (d > 1e-9) {
    const w = Math.sqrt(d);
    const c = Math.cos(w * t);
    const q = Math.sin(w * t) / w;
    const e = Math.exp(-a * t);
    y = e * (x * c + (velocity + a * x) * q);
    v = e * (velocity * c - (a * velocity + stiffness * x) * q);
  } else if (d < -1e-9) {
    const w = Math.sqrt(-d);
    const r1 = -stiffness / (a + w);
    const r2 = -a - w;
    const b = (velocity - r1 * x) / (r2 - r1);
    const k = x - b;
    const e1 = Math.exp(r1 * t);
    const e2 = Math.exp(r2 * t);
    y = k * e1 + b * e2;
    v = r1 * k * e1 + r2 * b * e2;
  } else {
    const e = Math.exp(-a * t);
    const q = velocity + a * x;
    y = e * (x + q * t);
    v = e * (velocity - a * q * t);
  }

  if (Math.abs(y) < POSITION_EPS && Math.abs(v) < VELOCITY_EPS) {
    return { value: target, velocity: 0, active: false };
  }
  return { value: target + y, velocity: v, active: true };
}

export function stepProgress(
  value: number,
  velocity: number,
  target: number,
  elapsed: number
): SpringState {
  const d = target - value;
  const sign = d < 0 ? -1 : 1;
  const clampedVel = sign * clamp(velocity * sign, 0, 14 * Math.abs(d));
  return stepSpring(value, clampedVel, target, elapsed, 196, 28);
}

export function spinnerState(seconds: number, reduced = false) {
  if (reduced) {
    return { tail: -1.12, sweep: 3.8, thickness: 1, flow: 0 };
  }
  const p = wrapPeriod((wrapPeriod(seconds, CYCLE_PERIOD) * 2 * Math.PI) / CYCLE_PERIOD + Math.PI * 0.19, 2 * Math.PI);
  const sweep = 2.86 + 1.96 * Math.sin(p);
  const tail = p - sweep * 0.5;
  const thickness = clamp(Math.pow(2.86 / sweep, 0.10), 0.90, 1.07);
  const flow = Math.cos(p);
  return { tail, sweep, thickness, flow };
}

export function progressState(value: number, seconds: number, velocity: number, reduced = false) {
  if (value >= 0) {
    return {
      begin: 0,
      end: clamp(value, 0, 1),
      speed: reduced ? 0 : velocity,
      phase: wrapPeriod(seconds, 1.1) / 1.1,
    };
  }
  const t = reduced ? 0.5 : wrapPeriod(wrapPeriod(seconds, CYCLE_PERIOD) / CYCLE_PERIOD + 0.16, 1);
  const len = 0.14 + 0.28 * Math.pow(Math.sin(Math.PI * t), 2);
  const centre = -0.08 + 1.16 * t;
  return {
    begin: centre - len * 0.5,
    end: centre + len * 0.5,
    speed: reduced ? 0 : (1.16 + 0.14 * Math.PI * Math.sin(2 * Math.PI * t)) / CYCLE_PERIOD,
    phase: t,
  };
}
