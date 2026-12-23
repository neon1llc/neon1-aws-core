// dev-guard/lambda/estimate.test.mjs - The estimate against a real bill, and when the guard warns and stops.

import assert from "node:assert/strict";
import { test } from "node:test";
import { decide, estimate, largest, limitFor } from "./estimate.mjs";

const limits = { warnings: [0.25, 0.5], dayStop: 1, monthStop: 5 };

test("December 22's usage comes out at what AWS billed for it", () => {
  const same = (n) => ({ today: n, month: n });
  const spent = estimate({ tableReads: same(159544816), tableWrites: same(2905784), apiRequests: same(306007) });
  assert.ok(Math.abs(spent.today - (19.943 + 1.816 + 0.306)) < 0.01, String(spent.today));
  assert.equal(decide(spent, limits).stop, "day");
  assert.equal(largest(spent.byKind), "database reads $19.94, database writes $1.82, API requests $0.31");
});

test("free units cost nothing, and only the part past them counts today", () => {
  assert.equal(estimate({ lambdaRequests: { today: 9e5, month: 9e5 } }).today, 0);
  const spent = estimate({ lambdaRequests: { today: 2e6, month: 2.5e6 } });
  assert.ok(Math.abs(spent.today - 0.3) < 1e-9);
});

test("each warning is sent once, and the month can stop dev on a quiet day", () => {
  assert.deepEqual(decide({ today: 0.6, month: 1 }, { ...limits, told: [0.25] }), { warn: [0.5], stop: undefined });
  assert.deepEqual(decide({ today: 0.1, month: 1 }, limits), { warn: [], stop: undefined });
  assert.equal(decide({ today: 0.1, month: 5 }, limits).stop, "month");
});

test("a month without its own limit uses the usual one", () => {
  assert.equal(limitFor("2026-12", { default: 5, "2026-12": 31 }), 31);
  assert.equal(limitFor("2027-01", { default: 5, "2026-12": 31 }), 5);
});
