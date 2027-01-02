// site/functions/bright-router.js - CloudFront Function for bright's pages on neon1.tech (/bright and
// /bright/*, except /bright/api/*, which goes to bright's API with standby-guard.js). The same paths
// dev-gate.js lets through on dev: www redirects to the apex, the bare path redirects to /bright/,
// bright's built files and sims pass, folders get the app shell or a sim's index, and anything else
// is the not-found page. bright's files sit under bright/ at the bucket's top, outside the site's releases.

import cf from 'cloudfront';


// The site's not-found page (the same as site-router.js's; a test checks)
const NOT_FOUND = '<!doctype html><html lang=en><head><meta charset=utf-8>' +
  '<meta name=viewport content="width=device-width,initial-scale=1">' +
  '<title>neon1 · not found</title><meta name=robots content=noindex>' +
  '<link rel=stylesheet href=/shared/neon1.css><link rel=stylesheet href=/shared/not-found.css>' +
  '</head><body><canvas id=rain aria-hidden=true></canvas><canvas id=lens aria-hidden=true></canvas>' +
  '<main class="nf glass glass-pane"><h1 class="glitch" data-text=404>404</h1>' +
  '<p>There\'s nothing at this address.<a href=/>Home</a><a href=/knowledge/>Knowledge Center</a><a href=/1NEON/>1NEON</a><a href=/#contact>Contact</a></main>' +
  '<script type=module src=/shared/not-found.js></script>';


// The request's query string, rebuilt; every redirect keeps it so sign-in links and invites survive
function query(request) {
  const qs = request.querystring, parts = [];
  for (const k in qs) {
    const vals = qs[k].multiValue ? qs[k].multiValue : [qs[k]];
    for (let i = 0; i < vals.length; i++) parts.push(vals[i].value === "" ? k : k + "=" + vals[i].value);
  }
  return parts.length ? "?" + parts.join("&") : "";
}


// A permanent redirect to a location that already carries its query
function redirect(location) {
  return { statusCode: 301, statusDescription: "Moved Permanently", headers: { location: { value: location } } };
}


const kvs = cf.kvs();


// The standby switch: the "standby" key in the release store names the one screen every address goes to.
// "on" is the logo alone, at /0.02114327026183836867574769946219965694743118463914; no key, or any other value, is off. A new reason (say
// /maintenance) is a line here and in standbyFile, a page under standby/, and its name as the key's value.
// site-router.js, portal-router.js, bright-router.js, and catchall.js carry this same block, and a test checks they match
function standbyPage(v) {
  if (v === "on") return "/0.02114327026183836867574769946219965694743118463914";
  return "";
}


// The screen to show now, or "" when standby is off or the store can't answer
async function standbyNow() {
  try { const v = await kvs.get("standby"); return standbyPage(v); } catch (e) { return ""; }
}


// The host that serves the screen: standby.neon1.tech, or standby-dev.neon1.tech behind the dev sign-in for the dev hosts
function standbyHost(host) {
  return host === "standby-dev.neon1.tech" || host === "dev.neon1.tech" ? "standby-dev.neon1.tech" : "standby.neon1.tech";
}


// A temporary redirect to a screen, never cached
function toStandby(host, page) {
  return { statusCode: 302, statusDescription: "Found", headers: { location: { value: "https://" + standbyHost(host) + page }, "cache-control": { value: "no-store" } } };
}


// The not-found page, never cached
function notFound() {
  return {
    statusCode: 404,
    statusDescription: "Not Found",
    headers: { "content-type": { value: "text/html; charset=utf-8" }, "cache-control": { value: "no-store" } },
    body: { encoding: "text", data: NOT_FOUND },
  };
}


// A product under maintenance: "on" in its "maintenance:<product>" key (scripts/maintenance.sh). Its pages go to its
// maintenance page; files still pass, since that page loads /shared and /fonts. Off when the store can't answer.
// site-router.js, portal-router.js, and bright-router.js carry this same block, and a test checks they match
async function inMaintenance(name) {
  try { const v = await kvs.get("maintenance:" + name); return JSON.parse(v).on === true; } catch (e) { return false; }
}


async function detour(name, uri) {
  if (/\.(?!html$)[a-z0-9]+$/i.test(uri)) return null;
  const on = await inMaintenance(name);
  return on ? { statusCode: 302, statusDescription: "Found", headers: { location: { value: "/maintenance/" + name + "/" }, "cache-control": { value: "no-store" } } } : null;
}


// bright's paths, as dev-gate.js allows them; the behavior's /bright* pattern also catches paths like
// /brightx, which are not bright and get the not-found page
async function handler(event) {
  const request = event.request;
  const uri = request.uri;
  const host = request.headers.host ? request.headers.host.value : "";
  // Standby on: bright is a screen too
  const page = await standbyNow();
  if (page) return toStandby(host, page);
  // A sign-in on www would set cookies the apex can't use, so www (and the mail-only mta-sts host)
  // goes to the same path on the apex
  if (host === "www.neon1.tech" || host === "mta-sts.neon1.tech") return redirect("https://neon1.tech" + uri + query(request));
  if (uri === "/bright") return redirect("/bright/" + query(request));
  if (uri.indexOf("/bright/") === 0) {
    const away = await detour("bright", uri);
    if (away) return away;
  }
  // The walkthroughs are a page of their own beside the app, and bright's addresses inside them sit under it
  if (/^\/bright\/live(\/([\w.-]+\/)*)?$/.test(uri)) {
    request.uri = "/bright/live.html";
    return request;
  }
  // Built files: hashed scripts and styles, and fonts
  if (/^\/bright\/(assets|audio|fonts)\/[a-zA-Z0-9._-]+$/.test(uri)) return request;
  // A sim's files, one folder deep
  if (/^\/bright\/sims\/[a-z0-9-]+\/[a-zA-Z0-9._-]+$/.test(uri)) return request;
  // PhET sims pinned to their last CC BY 4.0 builds: /bright/sims/phet/<sim>/<version>/<sim>_en.html
  if (/^\/bright\/sims\/phet\/[a-z0-9-]+\/[0-9]+(\.[0-9]+)*\/[a-z0-9-]+_en\.html$/.test(uri)) return request;
  if (/^\/bright\/sims\/[a-z0-9-]+\/$/.test(uri)) {
    request.uri = uri + "index.html";
    return request;
  }
  // App routes: folders of plain names get the shell
  if (/^\/bright\/([a-zA-Z0-9._-]+\/)*$/.test(uri)) {
    request.uri = "/bright/index.html";
    return request;
  }
  // An address typed or shared without its last slash gets it. A dot may be in a lesson's name, never in another page's
  if (/^\/bright\/(courses\/([\w-]+\/)+[\w.-]+(\/[\w-]+)?|([\w-]+\/)*[\w-]+)$/.test(uri)) return redirect(uri + "/" + query(request));
  return notFound();
}
