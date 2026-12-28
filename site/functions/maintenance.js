// site/functions/maintenance.js - CloudFront Function that answers every address of a neon1 product with its
// maintenance page: 503, Retry-After, never cached, never indexed. A product is under maintenance while its path is
// routed here (site/maintenance.tf). Its text and window are below; the "maintenance:<product>" key in the release store
// changes any of them at once (scripts/maintenance.sh). Once the window is over the page says the work is taking longer.
// The bar, footer, and background are the site's own (/shared/site-frame.js), as on every sign-in page.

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
    // The wordmark, three nested tracks and a star, from neon1-site brand/brand.json (bright-wordmark)
    mark: '<svg class=mark viewBox="-3 -4 163 70" role=img aria-label=bright>' +
      '<path class=c d="M0 6V30a14 14 0 1 0 28 0a14 14 0 1 0 -28 0M34 44V30a14 14 0 0 1 14 -14M68 30a14 14 0 1 0 28 0a14 14 0 1 0 -28 0M96 16V48A14 14 0 0 1 69.88 55M102 6V44M102 30a14 14 0 0 1 28 0V44M142 8V30a14 14 0 0 0 14 14M54 16V44M136 24H156"/>' +
      '<path class=b d="M4 6V30a10 10 0 1 0 20 0a10 10 0 1 0 -20 0M38 44V30a10 10 0 0 1 10 -10M72 30a10 10 0 1 0 20 0a10 10 0 1 0 -20 0M92 16V48A10 10 0 0 1 73.34 53M106 6V44M106 30a10 10 0 0 1 20 0V44M146 8V30a10 10 0 0 0 10 10M58 16V44M136 20H156"/>' +
      '<path d="M8 6V30a6 6 0 1 0 12 0a6 6 0 1 0 -12 0M42 44V30a6 6 0 0 1 6 -6M76 30a6 6 0 1 0 12 0a6 6 0 1 0 -12 0M88 16V48A6 6 0 0 1 76.8 51M110 6V44M110 30a6 6 0 0 1 12 0V44M150 8V30a6 6 0 0 0 6 6M62 16V44M136 16H156"/>' +
      '<path class=star d="M58 -1.2Q59.612 3.388 64.2 5Q59.612 6.612 58 11.2Q56.388 6.612 51.8 5Q56.388 3.388 58 -1.2Z"/></svg>',
  },
};


// The page's own styles, on the site's tokens. The site's policy allows no inline styles or scripts, so both are files served from here
var CSS = ':root:not([data-effects=matrix]){--mono:var(--sans)}*{box-sizing:border-box}' +
  'body{margin:0;background:var(--bg);color:var(--text);font:var(--fs-base)/1.6 var(--sans);-webkit-text-size-adjust:100%}' +
  ':focus-visible{outline:2px solid var(--focus);outline-offset:2px;border-radius:.375rem}[hidden]{display:none!important}' +
  'main{flex:1;min-height:calc(100svh - var(--chrome-h,64px));display:grid;place-items:center;padding:var(--sp-6) var(--sp-4)}' +
  '.card{position:relative;z-index:2;width:min(32rem,100%);padding:2rem 1.75rem;text-align:center;border-radius:var(--r-lg);background:var(--panel);border:1px solid var(--line-strong);box-shadow:var(--lift-1)}' +
  '[data-rain-screen] .card{background:rgb(13 2 8/.8);border-color:rgb(0 255 65/.16)}' +
  '.mark{width:11rem;max-width:80%;fill:none;stroke:var(--accent);stroke-width:2}.mark .b{opacity:.72}.mark .c{opacity:.48}.mark .star{fill:var(--accent);stroke:none}' +
  'h1{margin:0;line-height:0}h2{margin:var(--sp-5) 0 0;padding-top:var(--sp-5);border-top:1px solid var(--line);font:600 var(--fs-xl)/1.3 var(--mono)}p{margin:var(--sp-3) 0 0;text-wrap:pretty}.why{color:var(--muted)}' +
  'dl{display:flex;flex-wrap:wrap;justify-content:center;gap:var(--sp-3) var(--sp-6);margin:var(--sp-4) 0 0}' +
  'dt{font-size:var(--fs-sm);color:var(--muted)}dd{margin:0;font-weight:600}.late{font-weight:600}' +
  '.links{margin-top:var(--sp-4);color:var(--muted)}.links a{display:inline-flex;align-items:center;min-height:2.75rem;padding:0 var(--sp-2);color:var(--accent);font-weight:600;text-decoration:none}' +
  '.links a::after{content:"";width:.7em;height:.7em;margin-left:.18em;background:currentColor;mask:url("data:image/svg+xml,%3Csvg xmlns=\'http://www.w3.org/2000/svg\' viewBox=\'0 0 16 16\' fill=\'none\' stroke=\'black\' stroke-width=\'2.2\' stroke-linecap=\'round\' stroke-linejoin=\'round\'%3E%3Cpath d=\'M3.8 12.2 12 4M5.2 4H12v6.8\'/%3E%3C/svg%3E") center/contain no-repeat}';

// A page left open past the end changes its words by itself
var JS = 'const w=document.querySelector("dl"),l=document.querySelector(".late"),t=Date.now(),s=1e3*w.dataset.left,f=()=>{if(Date.now()-t>=s){w.hidden=true;l.hidden=false}};' +
  'setInterval(f,3e4);document.addEventListener("visibilitychange",f)';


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
    "<script type=module src=/shared/site-frame.js blocking=render></script>" + (open ? "<script type=module src=" + base + "maintenance.js></script>" : "") +
    "</head><body><n1-frame product=" + name + " landing><main id=main><div class=card data-landing-center>" + "<h1>" + p.mark +
    "</h1><p>" + text(p.about) + "</p><h2>Scheduled maintenance</h2><p class=why>" + text(p.reason) + "</p>" +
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
  if (m[3] === "/maintenance.css") return reply(200, "OK", "text/css", CSS);
  if (m[3] === "/maintenance.js") return reply(200, "OK", "text/javascript", JS);
  var set = {};
  try { set = JSON.parse(await read("maintenance:" + name)) || {}; } catch (e) { /* no key, or not JSON: the text above */ }
  return page(name, Object.assign({}, PRODUCTS[name], set), m[1] + "/", Date.now());
}
