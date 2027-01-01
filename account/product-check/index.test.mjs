// account/product-check/index.test.mjs - The product check against stand-ins for every address.
// Usage: node --test account/product-check/index.test.mjs
import assert from "node:assert/strict";
import { test } from "node:test";
import { check, TARGETS } from "./index.mjs";

const HEALTHY = {
  "https://neon1.tech/1NEON/api/health/deep": [200, { ok: true }],
  "https://neon1.tech/bright/api/me": [401, { error: "signin" }],
  "https://neon1.tech/chat/api/health": [200, { ok: true }],
  "https://admin.neon1.tech/": [404, "<!doctype html>"],
  "https://auth.neon1.tech/oauth2/userInfo": [400, { error: "invalid_request" }],
};

// Run one check. Each address answers from its list in turn and then keeps the last; "down" never answers
async function run(changes = {}) {
  const answers = Object.fromEntries(Object.entries(HEALTHY).map(([url, a]) => [url, [a]]));
  Object.assign(answers, changes);
  const asked = [], waits = [], lines = [];
  const fetcher = async (url, options) => {
    asked.push(url);
    assert.equal(options.headers["user-agent"], "neon1-uptime");
    assert.equal(options.redirect, "manual");
    assert.ok(options.signal instanceof AbortSignal);
    const [status, body] = answers[url].length > 1 ? answers[url].shift() : answers[url][0];
    if (status === "down") throw Object.assign(new Error("late"), { name: "TimeoutError" });
    return new Response(typeof body === "string" ? body : JSON.stringify(body), { status });
  };
  const log = console.error;
  console.error = (line) => lines.push(JSON.parse(line));
  try {
    await check(fetcher, async (ms) => { waits.push(ms); });
    return { asked, waits, lines };
  } catch (error) {
    return { asked, waits, lines, error: error.message };
  } finally {
    console.error = log;
  }
}


test("every target answering as it should is asked once, and the home page is left to its own check", async () => {
  const { asked, waits, lines, error } = await run();
  assert.equal(error, undefined);
  assert.deepEqual(asked.sort(), Object.keys(HEALTHY).sort());
  assert.equal(TARGETS.length, asked.length);
  assert.deepEqual([waits, lines], [[], []]);
});


test("a target that fails once is asked again after 15 seconds, and only that one", async () => {
  const url = "https://neon1.tech/chat/api/health";
  const { asked, waits, error } = await run({ [url]: [[502, "bad"], [200, { ok: true }]] });
  assert.equal(error, undefined);
  assert.deepEqual(waits, [15000]);
  assert.equal(asked.length, TARGETS.length + 1);
  assert.equal(asked.at(-1), url);
});


test("a target that fails twice is named with its status in one line, and the run throws", async () => {
  const { lines, error } = await run({ "https://neon1.tech/bright/api/me": [[500, "oops"]], "https://admin.neon1.tech/": [["down"]] });
  assert.deepEqual(lines, [{ event: "product_check_failed", failed: [{ target: "bright", status: 500 }, { target: "admin", status: "TimeoutError" }] }]);
  assert.equal(error, "Product check failed: bright 500, admin TimeoutError");
});


test("until 1NEON has its deep route, its health route answers for it", async () => {
  const deep = "https://neon1.tech/1NEON/api/health/deep", older = "https://neon1.tech/1NEON/api/health";
  for (const status of [404, 401]) {
    const { asked, error } = await run({ [deep]: [[status, {}]], [older]: [[200, { ok: true }]] });
    assert.equal(error, undefined);
    assert.ok(asked.includes(older));
  }
  assert.match((await run({ [deep]: [[404, {}]], [older]: [[500, {}]] })).error, /1NEON 500/);
  // A deep route that says the table doesn't answer is not passed over
  const { asked, error } = await run({ [deep]: [[503, { ok: false }]] });
  assert.match(error, /1NEON 503/);
  assert.ok(!asked.includes(older));
});


test("a product closed on purpose does not count, and any other 503 does", async () => {
  const chat = "https://neon1.tech/chat/api/health", bright = "https://neon1.tech/bright/api/me";
  assert.equal((await run({ [chat]: [[503, { code: "maintenance" }]], [bright]: [[503, { error: "standby" }]] })).error, undefined);
  assert.equal((await run({ [bright]: [[503, { error: "maintenance" }]] })).error, undefined);
  assert.match((await run({ [chat]: [[503, { message: "Service Unavailable" }]] })).error, /Neo 503/);
});


test("a health route that answers 200 without saying ok fails", async () => {
  assert.match((await run({ "https://neon1.tech/chat/api/health": [[200, "<!doctype html>"]] })).error, /Neo 200/);
});
