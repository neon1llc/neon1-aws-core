// site/functions/test/maintenance.test.mjs - The maintenance page's function at chosen moments: before, during, and after
// its window, with and without a changed window in the store. Run with node --test.

import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const code = readFileSync(new URL("../maintenance.js", import.meta.url), "utf8");

/** The function's answer for a path at a moment, with the store holding `store` */
async function ask(uri, { now = "2026-12-28T17:00-05:00", host = "neon1.tech", store = {}, cookies = {} } = {}) {
  const get = async (key) => { if (!(key in store)) throw new Error("not found"); return store[key]; };
  const ctx = { cf: { kvs: () => ({ get }) }, Date: { UTC: Date.UTC, now: () => Date.parse(now) } };
  vm.runInNewContext(code.replace(/^import cf from 'cloudfront';$/m, ""), ctx);
  return ctx.handler({ request: { uri, headers: { host: { value: host } }, querystring: {}, cookies } });
}

const LATE = /<span class=late role=status>/;

test("every address of the product answers 503 with the window, uncached and unindexed", async () => {
  for (const uri of ["/bright", "/bright/", "/bright/signin/", "/bright/courses/chalk-and-code/", "/bright/api/me", "/maintenance/bright/"]) {
    const r = await ask(uri);
    assert.equal(r.statusCode, 503, uri);
    assert.equal(r.headers["retry-after"].value, String(11 * 3600));
    assert.equal(r.headers["cache-control"].value, "no-store");
    assert.equal(r.headers["x-robots-tag"].value, "noindex");
    assert.match(r.body.data, /Dec 28, 4 PM to Dec 29, 2026, 4 AM ET/);
    assert.doesNotMatch(r.body.data, LATE);
  }
});

test("a window that is over, or can't be read, is never shown", async () => {
  const bad = { "maintenance:bright": '{"until":"tomorrow"}' };
  for (const how of [{ now: "2026-12-29T04:00-05:00" }, { now: "2026-12-30T09:00-05:00" }, { store: bad }]) {
    const r = await ask("/bright/", how);
    assert.equal(r.statusCode, 503);
    assert.equal(r.headers["retry-after"].value, "3600");
    assert.match(r.body.data, LATE);
    assert.doesNotMatch(r.body.data, /class=when|2026/);
  }
});

test("the store changes the window and reason at once; a broken value leaves the page as written", async () => {
  const set = { "maintenance:bright": JSON.stringify({ until: "2026-12-29T12:30-05:00", reason: 'Moving <b>"files"' }) };
  const r = await ask("/bright/", { now: "2026-12-29T05:00-05:00", store: set });
  assert.match(r.body.data, /Dec 28, 4 PM to Dec 29, 2026, 12:30 PM ET/);
  assert.match(r.body.data, /Moving &lt;b>&quot;files&quot;/);
  assert.match((await ask("/bright/", { store: { "maintenance:bright": "{" } })).body.data, /4 AM ET/);
});

const files = readFileSync(new URL("../maintenance-files.js", import.meta.url), "utf8");

test("the page's two files are served, and the script parses", () => {
  const ctx = {};
  vm.runInNewContext(files, ctx);
  const get = (uri) => ctx.handler({ request: { uri } });
  assert.equal(get("/bright/maintenance.css").headers["content-type"].value, "text/css; charset=utf-8");
  const js = get("/bright/maintenance.js");
  assert.equal(js.statusCode, 200);
  new vm.Script(js.body.data);
  assert.equal(get("/bright/maintenance.txt").statusCode, 404);
});

test("/maintenance/ lists what is scheduled until it's done", async () => {
  for (const uri of ["/maintenance", "/maintenance/"]) {
    const r = await ask(uri);
    assert.equal(r.statusCode, 200);
    assert.match(r.body.data, /<strong>bright<\/strong><br>.*4 PM to Dec 29/);
  }
  assert.match((await ask("/maintenance/", { store: { "maintenance:bright": '{"done": true}' } })).body.data, /Nothing is scheduled/);
});

test("the read-only login is part of every product's page, and its form can send nothing", async () => {
  assert.match((await ask("/bright/")).body.data, /<a href="\/bright\/signin\/">read-only login/);
  for (const uri of ["/bright/signin", "/bright/signin/", "/maintenance/bright/signin/"]) {
    const r = await ask(uri);
    assert.equal(r.statusCode, 503, uri);
    const form = /<form.*<\/form>/s.exec(r.body.data)[0];
    assert.doesNotMatch(form, /\s(name|action|method|formaction)=/);
  }
});

test("each product has its own page; only one people sign in to has a login, and admin is never listed", async () => {
  const set = JSON.stringify({ from: "2026-12-28T16:00-05:00", until: "2026-12-29T04:00-05:00" });
  const store = Object.fromEntries(["neon1", "1NEON", "neo", "admin"].map((n) => ["maintenance:" + n, set]));
  for (const [name, title, login] of [["neon1", "neon1", false], ["1NEON", "1NEON", true], ["neo", "Neo", false], ["admin", "neon1 admin", true]]) {
    const r = await ask("/maintenance/" + name + "/signin/", { store });
    assert.ok(r.body.data.includes("<strong>" + title + " maintenance.</strong>"), name);
    assert.equal(r.body.data.includes("<form"), login, name);
  }
  const listed = (await ask("/maintenance/", { store })).body.data;
  assert.match(listed, /<strong>1NEON/);
  assert.doesNotMatch(listed, /admin/);
  assert.doesNotMatch((await ask("/maintenance/")).body.data, /<strong>(1NEON|Neo|neon1)/);
});

test("no page names a person or speaks as one, and no reason shows unless one is set", async () => {
  for (const uri of ["/bright/", "/bright/signin/", "/maintenance/", "/maintenance/neon1/", "/maintenance/1NEON/", "/maintenance/neo/", "/maintenance/admin/"]) {
    const html = (await ask(uri)).body.data;
    assert.doesNotMatch(html, /Pradeep|Tathineni|\bI\b|\b(me|my)\b|class=why|before it opens/, uri);
  }
});

test("no await sits inside a call's arguments, which CloudFront refuses though Node allows it", () => {
  assert.doesNotMatch(code.replace(/\/\/.*$/gm, ""), /\w\([^()\n]*\bawait\b/);
});

test("names it doesn't know are not found", async () => {
  for (const uri of ["/other/", "/constructor/", "/maintenance/other/", "/brightx"]) assert.equal((await ask(uri)).statusCode, 404, uri);
});

test("www goes to the apex, and the standby switch wins", async () => {
  assert.equal((await ask("/bright/", { host: "www.neon1.tech" })).headers.location.value, "https://neon1.tech/bright/");
  assert.match((await ask("/bright/", { store: { standby: "on" } })).headers.location.value, /^https:\/\/standby\.neon1\.tech\//);
});

test("on dev the page needs a signed-in device", async () => {
  const host = "dev.neon1.tech";
  assert.equal((await ask("/maintenance/bright/", { host })).statusCode, 404);
  assert.equal((await ask("/maintenance/bright/", { host, cookies: { n1dev: { value: "x" } } })).statusCode, 503);
});

test("both functions stay under CloudFront's 10 KB limit", () => {
  // As Terraform sends them (site/maintenance.tf): without whole-line comments and empty lines
  for (const c of [code, files]) assert.ok(Buffer.byteLength(c.replace(/^[ \t]*(\/\/.*)?\n/gm, "")) <= 10240);
});
