// site/functions/catchall.js - CloudFront Function for every neon1.tech name no other distribution
// claims (catchall/main.tf). Every address is the not-found page; only the public files that page
// loads pass through, to neon1.tech. With the standby switch on (the "standby" key in this stack's
// own store, same values as the site's), every address goes to the standby page instead.

import cf from 'cloudfront';


// The not-found page (the same as site-router.js's; a test checks)
const NOT_FOUND = '<!doctype html><html lang=en><head><meta charset=utf-8>' +
  '<meta name=viewport content="width=device-width,initial-scale=1">' +
  '<title>neon1 · not found</title><meta name=robots content=noindex>' +
  '<link rel=stylesheet href=/shared/neon1.css><link rel=stylesheet href=/shared/not-found.css>' +
  '</head><body><canvas id=rain aria-hidden=true></canvas><canvas id=lens aria-hidden=true></canvas>' +
  '<main class="nf glass glass-pane"><h1 class="glitch" data-text=404>404</h1>' +
  '<p>There\'s nothing at this address.<a href=/>Home</a><a href=/knowledge/>Knowledge Center</a><a href=/1NEON/>1NEON</a><a href=/#contact>Contact</a></main>' +
  '<script type=module src=/shared/not-found.js></script>';


// The files the page loads
const PAGE_FILES = /^\/(shared\/(neon1\.css|not-found\.css|not-found\.js|rain\.js)|fonts\/[a-z0-9-]+\.woff2|favicon[a-z0-9.-]*)$/;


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


async function handler(event) {
  const request = event.request;
  const page = await standbyNow();
  if (page) return toStandby("", page);
  if (PAGE_FILES.test(request.uri)) return request;
  return {
    statusCode: 404,
    statusDescription: "Not Found",
    headers: {
      "content-type": { value: "text/html; charset=utf-8" },
      "cache-control": { value: "no-store" },
      "x-robots-tag": { value: "noindex, nofollow" },
    },
    // These hosts serve only this page, so its links name neon1.tech
    body: { encoding: "text", data: NOT_FOUND.replace(/<a href=\//g, '<a href=https://neon1.tech/') },
  };
}
