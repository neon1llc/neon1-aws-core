// dev-guard/lambda/meter.test.mjs - The meter over an in-memory table: stops, holds, additions, and the bill.

import assert from "node:assert/strict";
import { test } from "node:test";
import { reconcile } from "./budgets.mjs";
import { meter } from "./meter.mjs";

const D = 1e6;
const cfg = {
  ceiling: 10 * D, devLimit: { default: 5 * D, "2026-12": 31 * D },
  budgets: {
    replays: { name: "Test replays", limit: { default: 1 * D }, dev: true },
    evals: { name: "AI evals", limit: { default: 3 * D } },
    deploys: { name: "Dev deploys", limit: { default: 2 * D }, dev: true, urgent: true },
    "free-ai": { name: "Free AI", limit: { default: 15 * D }, pool: true },
  },
};

function setup(at = "2026-12-10T00:00:00.000Z", over = {}) {
  const s = { rows: new Map(), lines: [], pool: 0, added: undefined, told: [], bill: [], now: new Date(at) };
  const io = {
    get: async (month) => structuredClone(s.rows.get(month)),
    put: async (row, seen) => { await null; if ((s.rows.get(row.month)?.version ?? 0) !== seen) return false; s.rows.set(row.month, structuredClone(row)); return true; },
    log: async (e) => { s.lines.push(e); }, logs: async (month) => s.lines.filter((e) => e.month === month).reverse(),
    pool: async () => s.pool, setPool: async (_m, a) => { s.added = a; },
    tell: async (...x) => { s.told.push(x); }, bill: async () => s.bill, ...over,
  };
  const m = meter(io, cfg, () => s.now);
  const wait = (hours) => { s.now = new Date(s.now.getTime() + hours * 36e5); };
  const one = async (id) => (await m.owner({ do: "view" })).budgets.find((b) => b.id === id);
  let n = 0;
  const grant = (budget, usd, hours, more = {}) => m.owner({ do: "add", budget, micro: usd * D, until: new Date(s.now.getTime() + hours * 36e5).toISOString(), reason: "test run", by: "o", request: `r${n++}`, ...more });
  return { s, m, wait, one, grant };
}
const ask = (budget, usd, more = {}) => ({ do: "reserve", budget, micro: Math.round(usd * D), what: "job", ...more });

test("a job past the limit is refused, only its budget stops, and the phone hears once a day", async () => {
  const { s, m, one } = setup();
  const first = await m.job(ask("replays", 0.9));
  await m.job({ do: "settle", id: first.id, micro: 0.8 * D });
  assert.equal((await m.job(ask("replays", 0.3))).reason, "over_budget");
  assert.equal((await m.job(ask("replays", 0.3))).reason, "over_budget");
  assert.equal(s.told.length, 1);
  assert.equal((await one("replays")).blocked.need, 0.3 * D);
  assert.equal((await m.job(ask("evals", 1))).ok, true);
  assert.equal((await one("evals")).stopped, false);
});

test("the phone alert says what paused, how much is used, that dev is up, and what to do", async () => {
  const { s, m } = setup();
  await m.job(ask("deploys", 1.996, { do: "spend" }));
  await m.job(ask("deploys", 0.005, { what: "site dev 1cf44b8" }));
  assert.deepEqual(s.told[0].slice(0, 2), ["Dev deploys paused: $2.00 of $2.00 used this month", "A job needs about $0.005. Dev is still up. Which one, and more budget, in admin."]);
  // One job too big for a budget that has room doesn't read as an empty budget
  await m.job(ask("evals", 3.5, { what: "full eval" }));
  assert.deepEqual(s.told[1].slice(0, 2), ["AI evals: one large job paused", "A job needs about $3.50, and $3.00 of $3.00 is left this month. Dev is still up. Which one, and more budget, in admin."]);
});

test("a test job never reaches the phone, and leaves the day's alert for a real one", async () => {
  const { s, m } = setup();
  assert.equal((await m.job(ask("replays", 2, { test: true }))).reason, "over_budget");
  const small = await m.job(ask("replays", 0.5, { test: true }));
  assert.equal((await m.job({ do: "extend", id: small.id, micro: 2 * D })).reason, "over_budget");
  assert.equal(s.told.length, 0);
  assert.equal(s.lines[0].what, "Test: job");
  await m.job(ask("replays", 2));
  assert.equal(s.told.length, 1);
});

test("jobs that start together can't both take the last of a budget", async () => {
  const { m } = setup();
  const all = await Promise.all(Array.from({ length: 5 }, () => m.job(ask("replays", 0.4))));
  assert.equal(all.filter((r) => r.ok).length, 2);
});

test("a job settles once, and one that never settles counts in full", async () => {
  const { m, wait, one } = setup();
  const a = await m.job(ask("replays", 0.4));
  assert.equal((await m.job({ do: "settle", id: a.id, micro: 0.1 * D })).ok, true);
  assert.equal((await m.job({ do: "settle", id: a.id, micro: 0.1 * D })).reason, "closed");
  assert.equal((await one("replays")).spent, 0.1 * D);
  await m.job(ask("replays", 0.5));
  assert.equal((await one("replays")).held, 0.5 * D);
  wait(7);
  assert.equal((await one("replays")).spent, 0.6 * D);
});

test("a running job that needs more is held to the limit too", async () => {
  const { m } = setup();
  const a = await m.job(ask("replays", 0.9));
  assert.equal((await m.job({ do: "extend", id: a.id, micro: 0.1 * D })).ok, true);
  assert.equal((await m.job({ do: "extend", id: a.id, micro: 0.1 * D })).reason, "over_budget");
});

test("an addition is usable until it ends, then the unused part goes back", async () => {
  const { m, wait, one, grant } = setup();
  await m.job(ask("replays", 1, { do: "spend" }));
  assert.equal((await grant("replays", 3, 24)).ok, true);
  let b = await one("replays");
  assert.deepEqual([b.base, b.added, b.left], [D, 3 * D, 3 * D]);
  await m.job(ask("replays", 0.5, { do: "spend" }));
  wait(25);
  b = await one("replays");
  assert.deepEqual([b.added, b.until, b.left], [0.5 * D, null, 0]);
  assert.equal((await m.job(ask("replays", 0.1))).ok, false);
  // A second addition starts from what the first really used
  await grant("replays", 1, 24);
  b = await one("replays");
  assert.deepEqual([b.added, b.left], [1.5 * D, D]);
});

test("an addition while one is active joins it", async () => {
  const { m, wait, one, grant } = setup();
  await m.job(ask("replays", 1, { do: "spend" }));
  await grant("replays", 1, 24);
  await m.job(ask("replays", 0.5, { do: "spend" }));
  await grant("replays", 1, 2);
  const b = await one("replays");
  assert.deepEqual([b.added, b.left], [2 * D, 1.5 * D]);
  wait(3);
  assert.equal((await one("replays")).left, 1.5 * D);
});

test("an unused addition leaves nothing behind", async () => {
  const { wait, one, grant } = setup();
  await grant("evals", 2, 1);
  wait(2);
  const b = await one("evals");
  assert.deepEqual([b.added, b.left], [0, 3 * D]);
});

test("one ceiling covers every addition in the month, and a repeated request adds once", async () => {
  const { grant, one, m } = setup();
  await grant("replays", 6, 24, { request: "same" });
  await grant("replays", 6, 24, { request: "same" });
  assert.equal((await one("replays")).added, 6 * D);
  assert.match((await grant("evals", 5, 24)).error, /\$4\.00 more/);
  assert.equal((await grant("evals", 4, 24)).ok, true);
  assert.equal((await m.owner({ do: "view" })).additions.room, 0);
});

test("an addition needs an amount, a reason, and an end this month", async () => {
  const { grant } = setup();
  assert.ok((await grant("evals", 0.1, 24)).error);
  assert.ok((await grant("evals", 1, 24, { reason: " " })).error);
  assert.ok((await grant("evals", 1, 0)).error);
  assert.ok((await grant("evals", 1, 24 * 40)).error);
  assert.ok((await grant("evals", -5, 24)).error);
});

test("a job can't add to a budget, spend a pool, or call itself urgent where that isn't allowed", async () => {
  const { m, one } = setup();
  assert.equal((await m.job({ do: "add", budget: "replays", micro: D })).reason, "bad_request");
  assert.equal((await m.job(ask("free-ai", 1))).reason, "bad_request");
  assert.equal((await m.job(ask("replays", 5, { urgent: true }))).reason, "over_budget");
  assert.equal((await m.job(ask("deploys", 2.5, { do: "spend", urgent: true }))).ok, true);
  assert.equal((await one("deploys")).spent, 2.5 * D);
  assert.equal((await m.job(ask("deploys", 0.01, { do: "spend" }))).ok, false);
});

test("free AI is counted in the credit ledger, and its addition is written there", async () => {
  const { s, one, grant } = setup();
  s.pool = 15 * D;
  assert.equal((await one("free-ai")).stopped, true);
  await grant("free-ai", 2, 24);
  assert.deepEqual([s.added.carried, s.added.added], [0, 2 * D]);
  assert.equal((await one("free-ai")).left, 2 * D);
});

test("dev's limit shows the additions to dev's own budgets", async () => {
  const { m, grant } = setup();
  await grant("replays", 3, 24);
  await grant("evals", 2, 24);
  const { dev } = await m.owner({ do: "view" });
  assert.deepEqual([dev.base, dev.added], [31 * D, 3 * D]);
});

test("a refused job sets the suggested amount", async () => {
  const { m, one } = setup();
  await m.job(ask("replays", 1.9));
  const b = await one("replays");
  assert.equal(b.suggested, 1.25 * D);
});

test("a new month starts clean, and a job settles in the month it began", async () => {
  const { s, m, wait, one } = setup("2026-12-31T23:00:00.000Z");
  const a = await m.job(ask("replays", 0.5));
  wait(2);
  await m.job({ do: "settle", id: a.id });
  assert.equal((await one("replays")).spent, 0);
  assert.equal(s.rows.get("2026-12").budgets.replays.spent, 0.5 * D);
});

test("an unreadable table is an error, never a yes", async () => {
  const { m } = setup(undefined, { get: async () => { throw new Error("no table"); } });
  await assert.rejects(m.job(ask("replays", 0.1)));
});

test("a smaller bill lowers the count once; a bigger one only shows", async () => {
  const { s, m, wait, one } = setup();
  await m.job(ask("replays", 0.01, { do: "spend" }));
  wait(24);
  await m.job(ask("replays", 0.8, { do: "spend" }));
  await m.job(ask("deploys", 0.2, { do: "spend" }));
  wait(72);
  s.bill = [{ service: "Amazon DynamoDB", dev: true, micro: 0.5 * D }, { service: "Amazon DynamoDB", dev: false, micro: 9 * D }, { service: "Amazon CloudFront", dev: true, micro: 0.4 * D }];
  await m.owner({ do: "reconcile" });
  assert.equal((await one("replays")).spent, 0.51 * D);
  assert.equal((await one("deploys")).spent, 0.2 * D);
  assert.equal((await one("deploys")).billed.micro, 0.4 * D);
  await m.owner({ do: "reconcile" });
  assert.equal((await one("replays")).spent, 0.51 * D);
});

test("a bill that isn't in yet changes nothing", () => {
  assert.equal(reconcile({ replays: D }, []).replays.correction, 0);
});

test("an alert the phone never got is sent on the next refusal", async () => {
  let fail = true;
  const sent = [];
  const { m } = setup(undefined, { tell: async (title) => { if (fail) throw new Error("down"); sent.push(title); } });
  await m.job(ask("replays", 1.5));
  fail = false;
  await m.job(ask("replays", 1.5));
  await m.job(ask("replays", 1.5));
  assert.equal(sent.length, 1);
});

test("a request sent again is counted once, whether it spent or settled", async () => {
  const { s, m, one } = setup();
  const spend = ask("deploys", 0.5, { do: "spend", request: "deploy-0001" });
  const first = await m.job(spend);
  const again = await m.job(spend);
  assert.deepEqual([again.ok, again.id], [true, first.id]);
  assert.equal((await one("deploys")).spent, 0.5 * D);
  assert.equal(s.lines.filter((l) => l.kind === "spent").length, 1);
  const held = ask("evals", 1, { request: "eval-00001" });
  const { id } = await m.job(held);
  await m.job({ do: "settle", id, micro: 0.4 * D });
  assert.equal((await m.job(held)).ok, true);
  assert.equal((await one("evals")).spent, 0.4 * D);
  assert.equal((await one("evals")).held, 0);
});
