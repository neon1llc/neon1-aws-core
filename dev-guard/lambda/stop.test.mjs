// dev-guard/lambda/stop.test.mjs - A stop that fails at any step can be lifted, and a lift restores only what was on.
import assert from "node:assert/strict";
import { test } from "node:test";
import { lift, stop, withTold } from "./stop.mjs";

// Schedules a and b are on and c is off. `fail` names the step that throws once: "pause:b", "deny", "save2"
function dev(fail) {
  const rules = { a: true, b: true, c: false };
  const s = { rules, denied: false, saved: { told: [], paused: [], stopped: false }, saves: 0 };
  const step = (name) => { if (fail === name) { fail = undefined; throw new Error(name); } };
  s.io = {
    running: async () => { step("running"); return Object.keys(rules).filter((n) => rules[n]); },
    pause: async (names) => { for (const n of names) { step(`pause:${n}`); rules[n] = false; } },
    resume: async (names) => { for (const n of names) { step(`resume:${n}`); rules[n] = true; } },
    save: async (state) => { step(`save${++s.saves}`); s.saved = structuredClone(state); },
    deny: async () => { step("deny"); s.denied = true; }, allow: async () => { step("allow"); s.denied = false; },
  };
  // Each request loads the saved state, as the handler does
  s.stop = () => stop(structuredClone(s.saved), s.io);
  s.lift = () => lift(structuredClone(s.saved), s.io);
  return s;
}
const BEFORE = { a: true, b: true, c: false };

test("a stop pauses what is on, and a lift restores only that", async () => {
  const s = dev();
  await s.stop();
  assert.deepEqual([s.rules, s.denied, s.saved.stopped, s.saved.paused], [{ a: false, b: false, c: false }, true, true, ["a", "b"]]);
  await s.lift();
  assert.deepEqual([s.rules, s.denied, s.saved.stopped, s.saved.paused], [BEFORE, false, false, []]);
});

for (const fail of ["running", "save1", "pause:a", "pause:b", "deny", "save2"]) {
  test(`a stop that fails at ${fail} can be lifted`, async () => {
    const s = dev(fail);
    await assert.rejects(s.stop());
    await s.lift();
    assert.deepEqual([s.rules, s.denied], [BEFORE, false]);
  });
  test(`a stop that fails at ${fail}, runs again, and is lifted restores the same schedules`, async () => {
    const s = dev(fail);
    await assert.rejects(s.stop());
    await s.stop();
    await s.lift();
    assert.deepEqual([s.rules, s.denied], [BEFORE, false]);
  });
}

test("a lift that fails partway can run again", async () => {
  for (const fail of ["allow", "resume:a", "resume:b"]) {
    const s = dev(fail);
    await s.stop();
    await assert.rejects(s.lift());
    await s.lift();
    assert.deepEqual([s.rules, s.denied], [BEFORE, false]);
  }
});

test("recording an alert keeps the paused schedules", () => {
  assert.deepEqual(withTold({ day: "2026-12-24", told: [0.25], paused: ["a"], stopped: true }, [0.5]), { day: "2026-12-24", told: [0.25, 0.5], paused: ["a"], stopped: true });
});
