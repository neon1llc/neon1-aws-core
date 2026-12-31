// site/functions/test/routers.test.mjs - Semantic fixtures for the two CloudFront Functions, run with
// node --test. The functions are plain ES5 scripts, so each is loaded into its own context and its
// handler called with CloudFront-shaped events. Runtime-specific checks stay with CloudFront itself.

import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

// What the fake key value store answers for "release": a value, or an Error to throw like a failed read
const store = { release: "0123456789ab" };

/** A function's code as Terraform sends it (local.comment_lines in site/maintenance.tf): without whole-line comments and empty lines.
 * Every fixture below runs on this, so a comment that wasn't one (say, inside a string that spans lines) fails here first */
function sent(name) {
  return readFileSync(new URL(`../${name}`, import.meta.url), "utf8").replace(/^[ \t]*(\/\/.*)?\n/gm, "");
}

/** The file's handler, loaded the way CloudFront runs a function: a script with a global handler.
 * The runtime's `import cf from 'cloudfront'` is replaced by a fake whose store reads `store` */
function load(name) {
  const cf = { kvs: () => ({ get: async (key) => { const v = store[key]; if (v instanceof Error) throw v; if (v === undefined) throw new Error("not found"); return v; } }) };
  const ctx = { cf };
  const code = sent(name).replace(/^import cf from 'cloudfront';$/m, "");
  vm.runInNewContext(code, ctx);
  return ctx.handler;
}

/** A viewer request for a path, host, and query (CloudFront's querystring shape) */
function event(uri, { host = "neon1.tech", qs = {} } = {}) {
  return { request: { uri, headers: { host: { value: host } }, querystring: qs } };
}

const portal = load("portal-router.js");
const site = load("site-router.js");

test("the bare portal path keeps its query when it redirects", async () => {
  const r = (await portal(event("/1NEON", { qs: { email: { value: "a%40b.example" }, next: { value: "" } } })));
  assert.equal(r.statusCode, 301);
  assert.equal(r.headers.location.value, "/1NEON/?email=a%40b.example&next");
  assert.equal((await portal(event("/1NEON"))).headers.location.value, "/1NEON/");
});

test("repeated query keys survive the www redirect", async () => {
  const r = (await portal(event("/1NEON/me", { host: "www.neon1.tech", qs: { a: { value: "1", multiValue: [{ value: "1" }, { value: "2" }] } } })));
  assert.equal(r.headers.location.value, "https://neon1.tech/1NEON/me?a=1&a=2");
});

test("app routes get the shell, files pass through, encoded names stay intact", async () => {
  assert.equal((await portal(event("/1NEON/o/acme/workspace"))).uri, "/1NEON/index.html");
  assert.equal((await portal(event("/1NEON/"))).uri, "/1NEON/index.html");
  assert.equal((await portal(event("/1NEON/assets/app-1a2b.js"))).uri, "/1NEON/assets/app-1a2b.js");
  assert.equal((await portal(event("/1NEON/assets/a%20b.png"))).uri, "/1NEON/assets/a%20b.png");
});

test("paths that only start with the letters 1NEON are not the portal", async () => {
  for (const uri of ["/1NEONx", "/1NEON.html", "/1NEONS/a"]) {
    const r = (await portal(event(uri)));
    assert.equal(r.statusCode, 404, uri);
    assert.equal(r.headers["cache-control"].value, "no-store");
    assert.equal(r.body.data, (await site(event("/nope"))).body.data);
  }
});

test("the site router keeps its home page, files, www redirect, and not-found page", async () => {
  assert.equal((await site(event("/"))).uri, "/releases/0123456789ab/index.html");
  assert.equal((await site(event("/shared/neon1.css"))).uri, "/releases/0123456789ab/shared/neon1.css");
  assert.equal((await site(event("/about", { host: "www.neon1.tech", qs: { x: { value: "1" } } }))).headers.location.value, "https://neon1.tech/about?x=1");
  assert.equal((await site(event("/nope"))).statusCode, 404);
});

test("DeployOps's old knowledge center address opens its archived repository", async () => {
  for (const uri of ["/knowledge/products/deploy-ops", "/knowledge/products/deploy-ops/"]) {
    const res = await site(event(uri));
    assert.equal(res.statusCode, 301, uri);
    assert.equal(res.headers.location.value, "https://github.com/neon1llc/deploy-ops", uri);
  }
});

test("/faqs, with or without its slash, redirects to the questions in the knowledge center", async () => {
  for (const uri of ["/faqs", "/faqs/"]) {
    const r = (await site(event(uri)));
    assert.equal(r.statusCode, 301);
    assert.equal(r.headers.location.value, "/knowledge/faq/working-with-neon1/");
  }
});

test("/contact, with or without its slash, redirects to the home page's contact form", async () => {
  for (const uri of ["/contact", "/contact/"]) {
    const r = (await site(event(uri)));
    assert.equal(r.statusCode, 301);
    assert.equal(r.headers.location.value, "/#contact");
  }
});

test("knowledge center folders serve their index page, and gain a slash when they lack one", async () => {
  assert.equal((await site(event("/knowledge/"))).uri, "/releases/0123456789ab/knowledge/index.html");
  assert.equal((await site(event("/knowledge/forms/intake/"))).uri, "/releases/0123456789ab/knowledge/forms/intake/index.html");
  assert.equal((await site(event("/knowledge/forms/intake/neon1-intake.pdf"))).uri, "/releases/0123456789ab/knowledge/forms/intake/neon1-intake.pdf");
  const bare = (await site(event("/knowledge", { qs: { q: { value: "backup" } } })));
  assert.equal(bare.statusCode, 301);
  assert.equal(bare.headers.location.value, "/knowledge/?q=backup");
  assert.equal((await site(event("/knowledge/forms/intake"))).headers.location.value, "/knowledge/forms/intake/");
  assert.equal((await site(event("/knowledgebase"))).statusCode, 404);
  // A shelf's folder has no page of its own: it goes to that shelf on the front page
  const shelf = await site(event("/knowledge/faq/"));
  assert.equal(shelf.statusCode, 301);
  assert.equal(shelf.headers.location.value, "/knowledge/#faq");
  // The old releases address goes to the releases page, not a #releases shelf that doesn't exist
  const releases = await site(event("/knowledge/releases/"));
  assert.equal(releases.statusCode, 301);
  assert.equal(releases.headers.location.value, "/knowledge/company/releases/");
  assert.equal((await site(event("/knowledge/faq"))).headers.location.value, "/knowledge/faq/");
  assert.equal((await site(event("/knowledge/x/", { host: "www.neon1.tech" }))).headers.location.value, "https://neon1.tech/knowledge/x/");
});

test("the report-a-bug page serves its index page, keeps the query, and has no other paths", async () => {
  assert.equal((await site(event("/report-bug/"))).uri, "/releases/0123456789ab/report-bug/index.html");
  assert.equal((await site(event("/report-bug"))).headers.location.value, "/report-bug/");
  assert.equal((await site(event("/report-bug", { qs: { from: { value: "neo" } } }))).headers.location.value, "/report-bug/?from=neo");
  assert.equal((await site(event("/report-bug/other/"))).statusCode, 404);
});

test("the feedback page follows the report-a-bug page's rule", async () => {
  assert.equal((await site(event("/feedback/"))).uri, "/releases/0123456789ab/feedback/index.html");
  assert.equal((await site(event("/feedback"))).headers.location.value, "/feedback/");
  assert.equal((await site(event("/feedback", { qs: { from: { value: "neo" } } }))).headers.location.value, "/feedback/?from=neo");
  assert.equal((await site(event("/feedback/other/"))).statusCode, 404);
});

test("blog folders serve their index page, and gain a slash when they lack one", async () => {
  assert.equal((await site(event("/blog/"))).uri, "/releases/0123456789ab/blog/index.html");
  assert.equal((await site(event("/blog/some-post/"))).uri, "/releases/0123456789ab/blog/some-post/index.html");
  assert.equal((await site(event("/blog/feed.xml"))).uri, "/releases/0123456789ab/blog/feed.xml");
  assert.equal((await site(event("/blog"))).headers.location.value, "/blog/");
  assert.equal((await site(event("/blog/some-post"))).headers.location.value, "/blog/some-post/");
  assert.equal((await site(event("/blogs"))).statusCode, 404);
});

test("mta-sts serves only its policy file and sends everything else to the apex", async () => {
  assert.equal((await site(event("/.well-known/mta-sts.txt", { host: "mta-sts.neon1.tech" }))).uri, "/.well-known/mta-sts.txt");
  assert.equal((await site(event("/", { host: "mta-sts.neon1.tech" }))).headers.location.value, "https://neon1.tech/");
  assert.equal((await site(event("/.well-known/security.txt", { host: "mta-sts.neon1.tech" }))).headers.location.value, "https://neon1.tech/.well-known/security.txt");
  assert.equal((await portal(event("/1NEON/me", { host: "mta-sts.neon1.tech" }))).headers.location.value, "https://neon1.tech/1NEON/me");
});


test("pages and files come from the live release; fonts, media, and .well-known stay shared", async () => {
  assert.equal((await site(event("/js/views.js"))).uri, "/releases/0123456789ab/js/views.js");
  assert.equal((await site(event("/fonts/a.woff2"))).uri, "/fonts/a.woff2");
  assert.equal((await site(event("/media/room.glb"))).uri, "/media/room.glb");
  assert.equal((await site(event("/.well-known/security.txt"))).uri, "/.well-known/security.txt");
});

test("without a valid release the bucket's top level serves, as before releases", async () => {
  for (const value of [undefined, new Error("store unavailable"), "../../etc", "0123456789AB"]) {
    store.release = value;
    assert.equal((await site(event("/"))).uri, "/", String(value));
    assert.equal((await site(event("/knowledge/"))).uri, "/knowledge/index.html", String(value));
  }
  store.release = "0123456789ab";
});


// --- dev.neon1.tech: dev-router.js, the gate in front of both routers ---

import crypto from "node:crypto";

const devStore = { session: "k".repeat(40), release: "aaaaaaaaaaaa", "branch:feat-x": "bbbbbbbbbbbb" };

/** dev-router.js with its own fake store and Node's crypto standing in for CloudFront's */
function loadDev() {
  const cf = { kvs: () => ({ get: async (key) => { const v = devStore[key]; if (v === undefined) throw new Error("not found"); return v; } }) };
  const ctx = { cf, crypto };
  const code = readFileSync(new URL("../dev-router.js", import.meta.url), "utf8").replace(/import \w+ from ?["'][\w-]+["'];?/g, "");
  vm.runInNewContext(code, ctx);
  return ctx.handler;
}
const dev = loadDev();

/** A dev request with cookies (name -> value) */
function devEvent(uri, { cookies = {}, qs = {}, method = "GET" } = {}) {
  const c = {};
  for (const [k, v] of Object.entries(cookies)) c[k] = { value: v };
  return { request: { uri, method, headers: { host: { value: "dev.neon1.tech" } }, querystring: qs, cookies: c } };
}

/** The cookie dev-auth.mjs sets after a sign-in, signed with the store's session key */
async function signIn() {
  const exp = Math.floor(Date.now() / 1000) + 2592000;
  return exp + "." + crypto.createHmac("sha256", devStore.session).update("n1dev|" + exp).digest("hex");
}

test("dev: nothing is served without the cookie, and a wrong key or forged cookie stays closed", async () => {
  for (const uri of ["/", "/knowledge/", "/1NEON/", "/1NEON/api/me", "/chat/api/x", "/robots.txt"]) {
    assert.equal((await dev(devEvent(uri))).statusCode, 404, uri);
  }
  // Sign-in runs on its own function; reaching this one with any link key is still a 404
  assert.equal((await dev(devEvent("/__signin", { qs: { k: { value: devStore.session } } }))).statusCode, 404);
  const future = Math.floor(Date.now() / 1000) + 1000;
  assert.equal((await dev(devEvent("/", { cookies: { n1dev: `${future}.deadbeef` } }))).statusCode, 404);
});

test("dev: only Stripe's exact webhook POST passes without the cookie", async () => {
  assert.equal((await dev(devEvent("/1NEON/api/billing/stripe", { method: "POST" }))).uri, "/1NEON/api/billing/stripe");
  assert.equal((await dev(devEvent("/bright/api/credits/webhook", { method: "POST" }))).uri, "/bright/api/credits/webhook");
  for (const [uri, method] of [["/bright/api/credits/webhook", "GET"], ["/bright/api/credits/webhook/", "POST"], ["/bright/api/credits/webhookx", "POST"], ["/bright/api/me/credits", "POST"]]) {
    assert.equal((await dev(devEvent(uri, { method }))).statusCode, 404, `${method} ${uri} stays behind the gate`);
  }
  for (const [uri, method] of [
    ["/1NEON/api/billing/stripe", "GET"], ["/1NEON/api/billing/stripe/", "POST"], ["/1NEON/api/billing/stripex", "POST"],
    ["/1NEON/api/billing/stripe/x", "POST"], ["/1NEON/api/billing", "POST"], ["/1NEON/api/me", "POST"], ["/chat/api/x", "POST"], ["/", "POST"],
  ]) assert.equal((await dev(devEvent(uri, { method }))).statusCode, 404, method + " " + uri);
});

test("dev: a stranger gets neon1.tech's not-found page, and only the files it loads", async () => {
  const page = (await site(event("/nope"))).body.data;
  for (const uri of ["/", "/blog/", "/1NEON/", "/1NEON/api/me", "/__preview", "/__refresh", "/media/dev.html"]) assert.equal((await dev(devEvent(uri))).body.data, page, uri);
  for (const uri of ["/shared/neon1.css", "/shared/pairs.css", "/shared/not-found.css", "/shared/not-found.js", "/shared/rain.js", "/shared/sea.js", "/shared/site-frame.js", "/shared/pause-banner.mjs", ...["gear", "look", "pairs", "prefs", "privacy-state", "settings"].map((f) => `/shared/ui/${f}.js`)]) assert.equal((await dev(devEvent(uri))).uri, "/releases/aaaaaaaaaaaa" + uri, uri);
  assert.equal((await dev(devEvent("/fonts/figtree-latin-wght-normal.woff2"))).uri, "/fonts/figtree-latin-wght-normal.woff2");
  // Home-screen bookmarks fetch the touch icon without the dev cookie
  for (const uri of ["/apple-touch-icon.png", "/apple-touch-icon-precomposed.png"]) assert.notEqual((await dev(devEvent(uri))).statusCode, 404, uri);
  for (const uri of ["/shared/site.js", "/shared/neon1.css.map", "/fonts/../index.html", "/css/site.css", "/index.html", "/apple-touch-icon.png.map"]) assert.equal((await dev(devEvent(uri))).statusCode, 404, uri);
});

test("dev: a signed-in device reaches the site, the portal, and the APIs", async () => {
  const n1dev = await signIn();
  assert.equal((await dev(devEvent("/", { cookies: { n1dev } }))).uri, "/releases/aaaaaaaaaaaa/index.html");
  assert.equal((await dev(devEvent("/blog/", { cookies: { n1dev } }))).uri, "/releases/aaaaaaaaaaaa/blog/index.html");
  assert.equal((await dev(devEvent("/1NEON/o/acme", { cookies: { n1dev } }))).uri, "/1NEON/index.html");
  assert.equal((await dev(devEvent("/1NEON/api/me", { cookies: { n1dev } }))).uri, "/1NEON/api/me");
  assert.equal((await dev(devEvent("/chat/api/x", { cookies: { n1dev } }))).uri, "/chat/api/x");
});

test("dev: an expired cookie, a changed key, or no key at all closes the gate", async () => {
  const n1dev = await signIn();
  const past = Math.floor(Date.now() / 1000) - 10;
  const expired = past + "." + crypto.createHmac("sha256", devStore.session).update("n1dev|" + past).digest("hex");
  assert.equal((await dev(devEvent("/", { cookies: { n1dev: expired } }))).statusCode, 404);
  const old = devStore.session;
  devStore.session = "z".repeat(40);
  assert.equal((await dev(devEvent("/", { cookies: { n1dev } }))).statusCode, 404);
  devStore.session = "short";
  const weak = Math.floor(Date.now() / 1000) + 100;
  const short = weak + "." + crypto.createHmac("sha256", "short").update("n1dev|" + weak).digest("hex");
  assert.equal((await dev(devEvent("/", { cookies: { n1dev: short } }))).statusCode, 404);
  devStore.session = old;
});

test("dev: a branch preview cookie picks that branch's release, and falls back to dev's", async () => {
  const n1dev = await signIn();
  const pick = await dev(devEvent("/__preview", { cookies: { n1dev }, qs: { b: { value: "feat-x" } } }));
  assert.equal(pick.cookies.n1preview.value, "feat-x");
  assert.equal((await dev(devEvent("/", { cookies: { n1dev, n1preview: "feat-x" } }))).uri, "/releases/bbbbbbbbbbbb/index.html");
  assert.equal((await dev(devEvent("/", { cookies: { n1dev, n1preview: "gone" } }))).uri, "/releases/aaaaaaaaaaaa/index.html");
  assert.equal((await dev(devEvent("/", { cookies: { n1dev, n1preview: "../x" } }))).uri, "/releases/aaaaaaaaaaaa/index.html");
  const status = await dev(devEvent("/__preview", { cookies: { n1dev, n1preview: "feat-x" } }));
  assert.equal(status.uri, "/media/dev.html");
  const fresh = await dev(devEvent("/__refresh", { cookies: { n1dev, n1preview: "feat-x" } }));
  assert.match(fresh.cookies.n1preview.attributes, /Max-Age=0/);
  assert.equal(fresh.cookies.n1dev, undefined);
  assert.equal(fresh.headers.location.value, "/media/dev.html?fresh");
  assert.equal(fresh.headers["clear-site-data"].value, '"cache"');
  const out = await dev(devEvent("/__signout", { cookies: { n1dev } }));
  assert.match(out.cookies.n1dev.attributes, /Max-Age=0/);
});

test("site router: documents that moved to the Engagement shelf redirect, page and PDF", async () => {
  const to = async (uri) => { const r = await site(event(uri)); return r.headers.location.value; };
  assert.equal(await to("/knowledge/company/contact/"), "/knowledge/engagement/contact/");
  assert.equal(await to("/knowledge/company/pricing"), "/knowledge/engagement/pricing/");
  assert.equal(await to("/knowledge/company/process/neon1-process.pdf"), "/knowledge/engagement/process/neon1-process.pdf");
  assert.equal(await to("/knowledge/services/services/"), "/knowledge/engagement/services/");
  assert.equal(await to("/knowledge/policies/service-agreement/"), "/knowledge/engagement/service-agreement/");
  assert.equal(await to("/knowledge/services/"), "/knowledge/#engagement");
});


// --- catchall.js: every name no other distribution claims ---


/** A function file loaded with its own fake store (key -> value) */
function loadWith(name, keys) {
  const cf = { kvs: () => ({ get: async (key) => { const v = keys[key]; if (v === undefined) throw new Error("not found"); return v; } }) };
  const ctx = { cf };
  vm.runInNewContext(readFileSync(new URL(`../${name}`, import.meta.url), "utf8").replace(/^import .*$/gm, ""), ctx);
  return ctx.handler;
}

test("catchall: any address is the site's not-found page, and only the files it loads pass", async () => {
  const catchall = loadWith("catchall.js", {});
  // The same page, with links that leave these hosts for neon1.tech
  const page = (await site(event("/nope"))).body.data.replaceAll("<a href=/", "<a href=https://neon1.tech/");
  assert.match(page, /<a href=https:\/\/neon1\.tech\/1NEON\/>/);
  for (const uri of ["/", "/1NEON/api/me", "/index.html", "/.env", "/shared/site.js"]) {
    const r = await catchall(event(uri, { host: "test.neon1.tech" }));
    assert.equal(r.statusCode, 404, uri);
    assert.equal(r.body.data, page, uri);
  }
  assert.equal((await catchall(event("/shared/not-found.css", { host: "test.neon1.tech" }))).uri, "/shared/not-found.css");
});


// --- The standby switch: the "standby" key in each store ---

const SCREEN = "https://standby.neon1.tech/0.02114327026183836867574769946219965694743118463914";

test("standby off: the standby host has nothing, not the screen, its files, or a redirect", async () => {
  for (const keys of [{}, { standby: "off" }, { standby: new Error("down") }]) {
    const s = loadWith("site-router.js", { release: "0123456789ab", ...keys });
    for (const uri of ["/0.02114327026183836867574769946219965694743118463914", "/standby/standby.css", "/standby/hall.webp", "/standby/_", "/favicon.ico", "/", "/knowledge/", "/nope"]) {
      const r = await s(event(uri, { host: "standby.neon1.tech" }));
      assert.equal(r.statusCode, 404, uri);
      assert.equal(r.headers["cache-control"].value, "no-store");
    }
    // The not-found page's own files answer, so it is never bare text
    for (const uri of ["/shared/neon1.css", "/shared/not-found.css", "/shared/not-found.js", "/shared/rain.js"]) assert.equal((await s(event(uri, { host: "standby.neon1.tech" }))).uri, `/releases/0123456789ab${uri}`);
    assert.equal((await s(event("/fonts/jetbrains-mono.woff2", { host: "standby.neon1.tech" }))).uri, "/fonts/jetbrains-mono.woff2");
  }
});

test("standby on: the screen and its files serve from the release on the standby host, other paths go to the screen", async () => {
  const on = loadWith("site-router.js", { release: "0123456789ab", standby: "on" });
  const at = (uri) => on(event(uri, { host: "standby.neon1.tech" }));
  assert.equal((await at("/0.02114327026183836867574769946219965694743118463914")).uri, "/releases/0123456789ab/standby/index.html");
  assert.equal((await at("/0.02114327026183836867574769946219965694743118463914/")).uri, "/releases/0123456789ab/standby/index.html");
  assert.equal((await at("/standby/standby.css")).uri, "/releases/0123456789ab/standby/standby.css");
  for (const uri of ["/", "/1NEON/", "/knowledge/", "/nope"]) assert.equal((await at(uri)).headers.location.value, SCREEN, uri);
  assert.equal((await at("/standby/_")).uri, "/releases/0123456789ab/standby/_");
  // The apex has no such screen, and none of its files
  assert.equal((await site(event("/standby/_"))).statusCode, 404);
  assert.equal((await site(event("/standby/standby.css"))).statusCode, 404);
  assert.equal((await site(event("/0.02114327026183836867574769946219965694743118463914"))).uri, "/releases/0123456789ab/0.02114327026183836867574769946219965694743118463914");
});

test("standby on: every host and path goes to the screen, except .well-known and the mta-sts policy", async () => {
  for (const [v, page] of [["on", "/0.02114327026183836867574769946219965694743118463914"]]) {
    const s = loadWith("site-router.js", { release: "0123456789ab", standby: v });
    for (const [uri, host] of [["/", "neon1.tech"], ["/knowledge/x/", "neon1.tech"], ["/a.png", "neon1.tech"], ["/", "www.neon1.tech"], ["/x", "mta-sts.neon1.tech"], ["/.well-known/x", "www.neon1.tech"]]) {
      const r = await s(event(uri, { host }));
      assert.equal(r.statusCode, 302, `${v} ${host}${uri}`);
      assert.equal(r.headers.location.value, "https://standby.neon1.tech" + page);
      assert.equal(r.headers["cache-control"].value, "no-store");
    }
    assert.equal((await s(event("/.well-known/security.txt"))).uri, "/.well-known/security.txt");
    assert.equal((await s(event("/.well-known/mta-sts.txt", { host: "mta-sts.neon1.tech" }))).uri, "/.well-known/mta-sts.txt");
    // The screens themselves keep serving
    assert.equal((await s(event(page, { host: "standby.neon1.tech" }))).uri.startsWith("/releases/"), true);
    // The portal, the unclaimed names, and the APIs follow
    const p = loadWith("portal-router.js", { standby: v });
    assert.equal((await p(event("/1NEON/me"))).headers.location.value, "https://standby.neon1.tech" + page);
    const c = loadWith("catchall.js", { standby: v });
    assert.equal((await c(event("/x", { host: "admin.neon1.tech" }))).headers.location.value, "https://standby.neon1.tech" + page);
    const g = loadWith("standby-guard.js", { standby: v });
    assert.equal((await g(event("/1NEON/api/me"))).statusCode, 503);
  }
});

test("standby on in dev's store: the dev portal goes to standby-dev, never to production's screen", async () => {
  const r = await loadWith("portal-router.js", { standby: "on" })(event("/1NEON/me", { host: "dev.neon1.tech" }));
  assert.equal(r.headers.location.value, SCREEN.replace("standby.", "standby-dev."));
});

test("standby off: no key, an unknown value, or a failed read changes nothing", async () => {
  for (const keys of [{}, { standby: "off" }, { standby: "" }, { standby: "ON" }, { standby: new Error("down") }]) {
    const k = { release: "0123456789ab", ...keys };
    for (const [file, e, expect] of [
      ["site-router.js", event("/"), (r) => r.uri === "/releases/0123456789ab/index.html"],
      ["portal-router.js", event("/1NEON/me"), (r) => r.uri === "/1NEON/index.html"],
      ["catchall.js", event("/x", { host: "t.neon1.tech" }), (r) => r.statusCode === 404],
      ["standby-guard.js", event("/1NEON/api/me"), (r) => r.uri === "/1NEON/api/me"],
      ["bright-router.js", event("/bright/family/"), (r) => r.uri === "/bright/index.html"],
    ]) assert.ok(expect(await loadWith(file, k)(e)), `${file} ${JSON.stringify(keys)}`);
  }
});

test("standby: the switch block is the same in the site router, the portal router, and the catchall", () => {
  const block = (f) => /\/\/ The standby switch:[\s\S]*?\n\/\/ A temporary redirect[\s\S]*?\n}\n/.exec(readFileSync(new URL(`../${f}`, import.meta.url), "utf8"))?.[0];
  assert.ok(block("site-router.js"));
  assert.equal(block("portal-router.js"), block("site-router.js"));
  assert.equal(block("catchall.js"), block("site-router.js"));
  assert.equal(block("bright-router.js"), block("site-router.js"));
});

test("standby on dev: standby-dev serves the screen itself behind the gate, and the dev host has no standby", async () => {
  const cookie = await signIn();
  const num = "/0.02114327026183836867574769946219965694743118463914";
  const ev = (uri, host, cookies = {}) => ({ request: { uri, headers: { host: { value: host } }, querystring: {}, cookies: Object.fromEntries(Object.entries(cookies).map(([k, v]) => [k, { value: v }])) } });
  // Without the cookie: sent to dev to be recognized, never served
  assert.equal((await dev(ev(num, "standby-dev.neon1.tech"))).statusCode, 302);
  // Signed in: the screen, its files, and any other path goes to it on the same host
  assert.equal((await dev(ev(num, "standby-dev.neon1.tech", { n1dev: cookie }))).uri, "/releases/aaaaaaaaaaaa/standby/index.html");
  assert.equal((await dev(ev("/standby/_", "standby-dev.neon1.tech", { n1dev: cookie }))).uri, "/releases/aaaaaaaaaaaa/standby/_");
  assert.equal((await dev(ev("/knowledge/", "standby-dev.neon1.tech", { n1dev: cookie }))).headers.location.value, "https://standby-dev.neon1.tech" + num);
  // The dev host is just the site: no redirect, and a switch in its store changes nothing
  assert.equal((await dev(devEvent("/", { cookies: { n1dev: cookie } }))).uri, "/releases/aaaaaaaaaaaa/index.html");
  assert.notEqual((await dev(devEvent(num, { cookies: { n1dev: cookie } }))).uri, "/releases/aaaaaaaaaaaa/standby/index.html");
  devStore.standby = "on";
  try {
    assert.equal((await dev(devEvent("/knowledge/", { cookies: { n1dev: cookie } }))).uri.indexOf("/releases/aaaaaaaaaaaa/knowledge/"), 0);
  } finally { delete devStore.standby; }
});


test("standby-dev: a dev sign-in carries over with a one-minute pass, and nothing else gets in", async () => {
  const cookie = await signIn();
  const ev = (uri, host, cookies = {}, qs = {}) => ({ request: { uri, headers: { host: { value: host } }, querystring: Object.fromEntries(Object.entries(qs).map(([k, v]) => [k, { value: v }])), cookies: Object.fromEntries(Object.entries(cookies).map(([k, v]) => [k, { value: v }])) } });
  // No cookie on standby-dev: off to dev, which stays closed to the signed out
  assert.equal((await dev(ev("/anything", "standby-dev.neon1.tech"))).headers.location.value, "https://dev.neon1.tech/__standby");
  assert.equal((await dev(ev("/__standby", "dev.neon1.tech"))).statusCode, 404);
  // Signed in on dev: back with a pass, which sets the same-expiry cookie and lands on the screen's host
  const back = (await dev(ev("/__standby", "dev.neon1.tech", { n1dev: cookie }))).headers.location.value;
  assert.match(back, /^https:\/\/standby-dev\.neon1\.tech\/__in\?t=\d+\.\d+\.[0-9a-f]{64}$/);
  const r = await dev(ev("/__in", "standby-dev.neon1.tech", {}, { t: back.split("t=")[1] }));
  assert.equal(r.statusCode, 302);
  assert.equal(r.headers.location.value, "/");
  assert.equal(r.cookies.n1dev.value, cookie);
  assert.match(r.cookies.n1dev.attributes, /HttpOnly; Secure/);
  // A forged, altered, or expired pass is not found
  const [u, e, sig] = back.split("t=")[1].split(".");
  for (const bad of ["", "x", `${u}.${Number(e) + 1}.${sig}`, `1.${e}.${sig}`, `${u}.${e}.${"0".repeat(64)}`]) {
    assert.equal((await dev(ev("/__in", "standby-dev.neon1.tech", {}, { t: bad }))).statusCode, 404, bad);
  }
});


test("the functions never put await inside a call's arguments, which CloudFront Functions reject", () => {
  for (const f of ["site-router.js", "portal-router.js", "bright-router.js", "catchall.js", "standby-guard.js", "dev-gate.js", "dev-router.js"]) {
    assert.doesNotMatch(readFileSync(new URL(`../${f}`, import.meta.url), "utf8"), /\(\s*await /, f);
  }
});


// CloudFront has no global `cf`: a function that reads the store must import it, or every request it
// handles fails. The fake above hides a missing import, so the files are read as text here
test("every function that reads the store imports cloudfront", () => {
  for (const name of ["site-router", "portal-router", "bright-router", "catchall", "standby-guard", "dev-router"]) {
    const code = readFileSync(new URL(`../${name}.js`, import.meta.url), "utf8");
    if (/\bcf\.kvs\(/.test(code)) assert.match(code, /(^|;)import cf from ?["']cloudfront["'];/m, `${name}.js uses cf without importing it`);
  }
});

test("visit counting: only consent and events pass, under the collector's /v1 path", async () => {
  const amplify = load("amplify-path.js");
  delete store.standby;
  assert.equal((await amplify(event("/amplify/v1/consent"))).uri, "/v1/consent");
  assert.equal((await amplify(event("/amplify/v1/events"))).uri, "/v1/events");
  for (const uri of ["/amplify/v1/owner/report", "/amplify/v1/consent/", "/amplify/", "/amplify/v1/../v1/events"]) {
    assert.equal((await amplify(event(uri))).statusCode, 404, uri);
  }
});

test("visit counting answers 503 while standby is on", async () => {
  const amplify = load("amplify-path.js");
  store.standby = "on";
  try {
    assert.equal((await amplify(event("/amplify/v1/events"))).statusCode, 503);
  } finally {
    delete store.standby;
  }
});

test("dev: bright routes stay behind the gate and preserve other paths", async () => {
  const cookies = { n1dev: await signIn() };
  const course = "/bright/courses/chalk-and-code/";
  const lessons = ["logic-and-circuits.true-or-false.statements", "coding.telling-a-computer.instructions-in-order",
    "coding.telling-a-computer.acting-and-debugging", "coding.telling-a-computer.arrow-card-routes",
    "coding.loops-and-patterns.repeat-blocks", "coding.loops-and-patterns.spotting-patterns", "coding.loops-and-patterns.drawing-shapes"];
  const lessonPaths = lessons.flatMap(id => ["learn", "try", "overview"].map(view => course + "lessons/" + id + "/" + view + "/"));
  for (const uri of ["/bright/", "/bright/courses/", course, ...lessonPaths, "/bright/family/", "/bright/join/invite/", "/bright/learners/"]) {
    assert.equal((await dev(devEvent(uri))).statusCode, 404);
    assert.equal((await dev(devEvent(uri, { cookies }))).uri, "/bright/index.html");
  }
  assert.equal((await dev(devEvent("/bright", { cookies }))).headers.location.value, "/bright/");
  for (const uri of ["/bright/live", "/bright/live/", "/bright/live/courses/math/lessons/math.fractions.adding/"]) assert.equal((await dev(devEvent(uri, { cookies }))).uri, "/bright/live.html");
  assert.equal((await dev(devEvent("/bright/live"))).statusCode, 404);
  for (const uri of ["/bright/assets/index-abcd.js", "/bright/fonts/figtree-latin-wght-normal.woff2"]) {
    assert.equal((await dev(devEvent(uri))).statusCode, 404);
    assert.equal((await dev(devEvent(uri, { cookies }))).uri, uri);
  }
  // The pinned sims are static files; a sim's folder opens its page
  for (const uri of ["/bright/sims/fraction-bars/index.html", "/bright/sims/fraction-bars/preview.png", "/bright/sims/lib/p5.min.js"]) {
    if (!uri.endsWith(".js")) assert.equal((await dev(devEvent(uri))).statusCode, 404);
    assert.equal((await dev(devEvent(uri, { cookies }))).uri, uri);
  }
  assert.equal((await dev(devEvent("/bright/sims/fraction-bars/", { cookies }))).uri, "/bright/sims/fraction-bars/index.html");
  // PhET's pinned builds: one file per sim and version
  assert.equal((await dev(devEvent("/bright/sims/phet/ohms-law/1.4.12/ohms-law_en.html"))).statusCode, 404);
  // A sandboxed sim asks for its files without the cookie; its page still needs it
  assert.equal((await dev(devEvent("/bright/sims/lib/sim-kit.js"))).uri, "/bright/sims/lib/sim-kit.js");
  for (const uri of ["/bright/sims/ramp/", "/bright/sims/ramp/index.html", "/bright/sims/../api/me.js", "/bright/assets/index.js"]) assert.equal((await dev(devEvent(uri))).statusCode, 404, uri);
  assert.equal((await dev(devEvent("/bright/sims/phet/ohms-law/1.4.12/ohms-law_en.html", { cookies }))).uri, "/bright/sims/phet/ohms-law/1.4.12/ohms-law_en.html");
  // The API answers for itself behind its own behavior
  assert.equal((await dev(devEvent("/bright/api/me"))).statusCode, 404);
  assert.equal((await dev(devEvent("/bright/api/me", { cookies }))).uri, "/bright/api/me");
  for (const uri of ["/bright/courses", "/bright/signin", "/bright/courses/math/lessons/math.fractions.adding", "/bright/courses/math/lessons/math.fractions.adding/practice"]) assert.equal((await dev(devEvent(uri, { cookies }))).headers.location.value, uri + "/");
  for (const uri of ["/bright/assets/../secret", "/bright/index.php", "/bright/a b/", "/bright/sims/../secret", "/bright/sims/a/b/c.js", "/bright/sims/phet/ohms-law/../x_en.html", "/bright/sims/phet/ohms-law/1.4.12/other.js"]) {
    assert.equal((await dev(devEvent(uri, { cookies }))).statusCode, 404);
  }
  assert.equal((await dev(devEvent("/1NEON/", { cookies }))).uri, "/1NEON/index.html");
});


// --- neon1.tech/bright: bright-router.js, the same paths dev-gate.js lets through, with no gate ---

test("bright: app routes get the shell, its files and sims pass, and anything else is not found", async () => {
  const bright = loadWith("bright-router.js", {});
  for (const uri of ["/bright/", "/bright/courses/", "/bright/courses/chalk-and-code/lessons/coding.loops-and-patterns.repeat-blocks/try/", "/bright/family/", "/bright/join/invite/"]) {
    assert.equal((await bright(event(uri))).uri, "/bright/index.html", uri);
  }
  for (const uri of ["/bright/assets/index-abcd.js", "/bright/fonts/figtree-latin-wght-normal.woff2", "/bright/sims/fraction-bars/preview.png", "/bright/sims/lib/p5.min.js", "/bright/sims/phet/ohms-law/1.4.12/ohms-law_en.html"]) {
    assert.equal((await bright(event(uri))).uri, uri, uri);
  }
  assert.equal((await bright(event("/bright/sims/fraction-bars/"))).uri, "/bright/sims/fraction-bars/index.html");
  // A last slash left off is put back
  for (const uri of ["/bright/live", "/bright/live/", "/bright/live/courses/math/lessons/math.fractions.adding/"]) assert.equal((await bright(event(uri))).uri, "/bright/live.html");
  for (const uri of ["/bright", "/bright/courses", "/bright/signin", "/bright/courses/math/lessons/math.fractions.adding", "/bright/courses/math/lessons/math.fractions.adding/practice", "/bright/sims/ramp"]) {
    const r = await bright(event(uri));
    assert.equal(r.statusCode, 301, uri);
    assert.equal(r.headers.location.value, uri + "/");
  }
  for (const uri of ["/brightx", "/bright.html", "/bright/assets/../secret", "/bright/index.php", "/bright/a b/", "/bright/sims/../secret", "/bright/sims/a/b/c.js", "/bright/sims/phet/ohms-law/../x_en.html", "/bright/sims/phet/ohms-law/1.4.12/other.js"]) {
    const r = await bright(event(uri));
    assert.equal(r.statusCode, 404, uri);
    assert.equal(r.headers["cache-control"].value, "no-store");
    assert.equal(r.body.data, (await site(event("/nope"))).body.data);
  }
});

test("bright: the bare path and www redirect keep their query", async () => {
  const bright = loadWith("bright-router.js", {});
  assert.equal((await bright(event("/bright", { qs: { code: { value: "abc" } } }))).headers.location.value, "/bright/?code=abc");
  const r = await bright(event("/bright/family/", { host: "www.neon1.tech", qs: { a: { value: "1" } } }));
  assert.equal(r.statusCode, 301);
  assert.equal(r.headers.location.value, "https://neon1.tech/bright/family/?a=1");
});

test("bright: standby on sends every bright page to the screen", async () => {
  const bright = loadWith("bright-router.js", { standby: "on" });
  const r = await bright(event("/bright/family/"));
  assert.equal(r.statusCode, 302);
  assert.equal(r.headers.location.value, "https://standby.neon1.tech/0.02114327026183836867574769946219965694743118463914");
});


// --- A product's maintenance switch: "on" in its "maintenance:<product>" key (scripts/maintenance.sh) ---

const ON = JSON.stringify({ on: true, from: "2027-01-02T01:00-05:00", until: "2027-01-02T03:00-05:00" });

test("maintenance on: a product's pages go to its page, its API answers 503, and files and other products are untouched", async () => {
  for (const [name, router, page, file, api, other] of [
    ["neon1", "site-router.js", "/knowledge/", "/shared/neon1.css", null, null],
    ["1NEON", "portal-router.js", "/1NEON/o/acme", "/1NEON/assets/app-1a2b.js", "/1NEON/api/me", "/chat/api/x"],
    ["bright", "bright-router.js", "/bright/courses/", "/bright/assets/a.js", "/bright/api/me", "/1NEON/api/me"],
    ["neo", null, null, null, "/chat/api/x", "/bright/api/me"],
  ]) {
    const keys = { release: "0123456789ab", ["maintenance:" + name]: ON };
    if (router) {
      const r = loadWith(router, keys);
      const away = await r(event(page));
      assert.equal(away.statusCode, 302, name);
      assert.equal(away.headers.location.value, `/maintenance/${name}/`);
      assert.equal(away.headers["cache-control"].value, "no-store");
      assert.ok((await r(event(file))).uri.endsWith(file), `${name} ${file}`);
    }
    if (api) {
      const g = loadWith("standby-guard.js", keys);
      const down = await g(event(api));
      assert.equal(down.statusCode, 503, api);
      const said = JSON.parse(down.body.data);
      assert.match(name === "neo" ? said.error : said.message, /nder maintenance/, name);
      if (other) assert.equal((await g(event(other))).uri, other);
    }
  }
  // The site's switch is the site's alone
  const keys = { release: "0123456789ab", "maintenance:neon1": ON };
  assert.equal((await loadWith("portal-router.js", keys)(event("/1NEON/me"))).uri, "/1NEON/index.html");
});

test("maintenance off: no key, a window with no switch, done, bad JSON, or a failed read changes nothing", async () => {
  for (const v of [undefined, '{"until":"2027-01-02T03:00-05:00"}', '{"done":true}', '{"on":"true"}', "null", "{", new Error("down")]) {
    const keys = { release: "0123456789ab", "maintenance:neon1": v, "maintenance:1NEON": v };
    assert.equal((await loadWith("site-router.js", keys)(event("/"))).uri, "/releases/0123456789ab/index.html", String(v));
    assert.equal((await loadWith("portal-router.js", keys)(event("/1NEON/me"))).uri, "/1NEON/index.html", String(v));
    assert.equal((await loadWith("standby-guard.js", keys)(event("/1NEON/api/me"))).uri, "/1NEON/api/me", String(v));
  }
});

test("maintenance: the switch block is the same in every router", () => {
  const block = (f) => /\/\/ A product under maintenance: "on"[\s\S]*?async function detour[\s\S]*?\n}\n/.exec(readFileSync(new URL(`../${f}`, import.meta.url), "utf8"))?.[0];
  assert.ok(block("site-router.js"));
  assert.equal(block("portal-router.js"), block("site-router.js"));
  assert.equal(block("bright-router.js"), block("site-router.js"));
});

test("maintenance on in dev's store: the same switch closes a product on dev, behind the gate", async () => {
  const cookies = { n1dev: await signIn() };
  devStore["maintenance:1NEON"] = devStore["maintenance:neo"] = devStore["maintenance:bright"] = ON;
  try {
    assert.equal((await dev(devEvent("/1NEON/me", { cookies }))).headers.location.value, "/maintenance/1NEON/");
    assert.equal((await dev(devEvent("/bright/family/", { cookies }))).headers.location.value, "/maintenance/bright/");
    for (const uri of ["/1NEON/api/me", "/chat/api/x", "/bright/api/me"]) assert.equal((await dev(devEvent(uri, { cookies }))).statusCode, 503, uri);
    // Signed out, dev still says nothing is there
    assert.equal((await dev(devEvent("/1NEON/me"))).statusCode, 404);
  } finally { delete devStore["maintenance:1NEON"]; delete devStore["maintenance:neo"]; delete devStore["maintenance:bright"]; }
});

test("every router leaves room under CloudFront's 10 KB limit for an urgent fix", () => {
  // CloudFront refuses a function over 10,240 bytes at apply time. Stopping at 9 KB here leaves a kilobyte for the fix made in a hurry
  for (const name of ["site-router.js", "portal-router.js", "bright-router.js", "standby-guard.js"]) {
    const size = Buffer.byteLength(sent(name));
    assert.ok(size <= 9216, `${name} is ${size} bytes as sent; trim it under 9,216`);
  }
});
