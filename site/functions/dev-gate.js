// site/functions/dev-gate.js - The front of dev.neon1.tech's CloudFront Function. build-dev.mjs
// joins it after site-router.js and portal-router.js (their handlers renamed siteHandler and
// portalHandler) into dev-router.js, the one function every dev behavior runs.
//
// Nothing is served without a signed cookie. The sign-in function (dev-auth.mjs, Lambda@Edge on
// /__signin and /__auth) sets it for 30 days after the secret link and a dev-access sign-in; it is
// signed with the store's "session" key, so changing that key signs every device out. Anyone
// without the cookie gets neon1.tech's own not-found page with a 404, the same as any unknown
// address, so nothing says what's here. Only that page's and the sign-in's public files pass without a cookie.

import crypto from 'crypto';


// Cookie names and lifetime
const GATE = "n1dev";
const PREVIEW = "n1preview";
// The files the not-found page and the sign-in (dev-auth.mjs, with the site's frame) load, all public on neon1.tech
const PAGE_FILES = /^\/(shared\/(neon1\.css|pairs\.css|not-found\.css|(not-found|rain|sea|site-frame|ui\/[a-z-]+)\.js|pause-banner\.mjs)|fonts\/[a-z0-9-]+\.woff2|favicon[a-z0-9.-]*|apple-touch-icon(-precomposed)?\.png)$/;
// What a bright sim's page loads: open-source teaching files, nothing about anyone
const SIM_FILES = /^\/bright\/sims\/[\w-]+\/[\w.-]+\.(js|css)$/;
// Branch preview names, as the dev deploy writes them (lowercase, digits, and dashes)
const BRANCH = /^[a-z0-9][a-z0-9-]{0,39}$/;


// The two exact paths Stripe may POST to without a cookie
const WEBHOOKS = /^\/(1NEON\/api\/billing\/stripe|bright\/api\/credits\/webhook)$/;


// The cookie-signing key from the store, or "" (which keeps everything closed)
async function sKey() {
  try { return await kvs.get("session"); } catch (e) { return ""; }
}


// A cookie value: expiry seconds and an HMAC over them with the session key (dev-auth.mjs signs alike)
function sign(key, exp) {
  return exp + "." + crypto.createHmac("sha256", key).update("n1dev|" + exp).digest("hex");
}


// True when the request carries an unexpired cookie signed with the current key
function signedIn(request, key, now) {
  const c = request.cookies && request.cookies[GATE] ? request.cookies[GATE].value : "";
  const exp = parseInt(c.split(".")[0], 10);
  return exp > now && c === sign(key, exp);
}


// One query value, or ""
function param(request, name) {
  return request.querystring[name] ? request.querystring[name].value : "";
}


// The not-found page with a 404, never cached and never indexed
function closed() {
  return {
    statusCode: 404,
    statusDescription: "Not Found",
    headers: {
      "content-type": { value: "text/html; charset=utf-8" },
      "cache-control": { value: "no-store" },
      "x-robots-tag": { value: "noindex, nofollow" },
    },
    body: { encoding: "text", data: NOT_FOUND },
  };
}


// A redirect home that sets (or, with an empty value, clears) one cookie
function home(name, value, attributes) {
  const cookies = {};
  cookies[name] = { value: value, attributes: (value ? attributes : "Max-Age=0; ") + "Path=/; Secure; SameSite=Lax" };
  return {
    statusCode: 302,
    statusDescription: "Found",
    headers: { location: { value: "/" }, "cache-control": { value: "no-store" } },
    cookies: cookies,
  };
}


// The store key for this request's release: a branch preview when the preview cookie names one
// that exists, otherwise the dev branch's "release"
async function rKey(request) {
  const b = request.cookies && request.cookies[PREVIEW] ? request.cookies[PREVIEW].value : "";
  if (!BRANCH.test(b)) return "release";
  try { await kvs.get("branch:" + b); return "branch:" + b; } catch (e) { return "release"; }
}


// A sign-in on dev.neon1.tech carries to standby-dev.neon1.tech, whose cookie is its own: standby-dev sends a visitor
// without one to dev's /__standby, which (signed in) sends them back to /__in with a pass good for a minute,
// naming the same expiry as their dev cookie; /__in checks it and sets the cookie. Signed out, dev answers not found
const SB_DEV = "standby-dev.neon1.tech";
function pass(key, until, exp) {
  return until + "." + exp + "." + crypto.createHmac("sha256", key).update("n1pass|" + until + "|" + exp).digest("hex");
}
function go(location, cookies) {
  const r = { statusCode: 302, statusDescription: "Found", headers: { location: { value: location }, "cache-control": { value: "no-store" }, "x-robots-tag": { value: "noindex, nofollow" } } };
  if (cookies) r.cookies = cookies;
  return r;
}


// Gate first (sign-in itself never reaches here: /__signin and /__auth run dev-auth.mjs), then the APIs pass straight through, /1NEON gets the portal's routing, and everything
// else the site's, from the chosen release
async function handler(event) {
  const request = event.request;
  const uri = request.uri;
  const key = await sKey();
  const now = Math.floor(Date.now() / 1000);
  const host = request.headers.host ? request.headers.host.value : "";
  // Stripe's test-mode webhook has no cookie; 1NEON checks its signature, so only this exact POST skips the gate
  // Bright's AI-credit webhook is the same: its handler refuses a bad signature before doing anything
  if (WEBHOOKS.test(uri) && request.method === "POST") return request;
  if (key.length < 32 || !signedIn(request, key, now)) {
    if (PAGE_FILES.test(uri)) return siteHandler(event);
    // bright's sims run in a sandbox with an origin of their own, so their scripts are asked for without the cookie
    if (SIM_FILES.test(uri)) return request;
    if (host !== SB_DEV || key.length < 32) return closed();
    if (uri !== "/__in") return go("https://dev.neon1.tech/__standby");
    const t = param(request, "t").split(".");
    const until = parseInt(t[0], 10), exp = parseInt(t[1], 10);
    if (!(until > now && exp > now) || t.join(".") !== pass(key, until, exp)) return closed();
    const c = {};
    c[GATE] = { value: sign(key, exp), attributes: "Max-Age=" + (exp - now) + "; Path=/; HttpOnly; Secure; SameSite=Lax" };
    return go("/", c);
  }
  if (uri === "/__standby" && host !== SB_DEV) {
    const mine = parseInt(request.cookies[GATE].value.split(".")[0], 10);
    return go("https://" + SB_DEV + "/__in?t=" + pass(key, now + 60, mine));
  }

  // Sign out, and pick a branch preview (a session cookie). /__preview alone shows which build this device gets
  // (the page neon1-site's deploy.py puts at /media/dev.html); /__refresh drops the preview and the browser's
  // cache, then that page opens the newest dev
  if (uri === "/__signout") return home(GATE, "", "");
  if (uri === "/__preview") {
    const b = param(request, "b");
    if (b) return home(PREVIEW, BRANCH.test(b) ? b : "", "");
    request.uri = "/media/dev.html";
    return request;
  }
  if (uri === "/__refresh") {
    const r = home(PREVIEW, "", "");
    r.headers.location.value = "/media/dev.html?fresh";
    r.headers["clear-site-data"] = { value: '"cache"' };
    return r;
  }

  // A product under maintenance: its API answers 503, as standby-guard.js does on neon1.tech
  const api = /^\/(1NEON|chat|bright)\/api\//.exec(uri);
  if (api) {
    const neo = api[1] === "chat";
    const on = await inMaintenance(neo ? "neo" : api[1]);
    const said = "Under maintenance. Try again later.";
    return on ? { statusCode: 503, statusDescription: "Service Unavailable", headers: { "content-type": { value: "application/json" }, "cache-control": { value: "no-store" }, "retry-after": { value: "3600" } }, body: JSON.stringify(neo ? { error: "Neo is under maintenance. Try again later.", code: "maintenance" } : { error: "maintenance", message: said }) } : request;
  }

  // Bright: its API (edge-dev's /bright/api/* behavior) and its app under bright/ in the dev bucket.
  // Any path of plain segments ending in a slash is an app route and gets the shell.
  if (host === "dev.neon1.tech" && (uri === "/bright" || uri.indexOf("/bright/") === 0)) {
    if (uri === "/bright") return go("/bright/");
    const away = await detour("bright", uri);
    if (away) return away;
    // The pinned simulations, static files like the rest; a sim's folder opens its page
    if (/^\/bright\/((assets|fonts|sims\/[\w-]+)\/[\w.-]+)$/.test(uri)) return request;
    // PhET sims pinned to their last CC BY 4.0 builds: /bright/sims/phet/<sim>/<version>/<sim>_en.html
    if (/^\/bright\/sims\/phet\/[\w-]+\/\d[\d.]*\/[\w-]+_en\.html$/.test(uri)) return request;
    if (/^\/bright\/sims\/[a-z0-9-]+\/$/.test(uri)) {
      request.uri = uri + "index.html";
      return request;
    }
    // The walkthroughs at /bright/live, and bright's addresses under it, are a page of their own beside the app
    if (/^\/bright\/(live|([\w.-]+\/)*)$/.test(uri)) {
      request.uri = "/bright/" + (uri.split("/")[2] === "live" ? "live" : "index") + ".html";
      return request;
    }
    // No last slash: added, as bright-router.js does
    if (/^\/bright\/(courses\/([\w-]+\/)+[\w.-]+(\/[\w-]+)?|([\w-]+\/)*[\w-]+)$/.test(uri)) return go(uri + "/");
    return closed();
  }
  // Visit counting: only the collector's two public routes, under their own path there
  if (/^\/amplify\/v1\/(consent|events|visit|replay|choice|device|device\/code)$/.test(uri)) {
    request.uri = uri.slice(8);
    return request;
  }
  if (uri.indexOf("/1NEON") === 0) return portalHandler(event);
  event.key = await rKey(request);
  return siteHandler(event);
}
