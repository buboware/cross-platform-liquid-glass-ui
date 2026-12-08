import test from "node:test";
import assert from "node:assert/strict";
import {
  DEFAULT_MATERIAL,
  progressState,
  spinnerState,
  stepProgress,
  stepSpring,
} from "../src/index.ts";

test("spring converges cleanly to target", () => {
  let state = { value: 0, velocity: 0, active: true };
  for (let i = 0; i < 120; i++) {
    state = stepSpring(state.value, state.velocity, 1, 1 / 60);
    if (!state.active) break;
  }
  assert.equal(state.value, 1);
  assert.equal(state.velocity, 0);
  assert.equal(state.active, false);
});

test("progress spring avoids overshoot when retargeted", () => {
  let s = stepProgress(0, 20, 0.5, 1 / 60);
  assert.ok(s.value >= 0 && s.value <= 0.6);
  for (let i = 0; i < 120; i++) {
    s = stepProgress(s.value, s.velocity, 0.75, 1 / 60);
  }
  assert.equal(s.value, 0.75);
});

test("spinner and indeterminate progress stay bounded", () => {
  const sp = spinnerState(1000.5, false);
  assert.ok(sp.sweep > 0 && sp.thickness >= 0.9 && sp.thickness <= 1.07);
  const pr = progressState(-1, 12.3, 0, false);
  assert.ok(pr.end > pr.begin);
});

test("default material constants match shared spec", () => {
  assert.equal(DEFAULT_MATERIAL.refraction, 1.2);
  assert.equal(DEFAULT_MATERIAL.dispersion, 0.82);
  assert.equal(DEFAULT_MATERIAL.roughness, 0.09);
  assert.equal(DEFAULT_MATERIAL.depth, 1.1);
});
