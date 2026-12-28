// site/functions/maintenance.js - CloudFront Function that answers every address of a neon1 product with its
// maintenance page: 503, Retry-After, never cached, never indexed. A product is under maintenance while its path is
// routed here (site/maintenance.tf). Its text and window are below; the "maintenance:<product>" key in the release store
// changes any of them at once (scripts/maintenance.sh). Once the window is over the page says the work is taking longer.
// The bar, footer, and background are the site's own (/shared/site-frame.js), as on every sign-in page. The page's styles and
// the logo's flicker come from maintenance-files.js, which has its own 10 KB

import cf from 'cloudfront';
var kvs = cf.kvs();


// Times are Eastern, written with their offset
var PRODUCTS = {
  bright: {
    from: "2026-12-28T16:00-05:00",
    until: "2026-12-29T04:00-05:00",
    about: "Courses in math, physics, electromagnetism, coding, and computer logic, and one-on-one tutoring with Pradeep Tathineni.",
    reason: "neon1 is working on bright before it opens.",
    links: [["book a call", "https://calendly.com/book-neon1/initial"], ["email", "mailto:hello@neon1.tech"]],
    // The wordmark, three nested tracks and a star, from neon1-site brand/brand.json (bright-wordmark). t0 is the inner track
    mark: '<svg viewBox="-3 -4 163 70" role=img aria-label=bright>' +
      '<path class=t2 d="M0 6V30a14 14 0 1 0 28 0a14 14 0 1 0 -28 0M34 44V30a14 14 0 0 1 14 -14M68 30a14 14 0 1 0 28 0a14 14 0 1 0 -28 0M96 16V48A14 14 0 0 1 69.88 55M102 6V44M102 30a14 14 0 0 1 28 0V44M142 8V30a14 14 0 0 0 14 14M54 16V44M136 24H156"/>' +
      '<path class=t1 d="M4 6V30a10 10 0 1 0 20 0a10 10 0 1 0 -20 0M38 44V30a10 10 0 0 1 10 -10M72 30a10 10 0 1 0 20 0a10 10 0 1 0 -20 0M92 16V48A10 10 0 0 1 73.34 53M106 6V44M106 30a10 10 0 0 1 20 0V44M146 8V30a10 10 0 0 0 10 10M58 16V44M136 20H156"/>' +
      '<path class=t0 d="M8 6V30a6 6 0 1 0 12 0a6 6 0 1 0 -12 0M42 44V30a6 6 0 0 1 6 -6M76 30a6 6 0 1 0 12 0a6 6 0 1 0 -12 0M88 16V48A6 6 0 0 1 76.8 51M110 6V44M110 30a6 6 0 0 1 12 0V44M150 8V30a6 6 0 0 0 6 6M62 16V44M136 16H156"/>' +
      '<path class=star d="M58 -1.2Q59.612 3.388 64.2 5Q59.612 6.612 58 11.2Q56.388 6.612 51.8 5Q56.388 3.388 58 -1.2Z"/></svg>',
  },
};


// "2026-12-29T04:00-05:00" as milliseconds, or NaN
function at(iso) {
  var m = /^(\d{4})-(\d\d)-(\d\d)T(\d\d):(\d\d)-0([45]):00$/.exec(iso);
  return m ? Date.UTC(+m[1], m[2] - 1, +m[3], +m[4] + +m[6], +m[5]) : NaN;
}


// The same time as a person reads it: Dec 29, 2026, 4 AM ET
function shown(iso) {
  var m = /^(\d+)-(\d+)-(\d+)T(\d+):(\d+)/.exec(iso), h = +m[4];
  return "JanFebMarAprMayJunJulAugSepOctNovDec".substr(m[2] * 3 - 3, 3) + " " + +m[3] + ", " + m[1] + ", " + (h % 12 || 12) + (m[5] === "00" ? "" : ":" + m[5]) + (h < 12 ? " AM ET" : " PM ET");
}


function text(s) { return String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/"/g, "&quot;"); }


function reply(status, words, type, body, more) {
  var headers = { "content-type": { value: type + "; charset=utf-8" }, "cache-control": { value: "no-store" }, "x-robots-tag": { value: "noindex" } };
  for (var k in more) headers[k] = { value: more[k] };
  return { statusCode: status, statusDescription: words, headers: headers, body: { encoding: "text", data: body } };
}


// The page as it stands at a moment. A window that can't be read counts as over, so no wrong time is ever shown
function page(name, p, base, now) {
  var left = Math.ceil((at(p.until) - now) / 1000), open = left > 0 && at(p.from) > 0;
  return reply(503, "Service Unavailable", "text/html", '<!doctype html><html lang=en><head><meta charset=utf-8><meta name=viewport content="width=device-width,initial-scale=1,viewport-fit=cover">' +
    "<title>" + name + ' · scheduled maintenance</title><meta name=robots content=noindex><meta name=description content="' + text(p.about) + '"><link rel=icon href=/favicon.svg>' +
    "<link rel=stylesheet href=/shared/neon1.css><link rel=stylesheet href=/shared/pairs.css><link rel=stylesheet href=" + base + "maintenance.css>" +
    "<script type=module src=/shared/site-frame.js blocking=render></script>" + "<script type=module src=" + base + "maintenance.js blocking=render></script>" +
    "</head><body><n1-frame product=" + name + " landing><div class=tape aria-hidden=true>" + "<i></i><b>maintenance</b>".repeat(16) + "</div><main id=main><h1 class=mark>" + p.mark +
    "</h1><div class=card data-landing-center><p>" + text(p.about) + "</p><h2>Scheduled maintenance</h2><p class=why>" + text(p.reason) + "</p>" +
    (open ? "<dl data-left=" + left + "><div><dt>From</dt><dd>" + shown(p.from) + "</dd></div><div><dt>Until</dt><dd>" + shown(p.until) + "</dd></div></dl>" : "") +
    "<p class=late role=status" + (open ? " hidden" : "") + ">This work is taking longer than planned.</p><p class=links>" +
    p.links.map(function (l) { return '<a href="' + text(l[1]) + '"' + (/^https/.test(l[1]) ? ' target=_blank rel=noopener' : "") + ">" + text(l[0]) + "</a>"; }).join("<span aria-hidden=true>\\</span>") +
    "</p></div></main></n1-frame></body></html>", { "retry-after": String(open ? left : 3600) });
}


function go(location) {
  return { statusCode: 302, statusDescription: "Found", headers: { location: { value: location }, "cache-control": { value: "no-store" } } };
}


// A key's value in the store, or "" when it has none or the store can't answer
async function read(key) {
  try { return String(await kvs.get(key)); } catch (e) { return ""; }
}


async function handler(event) {
  var request = event.request, host = request.headers.host ? request.headers.host.value : "";
  // One host, as everywhere on the site, and the standby switch (site-router.js) outranks this page
  if (host === "www.neon1.tech") return go("https://neon1.tech" + request.uri);
  if (host === "neon1.tech" && await read("standby") === "on") return go("https://standby.neon1.tech/0.02114327026183836867574769946219965694743118463914");
  // dev shows every product's page under /maintenance/, since its own paths hold the real thing. Only a signed-in device
  // sees it there; the cookie's presence is enough, since the page is public in production
  if (host === "dev.neon1.tech" && !(request.cookies && request.cookies.n1dev)) return reply(404, "Not Found", "text/plain", "Not found");
  var m = /^((?:\/maintenance)?\/([a-z0-9]+))(\/.*)?$/.exec(request.uri), name = m && m[2];
  if (!name || !Object.prototype.hasOwnProperty.call(PRODUCTS, name)) return reply(404, "Not Found", "text/plain", "Not found");
  var set = {};
  try { set = JSON.parse(await read("maintenance:" + name)) || {}; } catch (e) { /* no key, or not JSON: the text above */ }
  return page(name, Object.assign({}, PRODUCTS[name], set), m[1] + "/", Date.now());
}
