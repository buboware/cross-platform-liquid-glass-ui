import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { runInNewContext } from "node:vm";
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
  const spec = JSON.parse(readFileSync(new URL("../../shared/materials.json", import.meta.url), "utf8"));
  assert.deepEqual(DEFAULT_MATERIAL, { ...spec.defaults, quality: "auto" });
});

test("motion helpers match the Web runtime", () => {
  const web = runInNewContext(
    readFileSync(new URL("../../web/motion.js", import.meta.url), "utf8") + "\nPrismMotion"
  );
  for (const dt of [1 / 120, 1 / 60, 1 / 15]) {
    const spring = stepSpring(0.16, 2, 0.9, dt);
    const progress = stepProgress(0.85, 5, 0.3, dt);
    assert.deepEqual(Object.values(spring), Array.from(web.spring(0.16, 2, 0.9, dt)));
    assert.deepEqual(Object.values(progress), Array.from(web.progressStep(0.85, 5, 0.3, dt)));
  }
  for (const reduced of [false, true]) {
    assert.deepEqual(Object.values(spinnerState(17.2, reduced)), Array.from(web.spinner(17.2, reduced)));
    assert.deepEqual(Object.values(progressState(-1, 17.2, 0, reduced)), Array.from(web.progress(-1, 17.2, 0, reduced)));
  }
});
