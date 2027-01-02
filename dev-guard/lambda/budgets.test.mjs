// dev-guard/lambda/budgets.test.mjs - Checks budget holds, settlement, and bill reconciliation.

import assert from "node:assert/strict";
import { test } from "node:test";
import { closeStale, reconcile, reserve, settle } from "./budgets.mjs";

const NOW = new Date("2026-12-15T12:00:00.000Z");
const empty = { spent: 0, holds: {}, carried: 0, added: 0, until: null, blocked: null };

test("reserving the same job twice keeps one hold, and settling it counts usage once", () => {
  const first = reserve(empty, 1_000_000, { id: "job-1", micro: 400_000, what: "replay" }, NOW);
  const again = reserve(first.b, 1_000_000, { id: "job-1", micro: 400_000, what: "replay" }, NOW);
  assert.equal(Object.keys(again.b.holds).length, 1);
  const settled = settle(again.b, { id: "job-1", micro: 250_000 });
  assert.equal(settled.b.spent, 250_000);
  assert.equal(settle(settled.b, { id: "job-1" }).unknown, true);
});

test("a stale hold becomes spending and its job can be reserved again", () => {
  const old = new Date(NOW.getTime() - 6 * 60 * 60 * 1000).toISOString();
  const state = { ...empty, holds: { "job-1": { micro: 300_000, what: "replay", at: old } } };
  const closed = closeStale(state, NOW);
  assert.equal(closed.spent, 300_000);
  assert.deepEqual(closed.holds, {});
  assert.ok(closed.done.includes("job-1"));
  assert.equal(reserve(closed, 1_000_000, { id: "job-1", micro: 300_000, what: "replay" }, NOW).again, true);
});

test("bill reconciliation lowers only a metered amount above matching billed services", () => {
  const result = reconcile({ replays: 900, deploys: 700, evals: 500 }, [
    { service: "Amazon DynamoDB", dev: true, micro: 600 },
    { service: "Amazon CloudFront", dev: false, micro: 400 },
    { service: "Amazon Bedrock (US East)", dev: false, micro: 200 },
  ]);
  assert.deepEqual(result, {
    replays: { billed: 600, metered: 900, correction: -300 },
    deploys: { billed: 0, metered: 700, correction: 0 },
    evals: { billed: 200, metered: 500, correction: -300 },
  });
});
